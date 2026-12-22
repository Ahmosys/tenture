import Foundation

/// Order in which `next` and the automatic changes go through the library.
package enum Sorting: String, CaseIterable, Codable, Sendable {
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
        restart(at: date)
        if isChosen { pause = pause ?? .chosen } else if pause == .chosen { pause = nil }
    }

    /// Start counting again without ending a pause.
    package mutating func restart(at date: Date) {
        start = date
        elapsed = 0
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
package enum SlideshowAction: String, Codable, Sendable {
    /// Read the settings again.
    case refresh
    case pause, resume, toggle
}

/// Clocks of all the displays.
///
/// Each display has its own, so that it can be paused alone. The displays of a shared group still change
/// together: any change among them restarts the count of the whole group.
package struct Slideshow {
    private var clocks: [String: SlideshowClock]
    /// Start of the count for a display that never changed.
    private let origin: Date

    /// Start counting from the last changes.
    ///
    /// - Parameters:
    ///   - lastChanges: Date of the last change of each display.
    ///   - origin: Date used for the other displays.
    package init(lastChanges: [String: Date] = [:], origin: Date) {
        clocks = lastChanges.mapValues(SlideshowClock.init(lastChange:))
        self.origin = origin
    }

    /// Displays that are paused.
    package var pauses: [String: SlideshowClock.Pause] { clocks.compactMapValues(\.pause) }

    /// Clock of a display, created when needed.
    private subscript(id: String) -> SlideshowClock {
        get { clocks[id] ?? SlideshowClock(lastChange: origin) }
        set { clocks[id] = newValue }
    }

    /// Start counting again after a wallpaper change.
    ///
    /// - Parameters:
    ///   - ids: Displays that changed.
    ///   - isChosen: Whether the user chose this very image, which must then stay.
    ///   - groups: Groups of the connected displays.
    package mutating func changed(_ ids: Set<String>, isChosen: Bool, in groups: [DisplayGroup], at date: Date) {
        for group in groups where group.isShared && !group.ids.isDisjoint(with: ids) {
            for id in group.ids { self[id].restart(at: date) }
        }
        for id in ids { self[id].changed(at: date, isChosen: isChosen) }
    }

    /// Pause or resume displays.
    ///
    /// `toggle` pauses them all while one of them is still changing by itself.
    package mutating func perform(_ action: SlideshowAction, on ids: Set<String>, in groups: [DisplayGroup], at date: Date) {
        let pauses: Bool
        switch action {
        case .refresh: return
        case .pause: pauses = true
        case .resume: pauses = false
        case .toggle:
            let active = groups.filter { $0.settings.autoChange ?? .off != .off }.reduce(into: Set()) { $0.formUnion($1.ids) }
            let concerned = active.isDisjoint(with: ids) ? ids : active.intersection(ids)
            pauses = concerned.contains { self[$0].pause == nil }
        }
        for id in ids {
            if pauses { self[id].pause(at: date) } else { self[id].resume(at: date) }
        }
    }

    /// Return the seconds left before a group changes, or `nil` when all its displays are paused or it has no interval.
    ///
    /// A display that joins the group, because it was connected or resumed, waits for the others.
    private func delay(_ group: DisplayGroup, at date: Date) -> TimeInterval? {
        guard let interval = group.settings.autoChange else { return nil }
        return group.ids.compactMap { self[$0].delay(interval, at: date) }.max()
    }

    /// Return the time before the next change and the interval it follows, or `nil` when there is none to wait for.
    package func next(in groups: [DisplayGroup], at date: Date) -> (delay: TimeInterval, interval: Interval)? {
        groups.compactMap { group in
            delay(group, at: date).map { (delay: $0, interval: group.settings.autoChange ?? .off) }
        }.min { $0.delay < $1.delay }
    }

    /// Return the displays to change now. Those due within a second come along, in a single change.
    package func due(in groups: [DisplayGroup], at date: Date) -> Set<String> {
        groups.filter { delay($0, at: date).map { $0 <= 1 } ?? false }
            .reduce(into: Set()) { due, group in due.formUnion(group.ids.filter { self[$0].pause == nil }) }
    }
}
