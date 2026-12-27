import CoreGraphics
import Foundation
import Testing
@testable import TentureCore

struct PreparedImageTests {
    private let size = CGSize(width: 20, height: 20)

    @Test func `a prepared image is read back until something changes`() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("a.png"), file = directory.appendingPathComponent("cache/next")
        try writeImage(to: source)
        func load(_ collection: String? = "nature", _ size: CGSize? = nil) -> PreparedImage? {
            PreparedImage(from: file, collection: collection, filling: size ?? self.size)
        }
        #expect(load() == nil)

        try PreparedImage.save(source.path, collection: "nature", filling: size, to: file)
        let image = try #require(load()).image
        let decoded = try DecodedImage(source.path, filling: size)
        #expect(image.frame == decoded.frame && image.pixels == decoded.pixels)
        #expect(load(nil) == nil)
        #expect(load("nature", CGSize(width: 40, height: 20)) == nil)

        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: source.path)
        #expect(load() == nil)

        try PreparedImage.save(source.path, collection: "nature", filling: size, to: file)
        try Data(contentsOf: file).dropLast().write(to: file)
        #expect(load() == nil)
    }

    @Test func `the images of displays without their own settings are deleted`() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let displays = ["1", "2"].map { Display(id: $0, name: "Screen", size: size) }
        var settings = Settings()
        settings.displays = ["1": DisplaySettings(), "2": DisplaySettings()]
        for group in settings.groups(of: displays) {
            try Data().write(to: PreparedImage.file(for: group, in: directory))
        }
        for name in ["next-wallpaper", "shown-wallpaper-1", "shown-wallpaper-2", "thumbnails"] { try Data().write(to: directory.appendingPathComponent(name)) }
        settings.displays["1"] = nil
        PreparedImage.removeUnused(keeping: settings.groups(of: displays), in: directory)
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: directory.path))
            == ["next-wallpaper", "next-wallpaper-2", "shown-wallpaper-2", "thumbnails"])
        settings.displays["1"] = DisplaySettings()
        PreparedImage.removeUnused(keeping: settings.groups(of: displays), in: directory)
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: directory.path))
            == ["next-wallpaper-2", "shown-wallpaper-2", "thumbnails"])
    }
}
