import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import TentureCore

struct ThumbnailTests {
    /// Write a plain 80x40 PNG.
    private func writeImage(to file: URL) throws {
        let context = try #require(CGContext(
            data: nil, width: 80, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let output = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(output, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(output))
    }

    @Test func `thumbnails are cached, repaired and renewed`() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("a.png")
        try writeImage(to: file)
        let thumbnails = Thumbnails(directory: directory.appendingPathComponent("cache"), size: CGSize(width: 20, height: 20))

        let image = try #require(await thumbnails.image(for: file))
        #expect(image.width == 40 && image.height == 20)
        let cached = try #require(thumbnails.cacheFile(for: file))
        #expect(try decodeImage(cached.path, filling: thumbnails.size).width == 40)

        try Data("damaged".utf8).write(to: cached)
        #expect(await thumbnails.image(for: file) != nil)
        #expect(throws: Never.self) { try decodeImage(cached.path, filling: thumbnails.size) }

        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: file.path)
        #expect(thumbnails.cacheFile(for: file) != cached)
    }

    @Test func `unreadable files have no thumbnail`() async {
        let thumbnails = Thumbnails(directory: URL(fileURLWithPath: "/missing"), size: CGSize(width: 20, height: 20))
        #expect(await thumbnails.image(for: URL(fileURLWithPath: "/missing.png")) == nil)
    }
}
