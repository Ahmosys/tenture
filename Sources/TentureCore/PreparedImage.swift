import CoreGraphics
import Foundation

/// Identifies the content of a file without reading it, so that caches notice an edited image.
struct FileVersion: Codable, Equatable {
    /// Modification date, in seconds since 1970.
    let modified: Double
    /// Size in bytes.
    let bytes: Int

    /// Read the version of a file, or return `nil` when it cannot be accessed.
    init?(of path: String) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let date = attributes[.modificationDate] as? Date, let size = attributes[.size] as? Int
        else { return nil }
        modified = date.timeIntervalSince1970
        bytes = size
    }
}

/// The next random wallpaper, drawn and decoded in advance.
///
/// Decoding is the slowest part of a change. It runs during the animation of the previous one, and the
/// pixels wait on disk so that they use no memory in between.
package struct PreparedImage {
    /// JSON part of the file. Raw pixels follow it.
    private struct Header: Codable, Equatable {
        let frame: Frame
        let collection: String?
        let size: CGSize
        let version: FileVersion
    }

    /// Decoded image, whose pixels are read from the file when they are used.
    package let image: DecodedImage

    /// Load the prepared image, or return `nil` when it is missing, damaged or outdated.
    ///
    /// - Parameters:
    ///   - file: Where `save` wrote it.
    ///   - collection: Collection of the current request.
    ///   - size: Area to fill: the largest display, so that the image suits a change on any of them.
    package init?(from file: URL, collection: String?, filling size: CGSize) {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe),
              let (header, pixels) = try? data.withUnsafeBytes({ try Packed.split($0, as: Header.self) }),
              header.collection == collection, header.size == size, pixels.count == header.frame.byteCount,
              header.version == FileVersion(of: header.frame.path) else { return nil }
        image = DecodedImage(frame: header.frame, pixels: data[pixels])
    }

    /// Decode an image and save it as the prepared one. The write is atomic.
    package static func save(_ path: String, collection: String?, filling size: CGSize, to file: URL) throws {
        // Read the version first: an edit made while decoding must look outdated.
        guard let version = FileVersion(of: path) else { throw TentureError.cannotDecode(path: path) }
        let image = try DecodedImage(path, filling: size)
        let header = Header(frame: image.frame, collection: collection, size: size, version: version)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Packed.join(header, [image.pixels]).write(to: file, options: .atomic)
    }
}
