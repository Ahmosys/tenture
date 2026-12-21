import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Small versions of the wallpapers, kept on disk because decoding large images is slow.
package struct Thumbnails: Sendable {
    /// Cache folder. Deleting it is always safe.
    let directory: URL
    /// Area each thumbnail fills, in pixels.
    let size: CGSize

    /// Use a cache folder, created at the first thumbnail.
    package init(directory: URL, size: CGSize) {
        self.directory = directory
        self.size = size
    }

    /// Return the thumbnail of an image, or `nil` when it cannot be read.
    ///
    /// Runs off the caller's actor. A cache that cannot be written only makes the next call slower.
    @concurrent
    package func image(for file: URL) async -> CGImage? {
        guard !Task.isCancelled, let cached = cacheFile(for: file) else { return nil }
        if let image = try? decodeImage(cached.path, filling: size) { return image }
        guard let image = try? decodeImage(file.path, filling: size) else { return nil }
        try? write(image, to: cached)
        return image
    }

    /// Cache location of an image. It changes with the file, so an edited image gets a new thumbnail.
    func cacheFile(for file: URL) -> URL? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              let modified = attributes[.modificationDate] as? Date, let bytes = attributes[.size] as? Int
        else { return nil }
        let key = "\(file.path)|\(modified.timeIntervalSince1970)|\(bytes)|\(size.width)x\(size.height)"
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name + ".jpg")
    }

    /// Save a thumbnail as JPEG. The write is atomic: another picker never reads half a file.
    private func write(_ image: CGImage, to file: URL) throws {
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(output) else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try (data as Data).write(to: file, options: .atomic)
    }
}
