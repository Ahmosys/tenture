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
            #expect(text.contains(#""note" : "mine""#))
            #expect(text.contains(#""duration" : 1.1,"#))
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
            #expect(settings.images().map(\.lastPathComponent) == ["1.png", "2.JPG"])
            #expect(settings.images(collection: "b").map(\.lastPathComponent) == ["2.JPG"])
        }
    }
}
