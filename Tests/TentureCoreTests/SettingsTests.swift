import Foundation
import Testing
@testable import TentureCore

struct SettingsTests {
    private func withDirectory(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    @Test func `saving the mode keeps other keys and exact numbers`() throws {
        try withDirectory { directory in
            let file = directory.appendingPathComponent("config.json")
            try Data(#"{"directory":"~/x","exclude":[],"transition":"wipe","duration":1.1,"note":"mine"}"#.utf8).write(to: file)
            try Settings.save(mode: .resident, to: file)
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text.contains(#""note":"mine""#))
            #expect(text.contains(#""duration":1.1,"#))
            let saved = try load(file, fallback: Settings())
            #expect(saved.mode == .resident)
            #expect(saved.syncNative == nil)
        }
    }

    @Test func `saving the mode creates missing settings`() throws {
        try withDirectory { directory in
            let file = directory.appendingPathComponent("new/config.json")
            try Settings.save(mode: .native, to: file)
            #expect(try load(file, fallback: Settings()).transition == .random)
        }
    }

    @Test func `missing settings are created, existing ones are kept`() throws {
        try withDirectory { directory in
            let file = directory.appendingPathComponent("new/config.json")
            try Settings.createIfMissing(file)
            #expect(try load(file, fallback: Settings()).directory == Settings().directory)
            try Data("not JSON".utf8).write(to: file)
            try Settings.createIfMissing(file)
            #expect(try String(contentsOf: file, encoding: .utf8) == "not JSON")
        }
    }

    @Test func `the interval of automatic changes is saved and turned off`() throws {
        try withDirectory { directory in
            let file = directory.appendingPathComponent("config.json")
            for interval in [try Interval("1h30m"), .off] {
                try Settings.save(autoChange: interval, to: file)
                #expect(try load(file, fallback: Settings()).autoChange == interval)
            }
            // Written by hand, a number is in minutes.
            let json = #"{"directory":"/","exclude":[],"transition":"fade","duration":1,"autoChange":30,"sorting":"ascending"}"#
            try Data(json.utf8).write(to: file)
            let settings = try load(file, fallback: Settings())
            #expect(settings.autoChange?.seconds == 1800 && settings.sorting == .ascending)
            // The interval of a display is not the general one.
            try Data(#"{"displays":{"dell":{"autoChange":"5m"}},"autoChange":"1h"}"#.utf8).write(to: file)
            try Settings.save(autoChange: .off, to: file)
            let saved = try load(file, fallback: Settings())
            let dell = DisplaySettings(autoChange: try Interval("5m"))
            #expect(saved.autoChange == .off && saved.displays == ["dell": dell])
        }
    }

    @Test func `missing keys take their defaults, wrong values are errors`() throws {
        try withDirectory { directory in
            let file = directory.appendingPathComponent("config.json")
            let defaults = Settings()
            try Data("{}".utf8).write(to: file)
            let empty = try load(file, fallback: Settings())
            #expect(empty.directory == defaults.directory && empty.exclude.isEmpty)
            #expect(empty.transition == defaults.transition && empty.duration == defaults.duration)

            try Data(#"{"directory":"/walls"}"#.utf8).write(to: file)
            try Settings.save(mode: .resident, to: file)
            let partial = try load(file, fallback: Settings())
            #expect(partial.directory == "/walls" && partial.mode == .resident && partial.duration == defaults.duration)

            for wrong in [#"{"duration":"long"}"#, #"{"angle":-90}"#] {
                try Data(wrong.utf8).write(to: file)
                #expect(throws: TentureError.self) { try load(file, fallback: Settings()) }
            }
        }
    }

    @Test func `a damaged file is an error`() throws {
        try withDirectory { directory in
            let file = directory.appendingPathComponent("config.json")
            try Data("{".utf8).write(to: file)
            #expect(throws: TentureError.self) { try load(file, fallback: Settings()) }
        }
    }

    @Test func `images honors exclusions and collections`() throws {
        try withDirectory { directory in
            for path in ["a/1.png", "b/2.JPG", "avatars/3.png", "a/notes.txt"] {
                let file = directory.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data().write(to: file)
            }
            var settings = Settings()
            settings.directory = directory.path
            settings.exclude = ["avatars"]
            #expect(settings.images().map(\.lastPathComponent) == ["1.png", "2.JPG"])
            #expect(settings.images(collection: "b").map(\.lastPathComponent) == ["2.JPG"])

            // The library itself can be a link, but not what it contains.
            let link = directory.appendingPathComponent("link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: directory.appendingPathComponent("a"))
            #expect(settings.images().map(\.lastPathComponent) == ["1.png", "2.JPG"])
            settings.directory = link.path
            #expect(settings.images().map(\.lastPathComponent) == ["1.png"])
        }
    }

    @Test func `the example is valid, holds the defaults and keeps its comments`() throws {
        let example = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../config.example.jsonc").standardizedFileURL
        let settings = try load(example, fallback: Settings())
        let defaults = Settings()
        #expect(settings.directory == defaults.directory && settings.exclude == defaults.exclude)
        #expect(settings.transition == defaults.transition && settings.duration == defaults.duration)
        #expect(settings.angle == defaults.angle)
        #expect(settings.syncNative == true && settings.launchAtLogin == false && settings.mode == nil)
        #expect(settings.autoChange == .off && settings.sorting == .random && settings.layout == defaults.layout && settings.displays.isEmpty)
        #expect(settings.onChange == "" && settings.pickerStyle == .standard && settings.escClearsSearch == true)

        try withDirectory { directory in
            let file = directory.appendingPathComponent("config.json")
            let original = try String(contentsOf: example, encoding: .utf8)
            try original.write(to: file, atomically: true, encoding: .utf8)
            try Settings.save(launchAtLogin: true, to: file)
            #expect(try String(contentsOf: file, encoding: .utf8)
                == original.replacingOccurrences(of: #""launchAtLogin": false"#, with: #""launchAtLogin": true"#))
            // The key is commented out in the example, so it is added.
            try Settings.save(mode: .native, to: file)
            try Settings.save(mode: .resident, to: file)
            let saved = try load(file, fallback: Settings())
            #expect(saved.mode == .resident && saved.launchAtLogin == true)
            // Finds a setting missing from the example, or forgotten in `Settings.init(from:)`.
            for (name, value) in Mirror(reflecting: saved).children {
                #expect(String(describing: value) != "nil", "\(name ?? "") was not read")
            }
            #expect(try String(contentsOf: file, encoding: .utf8).contains("// Length of the animation"))
        }
    }

    @Test(arguments: [
        (#"{"a":{"k":1},"k":2}"#, #"{"a":{"k":1},"k":true}"#),
        (#"{"a":"k","b":"\"k\":","k" /* : */ : "x"}"#, #"{"a":"k","b":"\"k\":","k" /* : */ : true}"#),
        ("{}", "{\n  \"k\": true,}"),
        ("// {\n{\"k\":0}", "// {\n{\"k\":true}"),
    ])
    func `edits only the top-level key`(source: String, result: String) {
        var json = JSONText(text: source)
        let changed = json.set("k", to: "true")
        #expect(changed)
        #expect(json.text == result)
    }

    @Test func `text without an object is refused`() {
        var json = JSONText(text: "// nothing")
        let changed = json.set("k", to: "true")
        #expect(!changed)
    }
}
