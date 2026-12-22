import CoreGraphics
import Foundation
import ImageIO

/// Decode an image at the smallest size that still fills `size`.
///
/// - Parameters:
///   - path: Image file.
///   - size: Area to fill, in pixels. Images are never enlarged.
///   - cache: `false` keeps ImageIO from retaining a second decoded copy.
package func decodeImage(_ path: String, filling size: CGSize, cache: Bool = true) throws(TentureError) -> CGImage {
    let url = URL(fileURLWithPath: path)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: cache] as CFDictionary),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
          let width = properties[kCGImagePropertyPixelWidth as String] as? CGFloat,
          let height = properties[kCGImagePropertyPixelHeight as String] as? CGFloat,
          width > 0, height > 0 else { throw .cannotDecode(path: path) }
    // Orientations 5 to 8 turn the image by a quarter, so it is shown with its sides swapped.
    let orientation = properties[kCGImagePropertyOrientation as String] as? Int ?? 1
    let shown = orientation >= 5 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    let scale = min(1, max(size.width / shown.width, size.height / shown.height))
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCache: cache,
        kCGImageSourceShouldCacheImmediately: cache,
        kCGImageSourceThumbnailMaxPixelSize: ceil(max(width, height) * scale),
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { throw .cannotDecode(path: path) }
    return image
}

/// Decode several images in parallel, off the caller's actor. Unreadable files are left out.
///
/// Callers pass at most two paths per display, which bounds the number of tasks.
@concurrent
package func decodeImages(_ paths: Set<String>, filling size: CGSize) async -> [String: CGImage] {
    await withTaskGroup(of: (String, CGImage?).self) { group in
        for path in paths {
            group.addTask { (path, try? decodeImage(path, filling: size)) }
        }
        var images = [String: CGImage]()
        for await (path, image) in group { images[path] = image }
        return images
    }
}
