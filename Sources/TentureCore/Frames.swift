import CoreGraphics
import CoreVideo
import Foundation
import IOSurface

package struct RenderRequest: Codable, Equatable, Sendable {
    package let paths: Snapshot
    package let effect: Effect
    package let seconds: Double

    package init(paths: Snapshot, effect: Effect, seconds: Double) {
        self.paths = paths
        self.effect = effect
        self.seconds = seconds
    }
}

// The short-lived CLI decodes images, so ImageIO caches never stay in the
// resident. Layout: UInt32 header length (little endian), JSON header, then
// packed BGRA rows, once per unique wallpaper.
package enum FramePayload {
    private struct Frame: Codable {
        let path: String
        let width: Int
        let height: Int
        let profile: Data?

        var rowBytes: Int { width * 4 }
        var byteCount: Int { rowBytes * height }
    }

    private struct Header: Codable {
        let request: RenderRequest
        let frames: [Frame]
    }

    private static let maxBytes = 512 * 1024 * 1024
    private static let prefix = MemoryLayout<UInt32>.size
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

    // Keep the source profile so wide-gamut images are not clipped to sRGB.
    private static func profile(of image: CGImage) -> Data? {
        guard let space = image.colorSpace, space.model == .rgb, space.supportsOutput else { return nil }
        return space.copyICCData() as Data?
    }

    private static func colorSpace(_ profile: Data?) -> CGColorSpace {
        profile.flatMap { CGColorSpace(iccData: $0 as CFData) } ?? sRGB
    }

    package static func encode(_ request: RenderRequest, images: [String: CGImage]) throws -> Data {
        let sources = images.map { path, image in
            (frame: Frame(path: path, width: image.width, height: image.height, profile: profile(of: image)),
             image: image)
        }
        let header = try JSONEncoder().encode(Header(request: request, frames: sources.map(\.frame)))
        let total = sources.reduce(prefix + header.count) { $0 + $1.frame.byteCount }
        guard total <= maxBytes else { throw TentureError.frameTooLarge }

        var data = Data(count: total)
        try data.withUnsafeMutableBytes { bytes in
            bytes.storeBytes(of: UInt32(header.count).littleEndian, as: UInt32.self)
            bytes[prefix...].copyBytes(from: header)
            var offset = prefix + header.count
            for (frame, image) in sources {
                let pixels = UnsafeMutableRawBufferPointer(rebasing: bytes[offset..<offset + frame.byteCount])
                guard let context = CGContext(data: pixels.baseAddress, width: frame.width, height: frame.height,
                                              bitsPerComponent: 8, bytesPerRow: frame.rowBytes,
                                              space: colorSpace(frame.profile), bitmapInfo: format)
                else { throw TentureError.cannotDecode(path: frame.path) }
                context.setBlendMode(.copy)
                context.draw(image, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
                offset += frame.byteCount
            }
        }
        return data
    }

    // One surface per unique image, shared by every display that shows it.
    // Takes the message bytes in place: bridging the CFData to Data copies the
    // whole image, and malloc then keeps those pages in the resident.
    package static func decode(_ bytes: UnsafeRawBufferPointer,
                               displays: Set<String>) throws -> (RenderRequest, [String: IOSurface]) {
        guard bytes.count <= maxBytes else { throw TentureError.frameTooLarge }
        guard bytes.count > prefix else { throw TentureError.invalidFrame("too short") }
        let length = Int(UInt32(littleEndian: bytes.loadUnaligned(as: UInt32.self)))
        guard length <= bytes.count - prefix else { throw TentureError.invalidFrame("truncated header") }
        let header = try JSONDecoder().decode(Header.self, from: Data(bytes[prefix..<prefix + length]))
        let request = header.request
        _ = try validDuration(request.seconds)
        guard !displays.isEmpty, Set(request.paths.keys) == displays
        else { throw TentureError.invalidFrame("displays changed") }
        guard header.frames.count <= displays.count,
              Set(header.frames.map(\.path)) == Set(request.paths.values)
        else { throw TentureError.invalidFrame("images do not match the request") }

        var offset = prefix + length
        var surfaces = [String: IOSurface]()
        for frame in header.frames {
            guard (1...32768).contains(frame.width), (1...32768).contains(frame.height),
                  frame.byteCount <= bytes.count - offset, surfaces[frame.path] == nil
            else { throw TentureError.invalidFrame("bad image size") }
            surfaces[frame.path] = try surface(frame, pixels: bytes[offset..<offset + frame.byteCount])
            offset += frame.byteCount
        }
        guard offset == bytes.count else { throw TentureError.invalidFrame("trailing data") }
        return (request, surfaces)
    }

    private static func surface(_ frame: Frame, pixels: Slice<UnsafeRawBufferPointer>) throws -> IOSurface {
        guard let surface = IOSurface(properties: [
            .width: frame.width, .height: frame.height,
            .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA,
        ]), surface.lock(options: [], seed: nil) == 0 else { throw TentureError.invalidFrame("no graphics memory") }
        defer { surface.unlock(options: [], seed: nil) }
        let target = UnsafeMutableRawBufferPointer(start: surface.baseAddress, count: surface.allocationSize)
        for row in 0..<frame.height {
            let source = pixels.startIndex + row * frame.rowBytes
            let destination = row * surface.bytesPerRow
            target[destination..<destination + frame.rowBytes].copyBytes(from: pixels[source..<source + frame.rowBytes])
        }
        if let properties = colorSpace(frame.profile).copyPropertyList() {
            IOSurfaceSetValue(surface, kIOSurfaceColorSpace, properties)
        }
        return surface
    }
}
