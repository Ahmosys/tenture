import Foundation
import Testing
@testable import TentureCore

struct ChangeCommandTests {
    @Test func `runs once per image, with the displays that show it`() {
        let displays = [("1", "Built-in"), ("2", "DELL"), ("3", "LG")].map { Display(id: $0.0, name: $0.1, size: .zero) }
        let changes = ChangeCommand.all(for: ["1": "/b.png", "2": "/a.png", "3": "/b.png"], on: displays)
        #expect(changes == [ChangeCommand(path: "/a.png", displays: ["DELL"]),
                            ChangeCommand(path: "/b.png", displays: ["Built-in", "LG"])])
        // A display left alone by the change does not count.
        #expect(ChangeCommand.all(for: ["2": "/a.png"], on: displays).map(\.displays) == [["DELL"]])
    }

    @Test func `the commands run one after the other, with untouched paths, and their output is kept`() async throws {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: log) }
        try Data("old output\n".utf8).write(to: log)
        let path = #"/walls/it's "$(echo unsafe)"; é.png"#
        let changes = [ChangeCommand(path: path, displays: ["Built-in", "LG"]), ChangeCommand(path: "/b.png", displays: ["DELL"])]
        // The first command fails, which must not prevent the second one.
        try ChangeCommand.run(#"echo "$TENTURE_WALLPAPER"; sleep 0.2; echo "$TENTURE_DISPLAYS, done" >&2; exit 1"#, for: changes, log: log)
        var output = ""
        for _ in 0..<100 where !output.hasSuffix("DELL, done\n") {
            try await Task.sleep(for: .milliseconds(50))
            output = try String(contentsOf: log, encoding: .utf8)
        }
        #expect(output == path + "\nBuilt-in\nLG, done\n/b.png\nDELL, done\n")
    }
}
