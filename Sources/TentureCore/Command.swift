import Foundation

/// Animations that reveal a new wallpaper.
package enum Effect: String, CaseIterable, Codable, Sendable { case grow, outer, wipe, wave, slide, fade }

/// An effect, or a random one chosen at each change.
package enum Transition: String, SettingsChoice {
    case random, grow, outer, wipe, wave, slide, fade

    /// Return the effect to play.
    ///
    /// Every case except `random` shares its name with an effect.
    package func resolved() -> Effect { Effect(rawValue: rawValue) ?? Effect.allCases.randomElement()! }
}

/// Which wallpaper a change should show.
package enum Selection: Equatable {
    /// A random image, optionally from one top-level folder.
    case random(collection: String?)
    /// The image that follows, in the order of the settings.
    case next
    /// The wallpapers shown before the current ones.
    case previous
    /// An image chosen in the picker.
    case pick
    /// A given file.
    case set(URL)
}

/// Command-line options of a change. `nil` means: use the settings.
package struct ChangeOptions: Equatable {
    /// Transition to play.
    package var transition: Transition?
    /// Length of the transition in seconds.
    package var duration: Double?
    /// Direction of `wipe` and `wave` in degrees.
    package var angle: Double?
    /// How the image is adapted to the screen.
    package var scaling: Scaling?
    /// Part of the image to keep visible.
    package var anchor: Anchor?
    /// Display to change. `nil` changes them all.
    package var display: DisplayChoice?
    /// Choose and decode the image without showing it.
    package var dryRun = false

    /// Return the layout of the settings, changed by these options.
    package func layout(over settings: Layout) -> Layout {
        var layout = settings
        if let scaling { layout.scaling = scaling }
        if let anchor { layout.anchor = anchor }
        return layout
    }
}

extension ChangeOptions {
    /// Use the settings for everything.
    package static var defaults: Self { Self() }
}

/// A command line, parsed and validated.
package enum Command: Equatable {
    case change(Selection, ChangeOptions)
    case list(collection: String?)
    case current, history, demo, preview, serve, help, version
    /// Look for mistakes in the settings.
    case check
    case showMode
    case setMode(WallpaperMode)
    case showLogin
    case setLogin(Bool)
    case showAutoChange
    case setAutoChange(Interval)
    /// Pause or resume the automatic changes, on one display or on all of them.
    case slideshow(SlideshowAction, DisplayChoice?)
    /// Started by the resident when automatic changes are due, with the IDs of the displays.
    case advance(Set<String>)
    /// Started by launchd at login. Becomes the resident when the settings allow it.
    case autostart

    /// Version of Tenture, for `--version`.
    package static let versionNumber = "0.11.1" // x-release-please-version

    /// Help text.
    package static let usage = """
    tenture random [--collection NAME] | next | previous | pick | set PATH
            [--transition grow|outer|wipe|wave|slide|fade|random] [--angle 0...360]
            [--duration 0.1...5] [--dry-run]
            [--scaling fill|fit|stretch] [--anchor center|top|top-left|left|...]
            [--display cursor|NAME|ID]
    tenture list [--collection NAME] | current | history | check | demo | preview
    tenture mode [resident|native] | start | status | stop
    tenture login [on|off] | auto [30s|10m|1h30m|off]
    tenture auto pause|resume|toggle [--display cursor|NAME|ID]
    tenture help | version
    Settings: ~/.config/tenture/config.json
    """

    /// Parse the arguments that follow the executable name. No argument means `preview`.
    ///
    /// - Throws: `TentureError.usage` for an unknown command or option, `.invalidDuration`, `.invalidAngle` or
    ///   `.invalidInterval` for a value out of range.
    package init(arguments: [String]) throws(TentureError) {
        var rest = arguments[...]
        let name = rest.popFirst() ?? "preview"
        switch name {
        case "help", "-h", "--help":
            self = .help
            return
        case "version", "--version": self = .version
        case "random":
            let (options, collection) = try Self.options(&rest, collection: true)
            self = .change(.random(collection: collection), options)
        case "next":
            self = .change(.next, try Self.options(&rest).0)
        case "previous":
            self = .change(.previous, try Self.options(&rest).0)
        case "pick":
            self = .change(.pick, try Self.options(&rest).0)
        case "set":
            guard let path = rest.popFirst() else { throw .usage }
            // Older syntax: set PATH [TRANSITION [DURATION]]
            var defaults = ChangeOptions()
            if let value = rest.first, !value.hasPrefix("--") {
                defaults.transition = try Self.transition(rest.removeFirst())
                if let value = rest.first, !value.hasPrefix("--") {
                    defaults.duration = try Self.duration(rest.removeFirst())
                }
            }
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            self = .change(.set(url), try Self.options(&rest, defaults: defaults).0)
        case "list":
            var collection: String?
            while let flag = rest.popFirst() {
                guard flag == "--collection", let value = rest.popFirst() else { throw .usage }
                collection = value
            }
            self = .list(collection: collection)
        case "mode":
            if let value = rest.popFirst() {
                guard let mode = WallpaperMode(rawValue: value) else { throw .usage }
                self = .setMode(mode)
            } else { self = .showMode }
        case "login":
            switch rest.popFirst() {
            case nil: self = .showLogin
            case "on": self = .setLogin(true)
            case "off": self = .setLogin(false)
            default: throw .usage
            }
        case "auto":
            switch rest.popFirst() {
            case nil: self = .showAutoChange
            case let value?:
                if value != "refresh", let action = SlideshowAction(rawValue: value) {
                    var display: DisplayChoice?
                    if let flag = rest.popFirst() {
                        guard flag == "--display", let name = rest.popFirst() else { throw .usage }
                        display = DisplayChoice(name)
                    }
                    self = .slideshow(action, display)
                } else { self = .setAutoChange(try Interval(value)) }
            }
        case "advance":
            guard !rest.isEmpty else { throw .usage }
            self = .advance(Set(rest))
            return
        case "autostart": self = .autostart
        case "status": self = .showMode
        case "start": self = .setMode(.resident)
        case "stop": self = .setMode(.native)
        case "current": self = .current
        case "check": self = .check
        case "history": self = .history
        case "demo": self = .demo
        case "preview": self = .preview
        case "serve": self = .serve
        default: throw .usage
        }
        guard rest.isEmpty else { throw .usage }
    }

    /// Parse the options shared by all changes.
    ///
    /// - Parameters:
    ///   - rest: Remaining arguments, consumed entirely.
    ///   - allowed: Whether `--collection` is accepted.
    ///   - defaults: Values already read from the older positional syntax.
    /// - Returns: The options, and the collection when given.
    private static func options(_ rest: inout ArraySlice<String>, collection allowed: Bool = false,
                                defaults: ChangeOptions = ChangeOptions()) throws(TentureError) -> (ChangeOptions, String?) {
        var options = defaults
        var collection: String?
        while let flag = rest.popFirst() {
            if flag == "--dry-run" {
                options.dryRun = true
                continue
            }
            guard let value = rest.popFirst() else { throw .usage }
            switch flag {
            case "--collection" where allowed: collection = value
            case "--transition": options.transition = try transition(value)
            case "--duration": options.duration = try duration(value)
            case "--angle":
                guard let angle = Double(value) else { throw .usage }
                options.angle = try validAngle(angle)
            case "--scaling":
                guard let scaling = Scaling(rawValue: value) else { throw .usage }
                options.scaling = scaling
            case "--anchor":
                guard let anchor = Anchor(rawValue: value) else { throw .usage }
                options.anchor = anchor
            case "--display": options.display = DisplayChoice(value)
            default: throw .usage
            }
        }
        return (options, collection)
    }

    /// Parse the name of a transition.
    private static func transition(_ value: String) throws(TentureError) -> Transition {
        guard let transition = Transition(rawValue: value) else { throw .usage }
        return transition
    }

    /// Parse a duration in seconds.
    private static func duration(_ value: String) throws(TentureError) -> Double {
        guard let seconds = Double(value) else { throw .usage }
        return try validDuration(seconds)
    }
}

/// Return the duration, or throw when it is outside 0.1 to 5 seconds.
package func validDuration(_ seconds: Double) throws(TentureError) -> Double {
    guard (0.1...5).contains(seconds) else { throw .invalidDuration(seconds) }
    return seconds
}

/// Return the angle, or throw when it is outside 0 to 360 degrees.
package func validAngle(_ degrees: Double) throws(TentureError) -> Double {
    guard (0...360).contains(degrees) else { throw .invalidAngle(degrees) }
    return degrees
}
