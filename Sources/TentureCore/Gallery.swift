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
        self.file = file
        name = file.deletingPathExtension().lastPathComponent
        // The library can be reached through a symbolic link, so compare resolved paths.
        let base = root.resolvingSymlinksInPath().pathComponents
        let parent = file.deletingLastPathComponent().resolvingSymlinksInPath().pathComponents
        folder = parent.starts(with: base) ? parent.dropFirst(base.count).joined(separator: "/") : ""
    }

    /// Whether every word appears in the name or the folder, ignoring case and accents.
    func matches(_ words: [Substring]) -> Bool {
        words.allSatisfy { name.localizedStandardContains($0) || folder.localizedStandardContains($0) }
    }
}

/// State of the picker: a filtered grid with one selected image.
package struct Gallery {
    /// Direction of an arrow key.
    package enum Direction: Sendable { case left, right, up, down }

    /// Number of images per row.
    package let columns: Int
    /// Images that match the search.
    package private(set) var visible: [Wallpaper]
    /// Selected image, always visible. `nil` when nothing matches.
    package private(set) var selection: Wallpaper?
    /// Number of images in the library.
    package var total: Int { all.count }
    /// Search text. Its words can match the name or the folder.
    package var query = "" { didSet { filter() } }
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
        self.columns = columns
        selection = wallpapers.first { $0.id == selected } ?? wallpapers.first
    }

    /// Move the selection. It stays in place at the edges of the grid.
    package mutating func move(_ direction: Direction) {
        guard let index = visible.firstIndex(where: { $0 == selection }) else { return }
        let last = visible.count - 1
        let target = switch direction {
        case .left: max(index - 1, 0)
        case .right: min(index + 1, last)
        case .up: index >= columns ? index - columns : index
        // The last row can be shorter: go to its end rather than ignore the key.
        case .down: index / columns < last / columns ? min(index + columns, last) : index
        }
        selection = visible[target]
    }

    /// Apply the search, keeping the selection while it still matches.
    private mutating func filter() {
        let words = query.split(whereSeparator: \.isWhitespace)
        visible = all.filter { $0.matches(words) }
        if !visible.contains(where: { $0 == selection }) { selection = visible.first }
    }
}
