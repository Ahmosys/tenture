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
}
