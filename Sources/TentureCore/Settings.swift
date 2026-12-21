import Foundation

/// Who draws the wallpaper: macOS, or the background process of Tenture.
package enum WallpaperMode: String, Codable, Sendable { case native, resident }

/// User settings, stored as JSON.
package struct Settings: Codable {
    /// Saved mode. `nil` uses the resident only while it is running.
    package var mode: WallpaperMode?
    /// Folder of the wallpapers. `~` is expanded.
    package var directory = "~/Pictures/walls"
    /// Top-level folders that random, pick and list ignore.
    package var exclude = ["iphone-17", "avatars"]
    /// Transition used when the command gives none.
    package var transition = Transition.random
    /// Length of the transition in seconds, from 0.1 to 5.
    package var duration = 1.1
    /// Whether the resident also updates the hidden macOS wallpaper. `nil` means yes.
    package var syncNative: Bool?
    /// Whether the resident starts when the user logs in. `nil` means no.
    package var launchAtLogin: Bool?

    /// Create the default settings.
    package init() {}

    /// Wallpaper folder as a URL.
    package var root: URL { URL(fileURLWithPath: (directory as NSString).expandingTildeInPath) }

    /// List the images of the library, sorted by path. Subfolders are included, symbolic links are not.
    ///
    /// - Parameter collection: Keep only this top-level folder. `nil` keeps them all.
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

    /// Save the mode, leaving the rest of the file as it is.
    package static func save(mode: WallpaperMode, to file: URL) throws {
        try edit(file) { $0["mode"] = mode.rawValue }
    }

    /// Save whether the resident starts at login, leaving the rest of the file as it is.
    package static func save(launchAtLogin: Bool, to file: URL) throws {
        try edit(file) { $0["launchAtLogin"] = launchAtLogin }
    }

    /// Change some keys of a settings file, created with the defaults when missing.
    ///
    /// This edits the JSON object rather than re-encoding `Settings`, to keep unknown keys.
    private static func edit(_ file: URL, _ change: (inout [String: Any]) -> Void) throws {
        let fm = FileManager.default
        let target = file.resolvingSymlinksInPath()
        let existing = fm.fileExists(atPath: target.path)
            ? try Data(contentsOf: target) : try JSONEncoder().encode(Settings())
        guard var object = try JSONSerialization.jsonObject(with: existing) as? [String: Any]
        else { throw TentureError.unreadable(path: target.path, reason: "not a JSON object") }
        change(&object)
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

/// Read a JSON file, or return `fallback` when it does not exist.
///
/// A damaged file is an error, so it is never overwritten.
package func load<T: Decodable>(_ file: URL, fallback: T) throws -> T {
    guard FileManager.default.fileExists(atPath: file.path) else { return fallback }
    do { return try JSONDecoder().decode(T.self, from: Data(contentsOf: file)) }
    catch { throw TentureError.unreadable(path: file.path, reason: "\(error)") }
}
