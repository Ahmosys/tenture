import Foundation
import Testing
@testable import TentureCore

struct HistoryTests {
    @Test func `shuffle shows every image before repeating`() throws {
        var history = History()
        let files = ["a", "b", "c"].map { URL(fileURLWithPath: "/" + $0) }
        var current = Snapshot()
        for _ in 0..<4 {
            var cycle = Set<String>()
            for _ in files {
                let drawn = history.draw(files, collection: nil, current: current)
                let pick = try #require(drawn).path
                #expect(pick != current["screen"])
                current["screen"] = pick
                cycle.insert(pick)
            }
            #expect(cycle.count == files.count)
        }
    }

    @Test func `draw returns nothing when the only image is displayed`() {
        var history = History()
        let drawn = history.draw([URL(fileURLWithPath: "/a")], collection: nil, current: ["screen": "/a"])
        #expect(drawn == nil)
    }

    @Test func `a prepared image is drawn while it is valid`() {
        let files = (0..<50).map { URL(fileURLWithPath: "/\($0)") }
        var history = History()
        let prepared = history.draw(files, collection: nil, current: [:], preferring: "/7")
        #expect(prepared?.path == "/7")
        // Already drawn in this cycle, on screen, or gone from the library.
        for (current, path) in [([:], "/7"), (["screen": "/8"], "/8"), ([:], "/missing")] as [(Snapshot, String)] {
            let drawn = history.draw(files, collection: nil, current: current, preferring: path)
            #expect(drawn != nil && drawn?.path != path)
        }
    }

    @Test func `back skips missing files`() {
        var history = History()
        let original = ["left": "/bin/sh", "right": "/bin/ls"]
        history.remember(original)
        history.remember(["left": "/missing-image", "right": "/missing-image"])
        let first = history.back(from: [:], displays: ["left", "right"])
        let second = history.back(from: [:], displays: ["left", "right"])
        #expect(first == original)
        #expect(second == nil)
    }

    @Test func `back shares a single image with a new display`() {
        var history = History()
        history.remember(["left": "/bin/sh"])
        let restored = history.back(from: [:], displays: ["external"])
        #expect(restored == ["external": "/bin/sh"])
    }

    @Test func `going back on one display leaves the history of the others`() {
        var history = History()
        // Left went from sh to ls to cat, then right from sh to ls.
        history.remember(["left": "/bin/sh", "right": "/bin/sh"])
        history.remember(["left": "/bin/ls", "right": "/bin/sh"])
        history.remember(["left": "/missing-image", "right": "/bin/sh"])
        history.remember(["left": "/bin/cat", "right": "/bin/sh"])
        var current = ["left": "/bin/cat", "right": "/bin/ls"]
        for expected in ["/bin/ls", "/bin/sh"] {
            let path = history.back(from: current, on: "left")
            #expect(path == expected)
            current["left"] = path
        }
        let end = history.back(from: current, on: "left")
        #expect(end == nil)
        let right = history.back(from: current, displays: ["left", "right"])
        #expect(right == ["left": "/bin/sh", "right": "/bin/sh"])
    }

    @Test func `history keeps the last 100 changes`() {
        var history = History()
        for index in 0..<150 { history.remember(["screen": "/\(index)"]) }
        #expect(history.previous.count == 100)
        #expect(history.previous.last == ["screen": "/149"])
    }

    @Test func `the resident resumes its own history unless the native one is newer`() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let resident = folder.appendingPathComponent("resident"), native = folder.appendingPathComponent("native")
        func write(_ path: String, to file: URL, at seconds: Double) throws {
            var history = History()
            history.remember(["screen": path])
            try JSONEncoder().encode(history).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: seconds)],
                                                  ofItemAtPath: file.path)
        }
        func replacement() throws -> String? {
            try History.replacing(resident, ifOlderThan: native)?.previous.last?["screen"]
        }

        #expect(try History.replacing(resident, ifOlderThan: native)?.previous.isEmpty == true)
        try write("/native", to: native, at: 1_000)
        #expect(try replacement() == "/native")
        try write("/resident", to: resident, at: 2_000)
        #expect(try replacement() == nil)
        try write("/native", to: native, at: 3_000)
        #expect(try replacement() == "/native")
        try Data("damaged".utf8).write(to: resident)
        #expect(try replacement() == "/native")
    }

    // Files written before the Swift 6 migration must stay readable.
    @Test func `existing history files still decode`() throws {
        let json = Data(#"{"previous":[{"1":"/a"}],"used":{"all":["/a"]}}"#.utf8)
        var history = try JSONDecoder().decode(History.self, from: json)
        #expect(history.previous == [["1": "/a"]] && history.lastChanges.isEmpty)
        let date = Date(timeIntervalSince1970: 1_000)
        history.markChanged(["1"], at: date)
        #expect(try JSONDecoder().decode(History.self, from: JSONEncoder().encode(history)).lastChanges == ["1": date])
    }
}
