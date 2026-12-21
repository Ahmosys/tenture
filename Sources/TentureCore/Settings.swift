import Foundation

package enum WallpaperMode: String, Codable, Sendable { case native, resident }

package struct Settings: Codable {
    package var mode: WallpaperMode?
    package var directory = "~/Pictures/walls"
    package var exclude = ["iphone-17", "avatars"]
    package var transition = Transition.random
    package var duration = 1.1

    package init() {}

    package var root: URL { URL(fileURLWithPath: (directory as NSString).expandingTildeInPath) }

    package func images(collection: String? = nil) -> [URL] {
        let excluded = Set(exclude)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return [] }
        var result = [URL]()
        for case let file as URL in walker {
            // Exclusions and collections name top-level folders only.
            if walker.level == 1 {
                let category = file.lastPathComponent
                if excluded.contains(category) || (collection != nil && collection != category) {
                    walker.skipDescendants()
                    continue
                }
            }
            guard ["jpg", "jpeg", "png", "heic", "webp"].contains(file.pathExtension.lowercased()),
                  let values = try? file.resourceValues(forKeys: keys),
                  values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            result.append(file)
        }
        return result.sorted { $0.path < $1.path }
    }

    // Edit the JSON object rather than re-encoding Settings, to keep unknown keys.
    package static func save(mode: WallpaperMode, to file: URL) throws {
        let fm = FileManager.default
        let target = file.resolvingSymlinksInPath()
        let existing = fm.fileExists(atPath: target.path)
            ? try Data(contentsOf: target) : try JSONEncoder().encode(Settings())
        guard var object = try JSONSerialization.jsonObject(with: existing) as? [String: Any]
        else { throw TentureError.unreadable(path: target.path, reason: "not a JSON object") }
        object["mode"] = mode.rawValue
        // Avoid writing 1.1 as 1.1000000000000001.
        if let value = object["duration"] as? Double {
            object["duration"] = NSDecimalNumber(string: String(value))
        }
        let data = try JSONSerialization.data(withJSONObject: object,
                                              options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        _ = try JSONDecoder().decode(Settings.self, from: data)
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (data + Data("\n".utf8)).write(to: target, options: .atomic)
    }
}

// A missing file means defaults. A damaged one is an error, so it is never overwritten.
package func load<T: Decodable>(_ file: URL, fallback: T) throws -> T {
    guard FileManager.default.fileExists(atPath: file.path) else { return fallback }
    do { return try JSONDecoder().decode(T.self, from: Data(contentsOf: file)) }
    catch { throw TentureError.unreadable(path: file.path, reason: "\(error)") }
}
