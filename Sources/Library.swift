import Foundation

enum WallpaperMode: String, Codable { case native, resident }

struct Settings: Codable {
    var mode: WallpaperMode?
    var directory = "~/Pictures/walls"
    var exclude = ["iphone-17", "avatars"]
    var transition = "random"
    var duration = 1.1

    var root: URL { URL(fileURLWithPath: (directory as NSString).expandingTildeInPath) }
    func images(collection: String?) -> [URL] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                        options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var result = [URL]()
        for case let file as URL in walker {
            let category = file.pathComponents.dropFirst(root.pathComponents.count).first
            if let category, exclude.contains(category) || (collection != nil && collection != category) {
                walker.skipDescendants()
                continue
            }
            guard ["jpg","jpeg","png","heic","webp"].contains(file.pathExtension.lowercased()),
                  let values = try? file.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            result.append(file)
        }
        return result.sorted { $0.path < $1.path }
    }
}

typealias Snapshot = [String:String]
struct History: Codable {
    var previous = [Snapshot]()
    var used = [String:[String]]()

    mutating func draw(_ files: [URL], collection: String?, current: Snapshot) -> URL? {
        let key = collection.map { "folder/" + $0 } ?? "all"
        let available = files.filter { !current.values.contains($0.path) }
        let seen = Set(used[key] ?? [])
        let remaining = available.filter { !seen.contains($0.path) }
        if remaining.isEmpty { used[key] = [] }
        guard let next = (remaining.isEmpty ? available : remaining).randomElement() else { return nil }
        used[key, default: []].append(next.path)
        return next
    }

    mutating func remember(_ snapshot: Snapshot) {
        guard !snapshot.isEmpty, previous.last != snapshot else { return }
        previous = Array((previous + [snapshot]).suffix(100))
    }

    mutating func back(from current: Snapshot, displays: [String]) -> Snapshot? {
        while let entry = previous.popLast() {
            var result = Snapshot()
            for id in displays {
                let paths = Set(entry.values)
                guard let path = entry[id] ?? (paths.count == 1 ? paths.first : nil),
                      FileManager.default.isReadableFile(atPath: path) else { break }
                result[id] = path
            }
            if result.count == displays.count && result != current { return result }
        }
        return nil
    }
}
