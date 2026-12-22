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
    /// An ID wins over a full name, which wins over a part of a name. Case is ignored.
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
            let lowercased = name.lowercased()
            let tests: [(Display) -> Bool] = [
                { $0.id == name }, { $0.name.lowercased() == lowercased }, { $0.name.lowercased().contains(lowercased) },
            ]
            matches = tests.lazy.map { displays.filter($0) }.first { !$0.isEmpty } ?? []
        }
        guard let match = matches.first, matches.count == 1
        else { throw .unknownDisplay(text, connected: displays.map { "\($0.name) (\($0.id))" }) }
        return match
    }
}
