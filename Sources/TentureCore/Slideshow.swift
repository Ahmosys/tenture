import Foundation

/// Order in which `next` and the automatic changes go through the library.
package enum Sorting: String, Codable, Sendable {
    /// Random draws, each image once before any repeats.
    case random
    /// By path, from A to Z.
    case ascending
    /// By path, from Z to A.
    case descending

    /// Return the image that follows the current one, starting over at the end.
    ///
    /// The current image can be missing from the files, when it was deleted or excluded for example.
    ///
    /// - Parameters:
    ///   - current: Path on screen. `nil` starts from the first image.
    ///   - files: Library, sorted by path.
    package func file(after current: String?, in files: [URL]) -> URL? {
        guard let current else { return self == .descending ? files.last : files.first }
        return self == .descending
            ? files.last { $0.path < current } ?? files.last
            : files.first { $0.path > current } ?? files.first
    }
}

/// Time between two automatic changes, written `30s`, `10m` or `1h30m`. A plain number is in minutes.
package struct Interval: Codable, Equatable, Sendable, CustomStringConvertible {
    /// Length in seconds. 0 means that the automatic changes are off.
    package let seconds: Int

    /// No automatic changes.
    package static let off = Interval(seconds: 0)
    /// Accepted lengths, from 10 seconds to 7 days.
    private static let range = 10...604_800
    /// Units, longest first.
    private static let units: [(name: Character, seconds: Int)] = [("d", 86_400), ("h", 3_600), ("m", 60), ("s", 1)]

    private init(seconds: Int) { self.seconds = seconds }

    /// Parse an interval, `0` and `off` included.
    package init(_ text: String) throws(TentureError) {
        guard text != "off" else { self = .off; return }
        var total = 0.0
        if let minutes = Double(text) {
            total = minutes * 60
        } else {
            guard !text.isEmpty else { throw .invalidInterval(text) }
            var digits = ""
            for character in text where character != " " {
                if character.isASCII, character.isNumber { digits.append(character); continue }
                guard let unit = Self.units.first(where: { $0.name == character }), let value = Double(digits)
                else { throw .invalidInterval(text) }
                total += value * Double(unit.seconds)
                digits = ""
            }
            guard digits.isEmpty else { throw .invalidInterval(text) }
        }
        guard total == 0 || (Double(Self.range.lowerBound)...Double(Self.range.upperBound)).contains(total)
        else { throw .invalidInterval(text) }
        seconds = Int(total.rounded())
    }

    package init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = if let number = try? container.decode(Double.self) { "\(number)" } else { try container.decode(String.self) }
        do { self = try Interval(text) } catch {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: error.localizedDescription)
        }
    }

    package func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    /// The interval as it is written in the settings.
    package var description: String {
        guard seconds > 0 else { return "off" }
        var rest = seconds, text = ""
        for unit in Self.units where rest >= unit.seconds {
            text += "\(rest / unit.seconds)\(unit.name)"
            rest %= unit.seconds
        }
        return text
    }
}

/// Clock of the automatic changes: when the next one is due, and whether it is paused.
package struct SlideshowClock {
    /// Why the automatic changes are paused.
    package enum Pause: String, Codable, Sendable {
        /// The user asked for it. Only the user ends it.
        case requested
        /// The user chose the wallpaper. Going to another one ends it.
        case chosen
    }

    /// Current pause, if any.
    package private(set) var pause: Pause?
    /// Date from which the interval is counted.
    private var start: Date
    /// Time already counted when the pause began.
    private var elapsed: TimeInterval = 0

    /// Start counting from the last wallpaper change.
    package init(lastChange: Date) { start = lastChange }

    /// Start counting again after a wallpaper change.
    ///
    /// - Parameter isChosen: Whether the user chose this very image, which must then stay.
    package mutating func changed(at date: Date, isChosen: Bool) {
        start = date
        elapsed = 0
        if isChosen { pause = pause ?? .chosen } else if pause == .chosen { pause = nil }
    }

    /// Stop counting until `resume`.
    package mutating func pause(at date: Date) {
        if pause == nil { elapsed = max(0, date.timeIntervalSince(start)) }
        pause = .requested
    }

    /// Continue with the time that was left.
    package mutating func resume(at date: Date) {
        guard pause != nil else { return }
        start = date.addingTimeInterval(-elapsed)
        pause = nil
    }

    /// Return the seconds left before the next change, or `nil` when there is none to wait for.
    package func delay(_ interval: Interval, at date: Date) -> TimeInterval? {
        guard pause == nil, interval != .off else { return nil }
        // A clock set back must not add to the wait.
        return min(max(0, start.addingTimeInterval(Double(interval.seconds)).timeIntervalSince(date)), Double(interval.seconds))
    }
}

/// What the CLI can ask of the automatic changes.
package enum SlideshowAction: String, Sendable {
    /// Read the settings again.
    case refresh
    case pause, resume, toggle
}
