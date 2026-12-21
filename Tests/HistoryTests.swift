import Foundation

@main struct HistoryTests {
    static func main() {
        testShuffle()
        testBack()
        print("Shuffle and display history checks passed")
    }
    static func testShuffle() {
        var state = History()
        let files = ["a","b","c"].map { URL(fileURLWithPath: "/" + $0) }
        var snapshot = Snapshot()
        for _ in 0..<4 {
            var cycle = Set<String>()
            for _ in files {
                let pick = state.draw(files, collection: nil, current: snapshot)!.path
                precondition(pick != snapshot["screen"])
                snapshot["screen"] = pick
                cycle.insert(pick)
            }
            precondition(cycle.count == files.count)
        }
        precondition(state.draw([files[0]], collection: nil, current: ["screen":"/a"]) == nil)
    }

    static func testBack() {
        var state = History()
        let original = ["left":"/bin/sh", "right":"/bin/ls"]
        state.remember(original)
        state.remember(["left":"/missing-image", "right":"/missing-image"])
        precondition(state.back(from: [:], displays: ["left","right"]) == original)
        precondition(state.back(from: [:], displays: ["left","right"]) == nil)
        state.remember(["left":"/bin/sh"])
        precondition(state.back(from: [:], displays: ["external"]) == ["external":"/bin/sh"])
    }
}
