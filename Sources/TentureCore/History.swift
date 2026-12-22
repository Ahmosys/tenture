import Foundation

/// Wallpaper path of each display, by display ID.
package typealias Snapshot = [String: String]

/// Past wallpapers, and progress of the random draws.
package struct History: Codable {
    /// Earlier wallpapers, oldest first. Limited to 100.
    package private(set) var previous = [Snapshot]()
    /// Paths already drawn in the current cycle, by collection.
    private var used = [String: [String]]()
    /// Date of the last change of each display. Missing from the files of older versions.
    private var changes: [String: Date]?

    /// Date of the last change of each display.
    package var lastChanges: [String: Date] { changes ?? [:] }

    /// Create an empty history.
    package init() {}

    /// Return the native history when a starting resident must continue with it.
    ///
    /// Its own history is kept across restarts, unless native mode changed the wallpaper since, or the file
    /// is missing or damaged. Its file is then left alone, and its date stays the one of the last change.
    ///
    /// - Parameters:
    ///   - resident: History left by the last resident.
    ///   - native: History of the native mode.
    /// - Returns: The native history, or `nil` when the resident keeps its own.
    package static func replacing(_ resident: URL, ifOlderThan native: URL) throws -> History? {
        if let saved = FileVersion(of: resident.path),
           saved.modified >= FileVersion(of: native.path)?.modified ?? 0,
           (try? load(resident, fallback: History())) != nil { return nil }
        return try load(native, fallback: History())
    }

    /// Draw a random image, showing each one once before any repeats.
    ///
    /// - Parameters:
    ///   - files: Candidates.
    ///   - collection: Collection or folder they come from. Each one has its own cycle.
    ///   - current: Wallpapers on screen, never drawn again right away.
    ///   - prepared: Path drawn in advance, used when it is still a valid draw.
    /// - Returns: The image, or `nil` when every candidate is already displayed.
    package mutating func draw(_ files: [URL], collection: String?, current: Snapshot,
                               preferring prepared: String? = nil) -> URL? {
        let key = collection.map { "folder/" + $0 } ?? "all"
        let displayed = Set(current.values)
        let available = files.filter { !displayed.contains($0.path) }
        let seen = Set(used[key] ?? [])
        let remaining = available.filter { !seen.contains($0.path) }
        if remaining.isEmpty { used[key] = [] }
        let pool = remaining.isEmpty ? available : remaining
        guard let next = pool.first(where: { $0.path == prepared }) ?? pool.randomElement() else { return nil }
        used[key, default: []].append(next.path)
        return next
    }

    /// Save the date of a change.
    package mutating func markChanged(_ displays: some Sequence<String>, at date: Date) {
        for id in displays { changes = lastChanges.merging([id: date]) { $1 } }
    }

    /// Add wallpapers to the history, unless they are already the latest entry.
    package mutating func remember(_ snapshot: Snapshot) {
        guard !snapshot.isEmpty, previous.last != snapshot else { return }
        previous.append(snapshot)
        if previous.count > 100 { previous.removeFirst(previous.count - 100) }
    }

    /// Remove and return the latest wallpapers that can still be shown.
    ///
    /// Entries with missing files, or identical to `current`, are dropped. A display without its own entry
    /// gets the image the others shared.
    ///
    /// - Returns: One path per display, or `nil` when nothing is left.
    package mutating func back(from current: Snapshot, displays: [String]) -> Snapshot? {
        while let entry = previous.popLast() {
            let paths = Set(entry.values)
            let shared = paths.count == 1 ? paths.first : nil
            var result = Snapshot()
            for id in displays {
                guard let path = entry[id] ?? shared,
                      FileManager.default.isReadableFile(atPath: path) else { break }
                result[id] = path
            }
            if result.count == displays.count && result != current { return result }
        }
        return nil
    }

    /// Return the latest other wallpaper of one display that can still be shown.
    ///
    /// The entries stay, because the other displays still need them. This display gets the returned path in
    /// all those it went past, so that the next call goes further back.
    package mutating func back(from current: Snapshot, on display: String) -> String? {
        for index in previous.indices.reversed() {
            let paths = Set(previous[index].values)
            guard let path = previous[index][display] ?? (paths.count == 1 ? paths.first : nil),
                  path != current[display], FileManager.default.isReadableFile(atPath: path) else { continue }
            for passed in index..<previous.endIndex { previous[passed][display] = path }
            return path
        }
        return nil
    }
}
