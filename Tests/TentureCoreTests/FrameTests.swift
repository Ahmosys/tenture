import CoreGraphics
import Foundation
import IOSurface
import Testing
@testable import TentureCore

struct FrameTests {
    private let request = RenderRequest(paths: ["1": "/a", "2": "/a"], effect: .wipe, seconds: 1)

    private func payload(space name: CFString = CGColorSpace.displayP3) throws -> Data {
        let space = try #require(CGColorSpace(name: name))
        let context = try #require(CGContext(
            data: nil, width: 3, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(colorSpace: space, components: [1, 0, 0, 1])!)
        context.fill(CGRect(x: 0, y: 0, width: 3, height: 2))
        let image = try #require(context.makeImage())
        return try FramePayload.encode(request, images: [DecodedImage(image, path: "/a")])
    }

    private func decode(_ data: Data, displays: Set<String>) throws -> (RenderRequest, [String: IOSurface]) {
        try data.withUnsafeBytes { try FramePayload.decode($0, displays: displays) }
    }

    @Test func `round trip keeps wide-gamut pixels and shares one surface`() throws {
        let (decoded, surfaces) = try decode(payload(), displays: ["1", "2"])
        #expect(decoded == request)
        #expect(surfaces.count == 1)
        let surface = try #require(surfaces["/a"])
        #expect(surface.width == 3 && surface.height == 2)
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        let lastPixel = surface.baseAddress + surface.bytesPerRow + 8
        #expect((0..<4).map { lastPixel.load(fromByteOffset: $0, as: UInt8.self) } == [0, 0, 255, 255])
    }

    @Test(arguments: [0, 3, 20, -1])
    func `truncated payloads are rejected`(count: Int) throws {
        let data = try payload()
        #expect(throws: (any Error).self) {
            try decode(data.prefix(count < 0 ? data.count + count : count), displays: ["1", "2"])
        }
    }

    @Test func `trailing bytes and changed displays are rejected`() throws {
        let data = try payload()
        #expect(throws: TentureError.self) { try decode(data + [0], displays: ["1", "2"]) }
        #expect(throws: TentureError.self) { try decode(data, displays: ["1"]) }
    }

    @Test func `pixels can stay in a file of the right size`() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("a.png"), next = directory.appendingPathComponent("next")
        let shown = directory.appendingPathComponent("shown"), size = CGSize(width: 21, height: 20)
        try writeImage(to: source, width: 83, height: 41)
        try PreparedImage.save(source.path, collection: nil, filling: size, to: next)
        let image = try #require(PreparedImage(from: next, collection: nil, filling: size)).moved(to: shown)
        let request = RenderRequest(paths: ["1": source.path], effect: .fade, seconds: 1)
        let data = try FramePayload.encode(request, images: [image])
        #expect(image.file?.path == shown.path)

        let surface = try #require(decode(data, displays: ["1"]).1[source.path])
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        for row in 0..<image.frame.height {
            let start = image.pixels.startIndex + row * image.frame.rowBytes
            let expected = image.pixels[start..<start + image.frame.rowBytes]
            #expect(Data(bytes: surface.baseAddress + row * surface.bytesPerRow, count: image.frame.rowBytes) == expected)
        }

        try Data(contentsOf: shown).dropLast().write(to: shown)
        #expect(throws: TentureError.self) { try decode(data, displays: ["1"]) }
        #expect(!image.hasLostFile)
        try FileManager.default.removeItem(at: shown)
        #expect(throws: TentureError.self) { try decode(data, displays: ["1"]) }
        #expect(image.hasLostFile)
        let whole = try FramePayload.encode(request, images: [image.withoutFile])
        #expect(throws: Never.self) { try decode(whole, displays: ["1"]) }
    }

    @Test func `a request can leave some displays alone`() throws {
        #expect(try decode(payload(), displays: ["1", "2", "3"]).0 == request)
    }

    /// A phone stores a portrait photo as a turned landscape one.
    @Test(arguments: [(1, 300, 200), (6, 200, 300), (8, 200, 300)])
    func `turned photos still fill the area`(orientation: Int, width: Int, height: Int) throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: file) }
        try writeImage(to: file, width: 600, height: 400, orientation: orientation)
        let image = try decodeImage(file.path, filling: CGSize(width: 200, height: 200))
        #expect(image.width == width && image.height == height)
    }

    @Test func `a missing file cannot be decoded`() {
        #expect(throws: TentureError.cannotDecode(path: "/missing")) {
            try decodeImage("/missing", filling: CGSize(width: 10, height: 10))
        }
    }
}
