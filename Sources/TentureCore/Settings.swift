import Foundation

/// Who draws the wallpaper: macOS, or the background process of Tenture.
package enum WallpaperMode: String, SettingsChoice { case native, resident }

/// Look of the picker: a blurred background, or Liquid Glass, which needs macOS 26.
package enum PickerLook: String, SettingsChoice { case standard, glass }

/// Settings of one display. `nil` uses the general ones.
package struct DisplaySettings: Codable, Equatable {
    /// Folder of the wallpapers. `~` is expanded.
    package var directory: String?
    /// Time between two automatic changes.
    package var autoChange: Interval?
    /// Order of `next` and of the automatic changes.
    package var sorting: Sorting?
}

/// User settings, stored as JSON. Comments are allowed: see `config.example.jsonc`.
package struct Settings: Codable {
    /// Saved mode. `nil` uses the resident only while it is running.
    package var mode: WallpaperMode?
    /// Folder of the wallpapers. `~` is expanded.
    package var directory = "~/Pictures/walls"
    /// Top-level folders that random, pick and list ignore.
    package var exclude = [String]()
    /// Transition used when the command gives none.
    package var transition = Transition.random
    /// Length of the transition in seconds, from 0.1 to 5.
    package var duration = 1.1
    /// Direction of `wipe` and `wave` in degrees, clockwise from left to right.
    package var angle = 0.0
    /// Whether the resident also updates the hidden macOS wallpaper. `nil` means yes.
    package var syncNative: Bool?
    /// Whether the resident starts when the user logs in. `nil` means no.
    package var launchAtLogin: Bool?
    /// Time between two automatic changes of the resident. `nil` means never.
    package var autoChange: Interval?
    /// Order of `next` and of the automatic changes. `nil` means random.
    package var sorting: Sorting?
    /// How images are adapted to the screen. `nil` means `fill`.
    package var scaling: Scaling?
    /// Part of the image kept by `fill`. `nil` means `center`.
    package var anchor: Anchor?
    /// Color of the bars around the image with `fit`. `nil` means black.
    package var background: HexColor?
    /// Look of the picker. `nil` means `standard`.
    package var pickerStyle: PickerLook?
    /// Whether Esc first clears the search of the picker, if there is one. `nil` means yes.
    package var escClearsSearch: Bool?
    /// Command to run when a change starts. `nil` or an empty text means none.
    package var onChange: String?
    /// Displays with their own slideshow, by ID, name or part of a name.
    package var displays = [String: DisplaySettings]()

    /// Create the default settings.
    package init() {}

    /// Read settings in which any key can be missing. Swift would otherwise require those that are not optional.
    package init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        directory = try values.decodeIfPresent(String.self, forKey: .directory) ?? directory
        exclude = try values.decodeIfPresent([String].self, forKey: .exclude) ?? exclude
        transition = try values.decodeIfPresent(Transition.self, forKey: .transition) ?? transition
        duration = try values.decodeIfPresent(Double.self, forKey: .duration) ?? duration
        do { _ = try validDuration(duration) } catch {
            throw DecodingError.dataCorruptedError(forKey: .duration, in: values, debugDescription: error.localizedDescription)
        }
        angle = try values.decodeIfPresent(Double.self, forKey: .angle) ?? angle
        do { _ = try validAngle(angle) } catch {
            throw DecodingError.dataCorruptedError(forKey: .angle, in: values, debugDescription: error.localizedDescription)
        }
        mode = try values.decodeIfPresent(WallpaperMode.self, forKey: .mode)
        syncNative = try values.decodeIfPresent(Bool.self, forKey: .syncNative)
        launchAtLogin = try values.decodeIfPresent(Bool.self, forKey: .launchAtLogin)
        autoChange = try values.decodeIfPresent(Interval.self, forKey: .autoChange)
        sorting = try values.decodeIfPresent(Sorting.self, forKey: .sorting)
        scaling = try values.decodeIfPresent(Scaling.self, forKey: .scaling)
        anchor = try values.decodeIfPresent(Anchor.self, forKey: .anchor)
        background = try values.decodeIfPresent(HexColor.self, forKey: .background)
        pickerStyle = try values.decodeIfPresent(PickerLook.self, forKey: .pickerStyle)
        escClearsSearch = try values.decodeIfPresent(Bool.self, forKey: .escClearsSearch)
        onChange = try values.decodeIfPresent(String.self, forKey: .onChange)
        displays = try values.decodeIfPresent([String: DisplaySettings].self, forKey: .displays) ?? displays
    }

    /// Wallpaper folder as a URL.
    package var root: URL { URL(fileURLWithPath: (directory as NSString).expandingTildeInPath) }

    /// Placement of the wallpapers.
    package var layout: Layout {
        var layout = Layout()
        if let scaling { layout.scaling = scaling }
        if let anchor { layout.anchor = anchor }
        if let background { layout.background = background }
        return layout
    }

    /// Split the connected displays into those that change together.
    ///
    /// Each display with its own settings is alone. The others form one group.
    package func groups(of connected: [Display]) -> [DisplayGroup] {
        var shared = [Display](), groups = [DisplayGroup]()
        for display in connected {
            guard let own = own(display) else {
                shared.append(display)
                continue
            }
            var settings = self
            if let directory = own.directory { settings.directory = directory }
            if let interval = own.autoChange { settings.autoChange = interval }
            if let sorting = own.sorting { settings.sorting = sorting }
            groups.append(DisplayGroup(displays: [display], settings: settings,
                                       collection: settings.root == root ? nil : settings.root.path, isShared: false))
        }
        if !shared.isEmpty { groups.append(DisplayGroup(shared: shared, settings: self)) }
        return groups
    }

    /// Return the own settings of a display. When several keys designate it, the most precise one wins.
    private func own(_ display: Display) -> DisplaySettings? {
        displays.compactMap { key, value in display.rank(of: key).map { (rank: $0, key: key, value: value) } }
            .min { ($0.rank, -$0.key.count, $0.key) < ($1.rank, -$1.key.count, $1.key) }?.value
    }

    /// List the images of the library, sorted by path. Subfolders are included, symbolic links are not, except
    /// the library folder itself.
    ///
    /// - Parameter collection: Keep only this top-level folder. `nil` keeps them all.
    package func images(collection: String? = nil) -> [URL] {
        let excluded = Set(exclude)
        // The enumerator lists nothing for a link. Other paths stay as written, since the history compares them.
        let isLink = (try? FileManager.default.destinationOfSymbolicLink(atPath: root.path)) != nil
        let root = isLink ? root.resolvingSymlinksInPath() : root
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
        try edit(file, "mode", to: "\"\(mode.rawValue)\"")
    }

    /// Save whether the resident starts at login, leaving the rest of the file as it is.
    package static func save(launchAtLogin: Bool, to file: URL) throws {
        try edit(file, "launchAtLogin", to: "\(launchAtLogin)")
    }

    /// Save the time between two automatic changes, leaving the rest of the file as it is.
    package static func save(autoChange: Interval, to file: URL) throws {
        try edit(file, "autoChange", to: "\"\(autoChange)\"")
    }

    /// Write the default settings, unless the file exists.
    package static func createIfMissing(_ file: URL) throws {
        let target = file.resolvingSymlinksInPath()
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try defaultText().write(to: target, atomically: true, encoding: .utf8)
    }

    /// Return the content of a new settings file.
    private static func defaultText() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(Settings()), as: UTF8.self) + "\n"
    }

    /// Change one key of a settings file, created with the defaults when missing.
    ///
    /// Only the value is replaced, to keep comments, unknown keys and layout.
    private static func edit(_ file: URL, _ key: String, to literal: String) throws {
        let fm = FileManager.default
        let target = file.resolvingSymlinksInPath()
        var source: JSONText
        if fm.fileExists(atPath: target.path) {
            source = JSONText(text: try String(contentsOf: target, encoding: .utf8))
        } else {
            source = JSONText(text: try defaultText())
        }
        guard source.set(key, to: literal)
        else { throw TentureError.unreadable(path: target.path, reason: "not a JSON object") }
        let data = Data(source.text.utf8)
        // Never replace the file with one that could not be read again.
        do { _ = try Settings(json: data) }
        catch { throw TentureError.unreadable(path: target.path, reason: explanation(of: error)) }
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
    }
}

/// Return a JSON decoder that accepts comments and trailing commas.
func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.allowsJSON5 = true
    return decoder
}

/// Read a JSON file, or return `fallback` when it does not exist.
///
/// A damaged file is an error, so it is never overwritten.
package func load<T: Decodable>(_ file: URL, fallback: T) throws -> T {
    guard FileManager.default.fileExists(atPath: file.path) else { return fallback }
    do { return try decoder().decode(T.self, from: Data(contentsOf: file)) }
    catch { throw TentureError.unreadable(path: file.path, reason: explanation(of: error)) }
}
