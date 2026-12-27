import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import TentureCore

struct JPEGTests {
    /// Write a gradient with a strong color in each corner, and run a test with its file.
    private func withJPEG(space name: CFString = CGColorSpace.sRGB, width: Int = 640, height: Int = 400,
                          properties: [CFString: Any] = [:], _ body: (URL) throws -> Void) throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: file) }
        let space = try #require(CGColorSpace(name: name))
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let components: [[CGFloat]] = [[1, 0, 0, 1], [0, 1, 0, 1], [0, 0, 1, 1]]
        let colors = components.map { CGColor(colorSpace: space, components: $0)! }
        let gradient = try #require(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil))
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        let output = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(output, try #require(context.makeImage()),
                                   properties.merging([kCGImageDestinationLossyCompressionQuality: 0.9]) { $1 } as CFDictionary)
        #expect(CGImageDestinationFinalize(output))
        try body(file)
    }

    private func dimensions(_ data: Data) -> [Int]? {
        data.withUnsafeBytes(FastJPEG.dimensions).map { [$0.width, $0.height] }
    }

    @Test(arguments: [false, true], [CGSize(width: 9999, height: 1), CGSize(width: 300, height: 100)])
    func `both decoders give the same picture`(isWide: Bool, size: CGSize) throws {
        try withJPEG(space: isWide ? CGColorSpace.displayP3 : CGColorSpace.sRGB) { file in
            // A machine without this decoder, such as a virtual one, always uses ImageIO.
            guard let fast = FastJPEG.decode(file.path, filling: size, minPixels: 0) else { return }
            let slow = try DecodedImage(decodeImage(file.path, filling: size, cache: false), path: file.path)
            #expect(fast.frame.width == slow.frame.width && abs(fast.frame.height - slow.frame.height) <= 1)
            #expect(fast.frame.profile == slow.frame.profile)
            #expect(fast.pixels.count == fast.frame.byteCount)
            let rows = min(fast.frame.height, slow.frame.height) * fast.frame.rowBytes
            var total = 0
            for index in 0..<rows { total += abs(Int(fast.pixels[index]) - Int(slow.pixels[index])) }
            #expect(Double(total) / Double(rows) < 2)
        }
    }

    @Test func `only the usual files are accepted`() throws {
        try withJPEG { file in
            let data = try Data(contentsOf: file)
            #expect(dimensions(data) == [640, 400])
            let start = try #require(data.firstRange(of: Data([0xff, 0xc0])))
            /// Change one byte, counted from the segment that holds the size.
            func edited(_ offset: Int, _ value: UInt8) -> Data {
                var copy = data
                copy[start.lowerBound + offset] = value
                return copy
            }
            #expect(dimensions(edited(1, 0xc2)) == nil) // progressive
            #expect(dimensions(edited(4, 12)) == nil) // 12 bits
            #expect(dimensions(edited(9, 4)) == nil) // CMYK
            let adobe = Data([0xff, 0xee, 0, 14]) + Data("Adobe".utf8) + Data([0, 100, 0, 0, 0, 0])
            #expect(dimensions(data.prefix(2) + adobe + [1] + data.dropFirst(2)) == [640, 400])
            #expect(dimensions(data.prefix(2) + adobe + [0] + data.dropFirst(2)) == nil) // RGB
            for count in [0, 1, 3, start.lowerBound + 5] { #expect(dimensions(data.prefix(count)) == nil) }
            #expect(dimensions(Data(repeating: 0xff, count: 100)) == nil)
        }
    }

    @Test func `turned photos are left to ImageIO`() throws {
        try withJPEG(properties: [kCGImagePropertyOrientation: 6]) { file in
            #expect(FastJPEG.decode(file.path, filling: CGSize(width: 100, height: 100), minPixels: 0) == nil)
            let image = try DecodedImage(file.path, filling: CGSize(width: 9999, height: 9999))
            #expect(image.frame.width == 400 && image.frame.height == 640)
        }
    }

    @Test func `a damaged file does not crash`() throws {
        try withJPEG { file in
            try Data(contentsOf: file).prefix(3000).write(to: file)
            _ = FastJPEG.decode(file.path, filling: CGSize(width: 100, height: 100), minPixels: 0)
        }
    }
}
