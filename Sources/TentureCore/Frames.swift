import CoreGraphics
import CoreVideo
import Foundation
import IOSurface

/// A wallpaper change, ready to be drawn.
package struct RenderRequest: Codable, Equatable, Sendable {
    /// Image to show on each display.
    package let paths: Snapshot
    /// Animation to play.
    package let effect: Effect
    /// Length of the animation.
    package let seconds: Double

    /// Create a request.
    package init(paths: Snapshot, effect: Effect, seconds: Double) {
        self.paths = paths
        self.effect = effect
        self.seconds = seconds
    }
}

/// Message carrying decoded images from the CLI to the resident.
///
/// The short-lived CLI decodes the images, so ImageIO caches never stay in the resident.
///
/// Layout: `UInt32` header length (little endian), JSON header, then packed BGRA rows, once per unique
/// wallpaper.
package enum FramePayload {
    /// Description of one image. Its pixels follow the header, in the same order.
    private struct Frame: Codable {
        let path: String
        let width: Int
        let height: Int
        /// ICC profile of the pixels, or `nil` for sRGB.
        let profile: Data?

        /// Bytes per row, without padding.
        var rowBytes: Int { width * 4 }
        /// Bytes of the whole image.
        var byteCount: Int { rowBytes * height }
    }

    /// JSON part of the message.
    private struct Header: Codable {
        let request: RenderRequest
        let frames: [Frame]
    }

    /// Largest message accepted, 512 MB.
    private static let maxBytes = 512 * 1024 * 1024
    /// Size of the header length.
    private static let prefix = MemoryLayout<UInt32>.size
    /// Color space of images without a usable profile.
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    /// Premultiplied BGRA, the native format of the surfaces.
    private static let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

    /// Return the source profile, so wide-gamut images are not clipped to sRGB.
    private static func profile(of image: CGImage) -> Data? {
        guard let space = image.colorSpace, space.model == .rgb, space.supportsOutput else { return nil }
        return space.copyICCData() as Data?
    }

    /// Return the color space of an ICC profile, or sRGB.
    private static func colorSpace(_ profile: Data?) -> CGColorSpace {
        profile.flatMap { CGColorSpace(iccData: $0 as CFData) } ?? sRGB
    }

    /// Build the message for a request.
    ///
    /// - Parameter images: Decoded image of each path in the request.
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

    /// Validate a message and copy its images to graphics memory.
    ///
    /// One surface is created per unique image, shared by every display that shows it.
    ///
    /// - Parameters:
    ///   - bytes: The message, read in place. Bridging the `CFData` to `Data` copies the whole image, and
    ///     malloc then keeps those pages in the resident.
    ///   - displays: IDs of the connected displays, which the request must match exactly.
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

    /// Copy the pixels of one image to a new surface, row by row, with its color profile.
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
