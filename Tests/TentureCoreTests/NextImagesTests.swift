import CoreGraphics
import Foundation
import Testing
@testable import TentureCore

struct NextImagesTests {
    private let displays = ["1", "2", "3"].map { Display(id: $0, name: "Screen \($0)", size: CGSize(width: 20, height: 20)) }

    /// Run a test with a library of `common` and `own` images, in which display 3 has its own folder.
    private func withLibrary(_ body: (Settings, URL) throws -> Void) throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        // The temporary folder is behind a link, and paths are compared as they are written.
        let path = try #require(temporary.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath)
        let directory = URL(fileURLWithPath: path)
        for path in ["common/a.png", "common/b.png", "common/c.png", "own/x.png", "own/y.png"] {
            let file = directory.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try writeImage(to: file)
        }
        var settings = Settings()
        settings.directory = directory.appendingPathComponent("common").path
        settings.displays = ["3": DisplaySettings(directory: directory.appendingPathComponent("own").path)]
        try body(settings, directory)
    }

    private func names(_ snapshot: Snapshot) -> [String: String] { snapshot.mapValues { ($0 as NSString).lastPathComponent } }

    @Test func `each group follows its own folder`() throws {
        try withLibrary { settings, directory in
            let current = ["1": settings.root.path + "/a.png", "2": settings.root.path + "/a.png",
                           "3": directory.path + "/own/y.png"]
            var images = NextImages(for: displays, current: current, caches: directory), history = History()
            for group in settings.groups(of: displays) { images.choose(for: group, sorting: .ascending, history: &history) }
            try images.validate()
            #expect(names(images.destinations) == ["1": "b.png", "2": "b.png", "3": "x.png"])
            #expect(images.preparations.map { ($0.path as NSString).lastPathComponent } == ["y.png", "c.png"])
        }
    }

    @Test func `only the displays to change get an image`() throws {
        try withLibrary { settings, directory in
            var images = NextImages(for: [displays[1]], current: [:], caches: directory), history = History()
            let group = try #require(settings.groups(of: displays).first { $0.isShared })
            images.choose(for: group, sorting: .random, history: &history)
            #expect(Set(images.destinations.keys) == ["2"])
        }
    }

    @Test func `the prepared image is the next one drawn`() throws {
        try withLibrary { settings, directory in
            let group = DisplayGroup(shared: displays, settings: settings)
            var history = History(), first = NextImages(for: displays, current: [:], caches: directory)
            first.choose(for: group, sorting: .random, history: &history)
            let preparation = try #require(first.preparations.first)
            preparation.run()

            var second = NextImages(for: displays, current: first.destinations, caches: directory)
            second.choose(for: group, sorting: .random, history: &history)
            #expect(Set(second.destinations.values) == [preparation.path])
            let other = Display(id: "9", name: "Larger", size: CGSize(width: 80, height: 80))
            let tooSmall = second.take(preparation.path, for: [other])
            #expect(tooSmall == nil)
            let result = second.take(preparation.path, for: displays), taken = try #require(result)
            #expect(taken.path == preparation.path)
            // The next image can be prepared while the resident reads this one.
            #expect(taken.file?.path == directory.path + "/shown-wallpaper")
            #expect(!FileManager.default.fileExists(atPath: directory.path + "/next-wallpaper"))

            // The order of the settings does not take an image prepared for a random draw.
            var sorted = NextImages(for: displays, current: [:], caches: directory)
            sorted.choose(for: group, sorting: .ascending, history: &history)
            let path = try #require(sorted.destinations["1"])
            let unsorted = sorted.take(path, for: displays)
            #expect(unsorted == nil)
        }
    }

    @Test func `going back finds the pixels of the images that left the screen`() throws {
        try withLibrary { settings, directory in
            let group = DisplayGroup(shared: displays, settings: settings), root = settings.root.path
            var history = History(), current = Snapshot()
            /// Change like the CLI does, and return the image that was already decoded.
            func change(_ choose: (inout NextImages, inout History) throws -> Void) rethrows -> (DecodedImage?, [String]) {
                var images = NextImages(for: displays, current: current, caches: directory)
                try choose(&images, &history)
                images.prepareReturn(history, groups: [group])
                let path = images.destinations["1"]!, taken = images.take(path, for: displays)
                // The resident must read the image that was asked for.
                if let file = taken?.file {
                    let kept = PreparedImage(from: URL(fileURLWithPath: file.path), of: path, filling: pixelSize(displays))
                    #expect(kept != nil)
                }
                images.preparations.forEach { $0.run() }
                current = images.destinations
                return (taken, images.preparations.map { $0.file.lastPathComponent })
            }
            func next() -> (DecodedImage?, [String]) {
                change { images, history in
                    history.remember(current)
                    images.choose(for: group, sorting: .ascending, history: &history)
                }
            }
            func previous() throws -> (DecodedImage?, [String]) {
                try change { images, history in
                    let last = history.back(from: current, displays: displays.map(\.id))
                    images.restore(try #require(last), groups: [group])
                }
            }
            #expect(next().1 == ["next-wallpaper"])
            // a was decoded for its change without a prepared file: decode it again.
            #expect(next().1 == ["next-wallpaper", "previous-wallpaper"])
            // b leaves the screen: its pixels are moved.
            let third = next()
            #expect(third.0?.path == root + "/c.png" && third.1 == ["next-wallpaper"])

            let back = try previous()
            #expect(back.0?.path == root + "/b.png" && back.1 == ["previous-wallpaper"])
            let again = try previous()
            #expect(again.0?.path == root + "/a.png" && again.1 == [])
        }
    }

    @Test func `going back and forth between two images keeps their pixels apart`() throws {
        try withLibrary { settings, directory in
            let group = DisplayGroup(shared: displays, settings: settings), root = settings.root.path
            func snapshot(_ name: String) -> Snapshot { Dictionary(uniqueKeysWithValues: displays.map { ($0.id, "\(root)/\(name).png") }) }
            func save(_ role: PreparedImage.Role, _ name: String) throws {
                try PreparedImage.save("\(root)/\(name).png", collection: nil, filling: pixelSize(displays),
                                       to: PreparedImage.file(role, for: group, in: directory))
            }
            // b is shown. `previous` shows a, and the one after that b again.
            try save(.shown, "b")
            try save(.previous, "a")
            var history = History()
            history.remember(snapshot("b"))
            history.remember(snapshot("a"))
            var images = NextImages(for: displays, current: snapshot("b"), caches: directory)
            let last = history.back(from: snapshot("b"), displays: displays.map(\.id))
            images.restore(try #require(last), groups: [group])
            images.prepareReturn(history, groups: [group])
            let result = images.take(root + "/a.png", for: displays), taken = try #require(result?.file)
            #expect(PreparedImage(from: URL(fileURLWithPath: taken.path), of: root + "/a.png", filling: pixelSize(displays)) != nil)
            #expect(images.preparations.map(\.path) == [root + "/b.png"])
        }
    }

    @Test func `the reason of an empty choice is explained`() throws {
        try withLibrary { settings, directory in
            let group = DisplayGroup(shared: displays, settings: settings)
            var history = History(), missing = NextImages(for: displays, current: [:], caches: directory)
            missing.choose(for: group, collection: "typo", sorting: .random, history: &history)
            #expect(throws: TentureError.noImages(directory: settings.root.path + "/typo")) { try missing.validate() }

            try FileManager.default.removeItem(at: directory.appendingPathComponent("own/y.png"))
            let own = try #require(settings.groups(of: displays).first { !$0.isShared })
            var same = NextImages(for: displays, current: ["3": directory.path + "/own/x.png"], caches: directory)
            same.choose(for: own, sorting: .random, history: &history)
            #expect(throws: TentureError.noDifferentWallpaper) { try same.validate() }

            // The other group still changes.
            same.choose(for: group, sorting: .ascending, history: &history)
            #expect(throws: Never.self) { try same.validate() }
        }
    }
}
