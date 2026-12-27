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

/// A wallpaper of a group decoded in advance, for the next change or to go back.
///
/// Decoding is the slowest part of a change. It runs during the animation of the previous one, and the
/// pixels wait on disk so that they use no memory in between.
package struct PreparedImage {
    /// Use of a prepared image, and name of its file for the displays that change together.
    package enum Role: String, CaseIterable, Sendable {
        /// Shown by the next change.
        case next = "next-wallpaper"
        /// Shown now. It was `next`, and moved so that the resident can read it while another one is prepared.
        case shown = "shown-wallpaper"
        /// Shown by `previous`.
        case previous = "previous-wallpaper"
    }

    /// JSON part of the file. Raw pixels follow it.
    private struct Header: Codable, Equatable {
        let frame: Frame
        let collection: String?
        let size: CGSize
        let version: FileVersion
    }

    /// Decoded image, whose pixels are read from the file when they are used.
    package let image: DecodedImage
    /// Place of the pixels.
    private let place: PixelFile
    /// File it was loaded from.
    var file: URL { URL(fileURLWithPath: place.path) }

    /// Load the prepared image, or return `nil` when it is missing, damaged or outdated.
    ///
    /// - Parameters:
    ///   - file: Where `save` wrote it.
    ///   - collection: Collection, folder or order of the current request.
    ///   - size: Area to fill: the largest display of the group, so that the image suits any of them.
    package init?(from file: URL, collection: String?, filling size: CGSize) {
        self.init(from: file, filling: size) { $0.collection == collection }
    }

    /// Load the prepared image if it is this one, wherever it was chosen from.
    init?(from file: URL, of path: String, filling size: CGSize) {
        self.init(from: file, filling: size) { $0.frame.path == path }
    }

    private init?(from file: URL, filling size: CGSize, where isExpected: (Header) -> Bool) {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe),
              let (header, pixels) = try? data.withUnsafeBytes({ try Packed.split($0, as: Header.self) }),
              isExpected(header), header.size == size, pixels.count == header.frame.byteCount,
              header.version == FileVersion(of: header.frame.path) else { return nil }
        image = DecodedImage(frame: header.frame, pixels: data[pixels])
        place = PixelFile(path: file.path, offset: pixels.lowerBound)
    }

    /// Move the file, and return the image with its new place, for the resident to read it there.
    ///
    /// The file it was loaded from must not have been replaced since. When it cannot be moved, the image still has
    /// its pixels in memory.
    func moved(to file: URL) -> DecodedImage {
        guard rename(place.path, file.path) == 0 else { return image }
        return DecodedImage(frame: image.frame, pixels: image.pixels, file: PixelFile(path: file.path, offset: place.offset))
    }

    /// Return the file of the prepared image of a group. A display with its own settings has its own file.
    package static func file(_ role: Role = .next, for group: DisplayGroup, in directory: URL) -> URL {
        directory.appendingPathComponent(group.isShared ? role.rawValue : "\(role.rawValue)-\(group.displays[0].id)")
    }

    /// Delete the prepared images of the groups that no longer exist.
    package static func removeUnused(keeping groups: [DisplayGroup], in directory: URL) {
        let used = Set(groups.flatMap { group in Role.allCases.map { file($0, for: group, in: directory).lastPathComponent } })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        where Role.allCases.contains(where: { name == $0.rawValue || name.hasPrefix($0.rawValue + "-") }) && !used.contains(name) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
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
