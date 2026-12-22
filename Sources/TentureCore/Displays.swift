import CoreGraphics

/// A connected display, described without AppKit.
package struct Display: Codable, Equatable, Sendable {
    /// Core Graphics display ID, used as the key of every `Snapshot`.
    package let id: String
    /// Name shown to the user.
    package let name: String
    /// Size in pixels.
    package let size: CGSize

    /// Describe a display.
    package init(id: String, name: String, size: CGSize) {
        self.id = id
        self.name = name
        self.size = size
    }
}

/// Return the pixel size needed to fill the largest display.
package func pixelSize(_ displays: [Display]) -> CGSize {
    displays.reduce(.zero) { CGSize(width: max($0.width, $1.size.width), height: max($0.height, $1.size.height)) }
}

extension Display {
    /// Return how well a text designates this display, 0 being the best, or `nil` when it does not.
    ///
    /// An ID wins over a full name, which wins over a part of a name. Case is ignored.
    package func rank(of text: String) -> Int? {
        if id == text { return 0 }
        let name = name.lowercased(), text = text.lowercased()
        if name == text { return 1 }
        return name.contains(text) ? 2 : nil
    }
}

/// Displays that `next` and the slideshow change together, to the same image.
package struct DisplayGroup {
    /// Displays of the group.
    package let displays: [Display]
    /// Settings that apply to them.
    package let settings: Settings
    /// Name of their own folder among the random draws and the prepared images. `nil` for the common folder.
    package let collection: String?
    /// Whether they follow the general settings. A display with its own settings is alone in its group.
    package let isShared: Bool

    /// IDs of the displays.
    package var ids: Set<String> { Set(displays.map(\.id)) }
}

extension DisplayGroup {
    /// Gather displays that all follow the general settings.
    package init(shared displays: [Display], settings: Settings) {
        self.init(displays: displays, settings: settings, collection: nil, isShared: true)
    }
}

/// The display a command applies to, as the user wrote it.
package enum DisplayChoice: Equatable, Sendable {
    /// The one under the pointer.
    case cursor
    /// An ID, a name, or a part of a name.
    case named(String)

    /// Read the value of `--display`.
    package init(_ text: String) { self = text == "cursor" ? .cursor : .named(text) }

    /// Find the display.
    ///
    /// - Parameters:
    ///   - displays: Connected displays.
    ///   - cursor: ID of the display under the pointer.
    /// - Throws: `TentureError.unknownDisplay` unless exactly one display matches.
    package func display(in displays: [Display], cursor: String?) throws(TentureError) -> Display {
        let text: String, matches: [Display]
        switch self {
        case .cursor:
            text = "cursor"
            matches = displays.filter { $0.id == cursor }
        case .named(let name):
            text = name
            let best = displays.compactMap { $0.rank(of: name) }.min()
            matches = displays.filter { best != nil && $0.rank(of: name) == best }
        }
        guard let match = matches.first, matches.count == 1
        else { throw .unknownDisplay(text, connected: displays.map { "\($0.name) (\($0.id))" }) }
        return match
    }
}
