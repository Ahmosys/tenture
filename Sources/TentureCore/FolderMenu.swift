import Foundation

/// A choice of the folder menu: a folder with its subfolders, or the whole library.
package struct FolderChoice: Identifiable, Equatable, Sendable {
    /// Folder relative to the library. `nil` stands for the whole library.
    package let folder: String?
    /// Number of images, those of the subfolders included.
    package let count: Int

    package var id: String { folder ?? "" }

    /// List the whole library, then its folders. A folder comes before its subfolders.
    package static func all(for wallpapers: [Wallpaper]) -> [FolderChoice] {
        var counts = [[String]: Int]()
        for wallpaper in wallpapers {
            let path = wallpaper.folder.split(separator: "/").map(String.init)
            for depth in path.indices { counts[Array(path[...depth]), default: 0] += 1 }
        }
        let folders = counts.sorted { first, second in
            first.key.lexicographicallyPrecedes(second.key) { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        return [FolderChoice(folder: nil, count: wallpapers.count)]
            + folders.map { FolderChoice(folder: $0.key.joined(separator: "/"), count: $0.value) }
    }
}

/// State of the open folder menu: a searchable list with one selected choice.
package struct FolderMenu {
    /// Choices that match the search.
    package private(set) var visible: [FolderChoice]
    /// Selected choice, always visible. `nil` when nothing matches.
    package private(set) var selection: FolderChoice?
    /// Search text. Its words must all appear in the folder.
    package var query = "" {
        // A text field also writes its text when it takes the keyboard. That must not move the selection.
        didSet { if query != oldValue { filter() } }
    }
    /// Every choice.
    private let all: [FolderChoice]

    /// Open the menu on the folder in use.
    package init(_ choices: [FolderChoice], selected folder: String?) {
        all = choices
        visible = choices
        selection = choices.first { $0.folder == folder } ?? choices.first
    }

    /// Move the selection by a number of rows. It stops at the ends of the list.
    package mutating func move(by rows: Int) {
        guard let index = visible.firstIndex(where: { $0 == selection }) else { return }
        selection = visible[min(max(index + rows, 0), visible.count - 1)]
    }

    /// Select a choice. One that is not shown is ignored.
    package mutating func select(_ choice: FolderChoice) {
        if visible.contains(choice) { selection = choice }
    }

    /// Apply the search and select its first result. The whole library is only listed without a search.
    private mutating func filter() {
        let words = query.split(whereSeparator: \.isWhitespace)
        visible = words.isEmpty ? all : all.filter { choice in
            guard let folder = choice.folder else { return false }
            return words.allSatisfy { folder.localizedStandardContains($0) }
        }
        selection = visible.first
    }
}
