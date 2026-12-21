import Foundation
import Testing
@testable import TentureCore

struct LoginItemTests {
    @Test func `follows the setting without redirecting a working agent`() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let item = LoginItem(directory: directory)
        #expect(item.executable == nil)

        try item.update(enabled: true, executable: "/bin/sh")
        #expect(item.executable == "/bin/sh")
        try item.update(enabled: true, executable: "/bin/ls")
        #expect(item.executable == "/bin/sh")

        try item.install(executable: "/missing")
        try item.update(enabled: true, executable: "/bin/ls")
        #expect(item.executable == "/bin/ls")

        try item.update(enabled: false, executable: "/bin/ls")
        #expect(!FileManager.default.fileExists(atPath: item.file.path))
        #expect(throws: Never.self) { try item.remove() }
    }

    @Test func `saving the setting keeps the other keys`() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Settings.save(mode: .resident, to: file)
        try Settings.save(launchAtLogin: true, to: file)
        let settings = try load(file, fallback: Settings())
        #expect(settings.launchAtLogin == true)
        #expect(settings.mode == .resident)
    }
}
