import Foundation
import Testing
@testable import TentureCore

struct ChangeCommandTests {
    @Test func `runs once per image, with the displays that show it`() {
        let displays = [("1", "Built-in"), ("2", "DELL"), ("3", "LG")].map { Display(id: $0.0, name: $0.1, size: .zero) }
        let changes = ChangeCommand.all(for: ["1": "/b.png", "2": "/a.png", "3": "/b.png"], on: displays)
        #expect(changes == [ChangeCommand(path: "/a.png", displays: ["DELL"]),
                            ChangeCommand(path: "/b.png", displays: ["Built-in", "LG"])])
        #expect(changes.last?.environment == ["TENTURE_WALLPAPER": "/b.png", "TENTURE_DISPLAYS": "Built-in\nLG"])
        // A display left alone by the change does not count.
        #expect(ChangeCommand.all(for: ["2": "/a.png"], on: displays).map(\.displays) == [["DELL"]])
    }

    @Test func `the command gets the path untouched, and its output is kept`() async throws {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: log) }
        try Data("old output\n".utf8).write(to: log)
        let path = #"/walls/it's "$(echo unsafe)"; é.png"#
        try ChangeCommand.run(#"echo "$TENTURE_WALLPAPER"; echo done >&2"#, for: [ChangeCommand(path: path, displays: [])], log: log)
        var output = ""
        for _ in 0..<100 where !output.hasSuffix("done\n") {
            try await Task.sleep(for: .milliseconds(50))
            output = try String(contentsOf: log, encoding: .utf8)
        }
        #expect(output == path + "\ndone\n")
    }
}
