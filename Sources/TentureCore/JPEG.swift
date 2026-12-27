import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import VideoToolbox

/// Decodes large JPEG files with VideoToolbox, faster than ImageIO.
///
/// It returns `nil` for the others, such as progressive files, and ImageIO then does the work.
enum FastJPEG {
    /// Smallest image worth it. Each command is a new process, in which VideoToolbox takes about 65 ms to start.
    static let minPixels = 12_000_000

    /// Decode a file at the smallest size that still fills `size`.
    static func decode(_ path: String, filling size: CGSize, minPixels: Int = minPixels) -> DecodedImage? {
        guard ["jpg", "jpeg"].contains((path as NSString).pathExtension.lowercased()),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe),
              let source = data.withUnsafeBytes(dimensions), source.width * source.height >= minPixels,
              let space = colorSpace(of: data) else { return nil }
        let scale = min(1, max(size.width / CGFloat(source.width), size.height / CGFloat(source.height)))
        guard scale > 0 else { return nil }
        let width = Int((CGFloat(source.width) * scale).rounded(.up)), height = Int((CGFloat(source.height) * scale).rounded(.up))
        guard let buffer = pixelBuffer(data, from: source, width: width, height: height),
              CVPixelBufferGetWidth(buffer) == width, CVPixelBufferGetHeight(buffer) == height,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }

        let frame = Frame(path: path, width: width, height: height, profile: space.copyICCData() as Data?)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        var pixels = Data(capacity: frame.byteCount)
        for row in 0..<height {
            pixels.append((base + row * rowBytes).assumingMemoryBound(to: UInt8.self), count: frame.rowBytes)
        }
        return DecodedImage(frame: frame, pixels: pixels)
    }

    /// Return the size of a JPEG that VideoToolbox decodes like ImageIO, or `nil` for any other content.
    ///
    /// It must be baseline, with 8 bits for each of its three YCbCr components.
    static func dimensions(_ bytes: UnsafeRawBufferPointer) -> (width: Int, height: Int)? {
        func word(_ offset: Int) -> Int { Int(bytes[offset]) << 8 | Int(bytes[offset + 1]) }
        guard bytes.count > 4, word(0) == 0xffd8 else { return nil }
        var offset = 2
        // The longest header read below, that of the image, takes 19 bytes.
        while offset + 19 <= bytes.count, bytes[offset] == 0xff {
            let marker = bytes[offset + 1]
            // Any number of 0xff can come before a marker.
            if marker == 0xff { offset += 1; continue }
            let length = word(offset + 2)
            guard length >= 2 else { return nil }
            switch marker {
            case 0xee where length >= 14 && bytes[(offset + 4)..<(offset + 9)].elementsEqual("Adobe".utf8):
                // Adobe files say how their colors are stored: 1 is YCbCr.
                guard bytes[offset + 15] == 1 else { return nil }
            case 0xc0:
                let height = word(offset + 5), width = word(offset + 7)
                guard bytes[offset + 4] == 8, bytes[offset + 9] == 3, width > 0, height > 0 else { return nil }
                // Some files without an Adobe segment store RGB, and name their components so.
                let names = [10, 13, 16].map { bytes[offset + $0] }
                return names.elementsEqual("RGB".utf8) ? nil : (width, height)
            case 0xc1...0xc3, 0xc5...0xc7, 0xc9...0xcb, 0xcd...0xcf, 0xd9, 0xda:
                // Another kind of JPEG, or pixels before the size.
                return nil
            default: break
            }
            offset += 2 + length
        }
        return nil
    }

    /// Return the color space of an image that is not turned, without decoding it.
    private static func colorSpace(of data: Data) -> CGColorSpace? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              properties[kCGImagePropertyOrientation as String] as? Int ?? 1 == 1,
              let space = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary)?.colorSpace,
              space.model == .rgb, space.supportsOutput else { return nil }
        return space
    }

    /// Decode to BGRA, scaled to a size. Returns `nil` when VideoToolbox refuses.
    private static func pixelBuffer(_ data: Data, from source: (width: Int, height: Int), width: Int, height: Int) -> CVPixelBuffer? {
        guard let sourceWidth = Int32(exactly: source.width), let sourceHeight = Int32(exactly: source.height) else { return nil }
        var format: CMVideoFormatDescription?, session: VTDecompressionSession?
        CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_JPEG, width: sourceWidth,
                                       height: sourceHeight, extensions: nil, formatDescriptionOut: &format)
        let attributes: [CFString: Any] = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
                                           kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height]
        guard let format, VTDecompressionSessionCreate(
            allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: attributes as CFDictionary,
            outputCallback: nil, decompressionSessionOut: &session) == noErr, let session else { return nil }
        defer { VTDecompressionSessionInvalidate(session) }

        var block: CMBlockBuffer?, sample: CMSampleBuffer?, size = data.count
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
            dataLength: size, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr, let block,
              data.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block,
                                                                   offsetIntoDestination: 0, dataLength: size) }) == noErr,
              CMSampleBufferCreateReady(
                allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 0,
                sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample) == noErr,
              let sample else { return nil }
        // Without the asynchronous flag, the handler runs before the call returns.
        nonisolated(unsafe) var result: CVPixelBuffer?
        let status = VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { status, _, image, _, _ in
            if status == noErr { result = image }
        }
        return status == noErr ? result : nil
    }
}
