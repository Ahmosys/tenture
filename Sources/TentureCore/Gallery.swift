import Foundation

/// An image of the library, as listed by the picker.
package struct Wallpaper: Identifiable, Equatable, Sendable {
    /// Image file.
    package let file: URL
    /// File name without its extension.
    package let name: String
    /// Folder relative to the library, empty for an image at its root.
    package let folder: String

    package var id: String { file.path }

    /// Describe an image found in the library folder `root`.
    package init(_ file: URL, in root: URL) {
        self.init(file, in: root, resolved: root.resolvingSymlinksInPath())
    }

    /// Describe the images found in the library folder `root`.
    package static func all(_ files: [URL], in root: URL) -> [Wallpaper] {
        let resolved = root.resolvingSymlinksInPath()
        return files.map { Wallpaper($0, in: root, resolved: resolved) }
    }

    /// - Parameter resolved: `root` without symbolic links.
    private init(_ file: URL, in root: URL, resolved: URL) {
        self.file = file
        name = file.deletingPathExtension().lastPathComponent
        // The library can be reached through a symbolic link. Resolving one for each image is slow, and only
        // needed when the paths are not written the same way.
        let parent = file.deletingLastPathComponent()
        folder = Self.path(of: parent, in: root) ?? Self.path(of: parent, in: resolved)
            ?? Self.path(of: parent.resolvingSymlinksInPath(), in: resolved) ?? ""
    }

    /// Return the path of a folder relative to another one that contains it, as they are written.
    private static func path(of folder: URL, in root: URL) -> String? {
        let path = folder.path, base = root.path
        if path == base { return "" }
        let prefix = base.hasSuffix("/") ? base : base + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : nil
    }

    /// Whether the image is in a folder or one of its subfolders. `nil` stands for the whole library.
    func isInside(_ parent: String?) -> Bool {
        guard let parent else { return true }
        return folder == parent || folder.hasPrefix(parent + "/")
    }

    /// Whether every word appears in the name or the folder, ignoring case and accents.
    ///
    /// The path of `parent`, the folder being shown, does not count: all its images would match.
    func matches(_ words: [Substring], in parent: String?) -> Bool {
        let subfolder = folder.dropFirst(parent?.count ?? 0)
        return words.allSatisfy { name.localizedStandardContains($0) || subfolder.localizedStandardContains($0) }
    }
}

/// State of the picker: a filtered grid with one selected image.
package struct Gallery {
    /// Where a key moves the selection: next to it, or to an end of the grid.
    package enum Direction: Sendable { case left, right, up, down, first, last }

    /// Number of images per row.
    package let columns: Int
    /// Images of the folder that match the search.
    package private(set) var visible: [Wallpaper]
    /// Selected image, always visible. `nil` when nothing matches.
    package private(set) var selection: Wallpaper?
    /// Number of images in the library.
    package var total: Int { all.count }
    /// Search text. Its words can match the name or the folder.
    package var query = "" { didSet { filter() } }
    /// Only show this folder and its subfolders. `nil` shows the whole library.
    package var folder: String? { didSet { filter() } }
    /// Whether the search finds nothing in the folder, but would in the whole library.
    package var isFoundElsewhere: Bool {
        guard visible.isEmpty, folder != nil else { return false }
        let words = query.split(whereSeparator: \.isWhitespace)
        return all.contains { $0.matches(words, in: nil) }
    }
    /// What the folder menu offers.
    package let folders: [FolderChoice]
    /// Whole library.
    private let all: [Wallpaper]

    /// Show a library with one image selected.
    ///
    /// - Parameters:
    ///   - wallpapers: Images in display order.
    ///   - selected: Path of the image to select. The first one is used when it is not in the library.
    ///   - columns: Number of images per row.
    package init(_ wallpapers: [Wallpaper], selected: String?, columns: Int) {
        precondition(columns > 0)
        all = wallpapers
        visible = wallpapers
        folders = FolderChoice.all(for: wallpapers)
        self.columns = columns
        selection = wallpapers.first { $0.id == selected } ?? wallpapers.first
    }

    /// Move the selection. It stays in place at the edges of the grid.
    ///
    /// - Parameters:
    ///   - direction: Where to go.
    ///   - rows: Number of rows to cross with `up` and `down`, or fewer when the grid ends before.
    package mutating func move(_ direction: Direction, rows: Int = 1) {
        guard let index = visible.firstIndex(where: { $0 == selection }) else { return }
        let last = visible.count - 1
        let target = switch direction {
        case .left: max(index - 1, 0)
        case .right: min(index + 1, last)
        case .up: index - min(rows, index / columns) * columns
        // The last row can be shorter: go to its end rather than ignore the key.
        case .down: min(index + min(rows, last / columns - index / columns) * columns, last)
        case .first: 0
        case .last: last
        }
        selection = visible[target]
    }

    /// Select another image at random, among those that are shown.
    package mutating func selectRandom() {
        if let other = visible.filter({ $0 != selection }).randomElement() { selection = other }
    }

    /// Select an image. One that is not shown is ignored.
    package mutating func select(_ wallpaper: Wallpaper) {
        if visible.contains(wallpaper) { selection = wallpaper }
    }

    /// Apply the folder and the search, keeping the selection while it still matches.
    private mutating func filter() {
        let words = query.split(whereSeparator: \.isWhitespace)
        visible = all.filter { $0.isInside(folder) && $0.matches(words, in: folder) }
        if !visible.contains(where: { $0 == selection }) { selection = visible.first }
    }
}
