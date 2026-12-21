import Foundation

package enum Effect: String, CaseIterable, Codable, Sendable { case grow, wipe, slide, fade }

package enum Transition: String, Codable, Sendable {
    case random, grow, wipe, slide, fade

    // Every case except random shares its name with an effect.
    package func resolved() -> Effect { Effect(rawValue: rawValue) ?? Effect.allCases.randomElement()! }
}

package enum Selection: Equatable {
    case random(collection: String?)
    case previous
    case pick
    case set(URL)
}

package struct ChangeOptions: Equatable {
    // nil means: use the settings.
    package var transition: Transition?
    package var duration: Double?
    package var dryRun = false
}

package enum Command: Equatable {
    case change(Selection, ChangeOptions)
    case list(collection: String?)
    case current, history, demo, preview, serve, help
    case showMode
    case setMode(WallpaperMode)

    package static let usage = """
    tenture random [--collection NAME] | previous | pick | set PATH
            [--transition grow|wipe|slide|fade|random] [--duration 0.1...5] [--dry-run]
    tenture list [--collection NAME] | current | history | demo | preview
    tenture mode [resident|native] | start | status | stop
    Settings: ~/.config/tenture/config.json
    """

    package init(arguments: [String]) throws(TentureError) {
        var rest = arguments[...]
        let name = rest.popFirst() ?? "preview"
        switch name {
        case "help", "-h", "--help":
            self = .help
            return
        case "random":
            let (options, collection) = try Self.options(&rest, collection: true)
            self = .change(.random(collection: collection), options)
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
        case "status": self = .showMode
        case "start": self = .setMode(.resident)
        case "stop": self = .setMode(.native)
        case "current": self = .current
        case "history": self = .history
        case "demo": self = .demo
        case "preview": self = .preview
        case "serve": self = .serve
        default: throw .usage
        }
        guard rest.isEmpty else { throw .usage }
    }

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
            default: throw .usage
            }
        }
        return (options, collection)
    }

    private static func transition(_ value: String) throws(TentureError) -> Transition {
        guard let transition = Transition(rawValue: value) else { throw .usage }
        return transition
    }

    private static func duration(_ value: String) throws(TentureError) -> Double {
        guard let seconds = Double(value) else { throw .usage }
        return try validDuration(seconds)
    }
}

package func validDuration(_ seconds: Double) throws(TentureError) -> Double {
    guard (0.1...5).contains(seconds) else { throw .invalidDuration(seconds) }
    return seconds
}
