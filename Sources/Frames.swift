import AppKit
import IOSurface

// The short-lived CLI owns ImageIO's decode caches. Send a JSON header
// followed by packed BGRA rows, once per unique wallpaper, over the local port.
private struct Frame: Codable {
    let path: String
    let width: Int
    let height: Int
    let profile: Data?
}

private struct Header: Codable {
    let request: RenderRequest
    let frames: [Frame]
}

private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

// Keep the source profile so wide-gamut images are not clipped to sRGB.
private func outputSpace(_ image: CGImage) -> (CGColorSpace, Data?) {
    guard let space = image.colorSpace, space.model == .rgb, space.supportsOutput,
          let profile = space.copyICCData() as Data? else { return (sRGB, nil) }
    return (space, profile)
}

func renderPayload(_ job: RenderRequest, size: CGSize) -> CFData {
    let images = Set(job.paths.values).map { path -> (Frame, CGImage) in
        guard let bitmap = image(URL(fileURLWithPath: path), size: size, cache: false)
        else { fail("Cannot decode \(path)") }
        return (Frame(path: path, width: bitmap.width, height: bitmap.height,
                      profile: outputSpace(bitmap).1), bitmap)
    }
    let header = try! JSONEncoder().encode(Header(request: job, frames: images.map { $0.0 }))
    let count = images.reduce(header.count + 1) { $0 + $1.0.width * $1.0.height * 4 }
    guard count <= 512 * 1024 * 1024, let data = NSMutableData(length: count)
    else { fail("Resident frame too large") }
    data.mutableBytes.copyMemory(from: (header as NSData).bytes, byteCount: header.count)
    var offset = header.count + 1
    let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    for (frame, image) in images {
        guard let ctx = CGContext(data: data.mutableBytes.advanced(by: offset), width: frame.width,
                                  height: frame.height, bitsPerComponent: 8, bytesPerRow: frame.width * 4,
                                  space: outputSpace(image).0, bitmapInfo: format) else { fail("Cannot draw wallpaper") }
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
        offset += frame.width * frame.height * 4
    }
    return data as CFData
}

func readPayload(_ data: CFData, ids: Set<String>) -> (RenderRequest, [String: IOSurface])? {
    let length = CFDataGetLength(data)
    guard length > 0, length <= 512 * 1024 * 1024, let bytes = CFDataGetBytePtr(data),
          let end = memchr(bytes, 0, min(length, 1024 * 1024)) else { return nil }
    let headerSize = UnsafeRawPointer(bytes).distance(to: UnsafeRawPointer(end))
    guard let header = try? JSONDecoder().decode(Header.self, from: Data(bytes: bytes, count: headerSize)),
          !ids.isEmpty, Set(header.request.paths.keys) == ids,
          Set(header.frames.map(\.path)) == Set(header.request.paths.values),
          header.frames.count <= ids.count else { return nil }
    var offset = headerSize + 1
    var surfaces = [String: IOSurface]()
    for frame in header.frames {
        guard surfaces[frame.path] == nil, (1...32768).contains(frame.width), (1...32768).contains(frame.height),
              frame.width * frame.height * 4 <= length - offset,
              let surface = IOSurface(properties: [.width: frame.width, .height: frame.height,
                  .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]),
              surface.lock(options: [], seed: nil) == 0 else { return nil }
        let stride = surface.bytesPerRow
        for row in 0..<frame.height {
            surface.baseAddress.advanced(by: row * stride).copyMemory(from: bytes + offset, byteCount: frame.width * 4)
            offset += frame.width * 4
        }
        surface.unlock(options: [], seed: nil)
        let colorSpace = frame.profile.flatMap { CGColorSpace(iccData: $0 as CFData) } ?? sRGB
        surface.setAttachment(colorSpace.copyPropertyList()!, forKey: kIOSurfaceColorSpace as String)
        surfaces[frame.path] = surface
    }
    guard offset == length else { return nil }
    return (header.request, surfaces)
}
