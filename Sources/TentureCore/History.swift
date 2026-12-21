import Foundation

// Wallpaper path per display ID.
package typealias Snapshot = [String: String]

package struct History: Codable {
    package private(set) var previous = [Snapshot]()
    private var used = [String: [String]]()

    package init() {}

    package mutating func draw(_ files: [URL], collection: String?, current: Snapshot) -> URL? {
        let key = collection.map { "folder/" + $0 } ?? "all"
        let displayed = Set(current.values)
        let available = files.filter { !displayed.contains($0.path) }
        let seen = Set(used[key] ?? [])
        let remaining = available.filter { !seen.contains($0.path) }
        if remaining.isEmpty { used[key] = [] }
        guard let next = (remaining.isEmpty ? available : remaining).randomElement() else { return nil }
        used[key, default: []].append(next.path)
        return next
    }

    package mutating func remember(_ snapshot: Snapshot) {
        guard !snapshot.isEmpty, previous.last != snapshot else { return }
        previous.append(snapshot)
        if previous.count > 100 { previous.removeFirst(previous.count - 100) }
    }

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
}
