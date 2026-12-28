import CoreGraphics
import CoreVideo
import Foundation
import IOSurface

/// A wallpaper change, ready to be drawn.
package struct RenderRequest: Codable, Equatable, Sendable {
    /// Image to show on each display to change. The others keep theirs.
    package let paths: Snapshot
    /// Animation to play.
    package let effect: Effect
    /// Length of the animation.
    package let seconds: Double
    /// Direction of `wipe` and `wave` in degrees.
    package let angle: Double
    /// Placement of the images on the screens.
    package let layout: Layout
    /// Whether the user chose this very image, which then pauses the automatic changes.
    package let isChosen: Bool

    /// Create a request.
    package init(paths: Snapshot, effect: Effect, seconds: Double, angle: Double = 0,
                 layout: Layout = Layout(), isChosen: Bool = false) {
        self.paths = paths
        self.effect = effect
        self.seconds = seconds
        self.angle = angle
        self.layout = layout
        self.isChosen = isChosen
    }
}

/// Description of a decoded image, without its pixels.
struct Frame: Codable, Equatable {
    let path: String
    let width: Int
    let height: Int
    /// ICC profile of the pixels, or `nil` for sRGB.
    let profile: Data?

    /// Bytes per row, without padding.
    var rowBytes: Int { width * 4 }
    /// Bytes of the whole image.
    var byteCount: Int { rowBytes * height }

    /// Color space of the pixels. sRGB replaces a missing or unusable profile.
    var colorSpace: CGColorSpace {
        profile.flatMap { CGColorSpace(iccData: $0 as CFData) } ?? CGColorSpace(name: CGColorSpace.sRGB)!
    }
}

/// Place of decoded pixels in a file of the cache. They go up to its end.
struct PixelFile: Codable, Equatable {
    let path: String
    /// Position of the first pixel.
    let offset: Int
}

/// An image decoded to packed BGRA rows.
package struct DecodedImage: Sendable {
    let frame: Frame
    let pixels: Data
    /// File that holds the same pixels, for the resident to read them itself. It must stay until the change.
    let file: PixelFile?

    /// Image file.
    package var path: String { frame.path }

    /// Whether the file of the pixels was deleted, as anyone can do with a cache.
    package var hasLostFile: Bool { file.map { access($0.path, R_OK) != 0 } ?? false }
    /// The same image, sent with its pixels.
    package var withoutFile: DecodedImage { DecodedImage(frame: frame, pixels: pixels) }

    /// Reuse pixels that are already decoded.
    init(frame: Frame, pixels: Data, file: PixelFile? = nil) {
        self.frame = frame
        self.pixels = pixels
        self.file = file
    }

    /// Decode a file at the smallest size that still fills `size`.
    package init(_ path: String, filling size: CGSize) throws(TentureError) {
        if let fast = FastJPEG.decode(path, filling: size) { self = fast; return }
        try self.init(decodeImage(path, filling: size, cache: false), path: path)
    }

    /// Draw an image to premultiplied BGRA, the native format of the surfaces.
    init(_ image: CGImage, path: String) throws(TentureError) {
        // Keep the source profile, so wide-gamut images are not clipped to sRGB.
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
        let frame = Frame(path: path, width: image.width, height: image.height, profile: space?.copyICCData() as Data?)
        let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        var pixels = Data(count: frame.byteCount)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: frame.width, height: frame.height,
                                          bitsPerComponent: 8, bytesPerRow: frame.rowBytes,
                                          space: frame.colorSpace, bitmapInfo: format) else { return false }
            context.setBlendMode(.copy)
            context.draw(image, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
            return true
        }
        guard isDrawn else { throw .cannotDecode(path: path) }
        self.init(frame: frame, pixels: pixels)
    }
}

/// Binary layout shared by the messages and the prepared image: `UInt32` header length (little endian),
/// JSON header, then raw pixels.
enum Packed {
    /// Size of the header length.
    private static let prefix = MemoryLayout<UInt32>.size

    /// Build the bytes of a header followed by pixels.
    static func join(_ header: some Encodable, _ pixels: [Data]) throws -> Data {
        let json = try JSONEncoder().encode(header)
        var data = Data(capacity: pixels.reduce(prefix + json.count) { $0 + $1.count })
        withUnsafeBytes(of: UInt32(json.count).littleEndian) { data.append(contentsOf: $0) }
        data.append(json)
        for part in pixels { data.append(part) }
        return data
    }

    /// Decode the header and locate the pixels.
    static func split<Header: Decodable>(_ bytes: UnsafeRawBufferPointer,
                                         as type: Header.Type) throws -> (header: Header, pixels: Range<Int>) {
        guard bytes.count > prefix else { throw TentureError.invalidFrame("too short") }
        let length = Int(UInt32(littleEndian: bytes.loadUnaligned(as: UInt32.self)))
        guard length <= bytes.count - prefix else { throw TentureError.invalidFrame("truncated header") }
        let header = try JSONDecoder().decode(type, from: Data(bytes[prefix..<prefix + length]))
        return (header, prefix + length..<bytes.count)
    }
}

/// Message carrying decoded images from the CLI to the resident.
///
/// The short-lived CLI decodes the images, so ImageIO caches never stay in the resident. The pixels follow
/// the header, once per unique wallpaper, except those the resident can read from a file.
package enum FramePayload {
    /// JSON part of the message.
    private struct Header: Codable {
        let request: RenderRequest
        let frames: [Frame]
        /// File of the pixels of each frame. `nil` when they are in the message.
        let files: [PixelFile?]
    }

    /// Largest message accepted, 512 MB.
    private static let maxBytes = 512 * 1024 * 1024

    /// Build the message for a request.
    ///
    /// - Parameter images: One decoded image per unique path of the request.
    package static func encode(_ request: RenderRequest, images: [DecodedImage]) throws -> Data {
        guard images.reduce(0, { $0 + $1.pixels.count }) <= maxBytes else { throw TentureError.frameTooLarge }
        return try Packed.join(Header(request: request, frames: images.map(\.frame), files: images.map(\.file)),
                               images.filter { $0.file == nil }.map(\.pixels))
    }

    /// Validate a message and copy its images to graphics memory.
    ///
    /// One surface is created per unique image, shared by every display that shows it.
    ///
    /// - Parameters:
    ///   - bytes: The message, read in place. Bridging the `CFData` to `Data` copies the whole image, and
    ///     malloc then keeps those pages in the resident.
    ///   - displays: IDs of the connected displays, which must include those of the request.
    package static func decode(_ bytes: UnsafeRawBufferPointer,
                               displays: Set<String>) throws -> (RenderRequest, [String: IOSurface]) {
        guard bytes.count <= maxBytes else { throw TentureError.frameTooLarge }
        let (header, pixels) = try Packed.split(bytes, as: Header.self)
        let request = header.request
        _ = try validDuration(request.seconds)
        guard !request.paths.isEmpty, displays.isSuperset(of: request.paths.keys)
        else { throw TentureError.invalidFrame("displays changed") }
        guard header.frames.count <= displays.count, header.files.count == header.frames.count,
              Set(header.frames.map(\.path)) == Set(request.paths.values)
        else { throw TentureError.invalidFrame("images do not match the request") }

        var offset = pixels.lowerBound
        var surfaces = [String: IOSurface]()
        for (frame, file) in zip(header.frames, header.files) {
            guard (1...32768).contains(frame.width), (1...32768).contains(frame.height),
                  frame.byteCount <= maxBytes, surfaces[frame.path] == nil
            else { throw TentureError.invalidFrame("bad image size") }
            if let file {
                surfaces[frame.path] = try surface(frame, file: file)
            } else {
                guard frame.byteCount <= bytes.count - offset else { throw TentureError.invalidFrame("bad image size") }
                let pixels = UnsafeRawBufferPointer(rebasing: bytes[offset..<offset + frame.byteCount])
                surfaces[frame.path] = try surface(frame) { $0.copyMemory(from: UnsafeRawBufferPointer(rebasing: pixels[$1..<$1 + $0.count])) }
                offset += frame.byteCount
            }
        }
        guard offset == bytes.count else { throw TentureError.invalidFrame("trailing data") }
        return (request, surfaces)
    }

    /// Read the pixels of one image from a file straight to a new surface: they never enter the memory of the process.
    private static func surface(_ frame: Frame, file: PixelFile) throws -> IOSurface {
        let failure = TentureError.invalidFrame("unreadable pixels")
        let fd = open(file.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw failure }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, file.offset >= 0,
              file.offset == Int(info.st_size) - frame.byteCount else { throw failure }
        return try surface(frame) { target, start in
            var done = 0
            while done < target.count {
                let count = pread(fd, target.baseAddress! + done, target.count - done, off_t(file.offset + start + done))
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw failure }
                done += count
            }
        }
    }

    /// Create a surface with the color profile of an image, and fill it.
    ///
    /// - Parameter fill: Writes packed pixels to a buffer, from a position in the image. It is called once, or for
    ///   each row when those of the surface have padding.
    private static func surface(_ frame: Frame, fill: (UnsafeMutableRawBufferPointer, Int) throws -> Void) throws -> IOSurface {
        guard let surface = IOSurface(properties: [
            .width: frame.width, .height: frame.height,
            .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA,
        ]), surface.lock(options: [], seed: nil) == 0 else { throw TentureError.invalidFrame("no graphics memory") }
        defer { surface.unlock(options: [], seed: nil) }
        if surface.bytesPerRow == frame.rowBytes {
            try fill(UnsafeMutableRawBufferPointer(start: surface.baseAddress, count: frame.byteCount), 0)
        } else {
            for row in 0..<frame.height {
                let target = surface.baseAddress + row * surface.bytesPerRow
                try fill(UnsafeMutableRawBufferPointer(start: target, count: frame.rowBytes), row * frame.rowBytes)
            }
        }
        if let properties = frame.colorSpace.copyPropertyList() {
            IOSurfaceSetValue(surface, kIOSurfaceColorSpace, properties)
        }
        return surface
    }
}
