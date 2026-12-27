import CoreGraphics
import Foundation
import Testing
@testable import TentureCore

struct EarlyDecoderTests {
    private let size = CGSize(width: 20, height: 20)

    private func withImages(_ body: (String, String) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = ["a.png", "b.png"].map(directory.appendingPathComponent)
        for file in files { try writeImage(to: file) }
        try body(files[0].path, files[1].path)
    }

    @Test(arguments: [0, 60]) func `the confirmed image is ready whatever the delay`(delay: Double) throws {
        try withImages { first, second in
            let decoder = EarlyDecoder(filling: size, delay: delay)
            decoder.select(first)
            decoder.select(second)
            decoder.confirm(second)
            let image = try #require(decoder.image(second, filling: size))
            #expect(image.path == second && image.frame.width == 40)
            #expect(decoder.image(first, filling: size) == nil)
            #expect(decoder.image(second, filling: CGSize(width: 20, height: 21)) == nil)
        }
    }

    @Test func `nothing is kept without a selection`() throws {
        try withImages { first, _ in
            let decoder = EarlyDecoder(filling: size, delay: 0)
            #expect(decoder.image(first, filling: size) == nil)
            decoder.select(first)
            decoder.select(nil)
            #expect(decoder.image(first, filling: size) == nil)
        }
    }

    @Test func `an edited or missing file is not used`() throws {
        try withImages { first, _ in
            let decoder = EarlyDecoder(filling: size, delay: 0)
            decoder.confirm(first)
            #expect(decoder.image(first, filling: size) != nil)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: first)
            #expect(decoder.image(first, filling: size) == nil)
            decoder.confirm("/missing.png")
            #expect(decoder.image("/missing.png", filling: size) == nil)
        }
    }
}
