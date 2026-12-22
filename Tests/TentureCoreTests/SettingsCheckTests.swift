import Foundation
import Testing
@testable import TentureCore

struct SettingsCheckTests {
    private func withFile(_ json: String, _ body: (URL) throws -> Void) throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(json.utf8).write(to: file)
        try body(file)
    }

    @Test(arguments: [
        (#"{"sorting":"asc"}"#, #"sorting: "asc" is not one of random, ascending, descending"#),
        (#"{"displays":{"dell":{"sorting":"asc"}}}"#, #"displays.dell.sorting: "asc" is not one of random, ascending, descending"#),
        (#"{"displays":{"dell":{"autoChange":"5s"}}}"#,
         #"displays.dell.autoChange: "5s" is not an interval from 10s to 7d, such as 30s, 10m or 1h30m"#),
        (#"{"duration":9}"#, "duration: Duration 9.0 is outside 0.1...5 seconds"),
        (#"{"background":"red"}"#, "background: red is not a #rrggbb color"),
    ])
    func `a wrong value is explained with its key`(json: String, reason: String) throws {
        try withFile(json) { file in
            #expect(throws: TentureError.unreadable(path: file.path, reason: reason)) { try Settings.warnings(in: file) }
        }
    }

    @Test func `a syntax error is located`() throws {
        try withFile("{\n  \"duration\": 1,,\n}") { file in
            let error = #expect(throws: TentureError.self) { try Settings.warnings(in: file) }
            #expect(error?.localizedDescription.contains("line 2") == true)
        }
    }

    @Test func `unknown keys and missing folders are reported`() throws {
        try withFile(#"{"$schema":"x","directory":"/bin","folder":"x","displays":{"dell":{"directory":"/missing","mode":"x"}}}"#) { file in
            let warnings = try Settings.warnings(in: file)
            #expect(warnings == [
                "folder: unknown key, ignored", "displays.dell.mode: unknown key, ignored",
                "displays.dell.directory: no folder at /missing",
            ])
        }
        try withFile(#"{"directory":"/bin"}"#) { file in
            let warnings = try Settings.warnings(in: file)
            #expect(warnings.isEmpty)
        }
    }
}
