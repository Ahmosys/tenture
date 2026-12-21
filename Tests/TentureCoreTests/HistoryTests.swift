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

    @Test func `history keeps the last 100 changes`() {
        var history = History()
        for index in 0..<150 { history.remember(["screen": "/\(index)"]) }
        #expect(history.previous.count == 100)
        #expect(history.previous.last == ["screen": "/149"])
    }

    // Files written before the Swift 6 migration must stay readable.
    @Test func `existing history files still decode`() throws {
        let json = Data(#"{"previous":[{"1":"/a"}],"used":{"all":["/a"]}}"#.utf8)
        #expect(try JSONDecoder().decode(History.self, from: json).previous == [["1": "/a"]])
    }
}
