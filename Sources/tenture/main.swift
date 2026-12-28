import AppKit
import TentureCore

/// Locations of the settings and of the saved history.
nonisolated enum Files {
    private static let home = FileManager.default.homeDirectoryForCurrentUser
    /// User settings, editable by hand.
    static let config = home.appendingPathComponent(".config/tenture/config.json")
    /// Copy of the last valid settings, made by the resident and used while `config` has a mistake.
    static let validConfig = storage.appendingPathComponent("valid-config.json")
    /// Folder holding the histories and the change lock.
    static let storage = home.appendingPathComponent("Library/Application Support/Tenture")
    /// History of the changes made in native mode.
    static let nativeHistory = storage.appendingPathComponent("history.json")
    /// History of the resident, kept across restarts. See `History.replacing(_:ifOlderThan:)`.
    static let residentHistory = storage.appendingPathComponent("resident-history.json")
    /// What the `onChange` command printed after the last change.
    static let changeLog = storage.appendingPathComponent("on-change.log")
    /// Agent that starts the resident at login.
    static let loginItem = LoginItem(directory: home.appendingPathComponent("Library/LaunchAgents"))
    /// Thumbnails of the picker. macOS or the user can delete them.
    static let thumbnails = home.appendingPathComponent("Library/Caches/Tenture/thumbnails")
    /// Folder of the next wallpapers, already decoded. macOS or the user can delete them.
    static let caches = home.appendingPathComponent("Library/Caches/Tenture")
}

/// Write a history to disk atomically, creating its folder when needed.
func save(_ history: History, to file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(history).write(to: file, options: .atomic)
}

/// Print an error to stderr.
func warn(_ message: String) { FileHandle.standardError.write(Data((message + "\n").utf8)) }

/// Return the settings for a command.
///
/// While the resident runs, a mistake in the file does not stop the changes: the last valid settings apply.
func loadSettings() throws -> Settings {
    do { return try load(Files.config, fallback: Settings()) } catch {
        guard ResidentClient.isRunning, let valid = try? load(Files.validConfig, fallback: Settings()) else { throw error }
        warn("\(error.localizedDescription)\nThe last valid settings apply until you fix it.")
        return valid
    }
}

/// Print an error to stderr and exit with status 1.
func fail(_ error: any Error) -> Never {
    warn(error.localizedDescription)
    exit(1)
}

/// Connect the process to the window server, which AppKit needs to read screens and open windows.
///
/// - Parameter policy: `.accessory` keeps the process out of the Dock.
func connectApp(_ policy: NSApplication.ActivationPolicy = .accessory) {
    NSApplication.shared.setActivationPolicy(policy)
}

/// Run the AppKit event loop until an operation ends, then exit the process.
///
/// - Parameters:
///   - timeout: Exit with an error after this delay. `nil` waits forever.
///   - operation: Work to run on the main actor. A thrown error exits with status 1.
func runApp(timeout: Duration? = nil, _ operation: @escaping () async throws -> Void) -> Never {
    Task {
        do { try await operation() } catch { fail(error) }
        exit(0)
    }
    if let timeout {
        Task {
            try? await Task.sleep(for: timeout)
            fail(TentureError.animationTimedOut)
        }
    }
    NSApplication.shared.run()
    exit(0)
}

/// Return the connected screens, or throw when there is no desktop session.
func connectedScreens() throws -> [NSScreen] {
    let screens = NSScreen.screens
    guard !screens.isEmpty else { throw TentureError.noDisplay }
    return screens
}

/// Return the wallpaper macOS itself shows on a screen.
func nativeWallpaper(of screen: NSScreen) -> String? { NSWorkspace.shared.desktopImageURL(for: screen)?.path }

/// Return the connected displays and their wallpapers.
///
/// The resident already knows them. Asking it avoids connecting this process to the window server, which
/// takes longer than all the rest of a prepared change.
func desktopState(_ resident: ResidentClient?) throws -> DesktopState {
    if let resident {
        let state = try resident.state()
        guard !state.displays.isEmpty else { throw TentureError.noDisplay }
        return state
    }
    connectApp()
    let screens = try connectedScreens()
    var state = DesktopState(displays: screens.map(Display.init), cursor: screenUnderCursor(screens)?.displayID)
    for screen in screens { state.paths[screen.displayID] = nativeWallpaper(of: screen) }
    return state
}

/// Let the user choose an image of the library. Returns `nil` when they cancel, or when a picker is already open.
///
/// - Parameter display: Display to change. It is found before the panel opens, since choosing moves the pointer.
/// - Returns: The image, with what decoded it during the choice.
func pickFile(_ settings: Settings, for display: inout DisplayChoice?) throws -> (file: URL, decoder: EarlyDecoder?)? {
    let wallpapers = Wallpaper.all(settings.images(), in: settings.root)
    guard !wallpapers.isEmpty else { throw TentureError.noImages(directory: settings.root.path) }
    let resident = ResidentClient(), desktop = try desktopState(resident)
    let chosen = try display?.display(in: desktop.displays, cursor: desktop.cursor), target = chosen?.id
    display = target.map(DisplayChoice.named)
    let usesPixels = resident != nil && settings.mode != .native
    let decoder = usesPixels ? EarlyDecoder(filling: pixelSize(chosen.map { [$0] } ?? desktop.displays)) : nil
    let file = try ChangeQueue.withPickerLock(in: Files.storage) {
        try pickWallpaper(wallpapers, current: desktop.paths, target: target,
                          style: settings.pickerStyle ?? .standard,
                          escClearsSearch: settings.escClearsSearch ?? true, decoder: decoder)
    } ?? nil
    return file.map { ($0, decoder) }
}

/// Choose the next wallpaper and show it with the active mode.
///
/// In resident mode this returns once the animation is over. In native mode it exits the process.
///
/// - Parameters:
///   - selection: What to show. `.pick` must already be resolved to a file.
///   - options: Command-line values, which win over the settings.
///   - settings: Settings loaded from `Files.config`.
///   - ids: Displays to change when `options` names none. `nil` changes them all.
///   - decoder: Decoder of the picker, which can have the pixels of the image to set.
func change(_ selection: Selection, _ options: ChangeOptions, settings: Settings, only ids: Set<String>? = nil,
            decoder: EarlyDecoder? = nil) throws {
    let seconds = try validDuration(options.duration ?? settings.duration)
    let effect = (options.transition ?? settings.transition).resolved()

    if !options.dryRun {
        // Without a mode, a running resident is used, and replaced after an update.
        if settings.mode == .resident || (settings.mode == nil && ResidentClient.isRunning) {
            try ResidentClient.start(with: usableLoginItem(settings))
        }
        if settings.mode == .native { try ResidentClient.stop() }
    }
    let resident = ResidentClient()
    let historyFile = resident == nil ? Files.nativeHistory : Files.residentHistory
    let desktop = try desktopState(resident)
    let target = try options.display?.display(in: desktop.displays, cursor: desktop.cursor)
    let targets = target.map { [$0] } ?? desktop.displays.filter { ids?.contains($0.id) ?? true }
    guard !targets.isEmpty else { throw TentureError.noDisplay }
    let current = desktop.paths, groups = settings.groups(of: desktop.displays)
    var history = try load(historyFile, fallback: History())

    var destinations = Snapshot()
    var images = NextImages(for: targets, current: current, caches: Files.caches)

    switch selection {
    case .previous:
        if let target {
            guard let path = history.back(from: current, on: target.id) else { throw TentureError.noEarlierWallpaper }
            images.restore([target.id: path], groups: groups)
        } else {
            guard let last = history.back(from: current, displays: desktop.displays.map(\.id))
            else { throw TentureError.noEarlierWallpaper }
            // Displays that already show their earlier wallpaper have nothing to animate.
            images.restore(last.filter { current[$0.key] != $0.value }, groups: groups)
        }
        destinations = images.destinations
    case .random(let collection?):
        // A folder of the library, for all the displays together.
        let group = DisplayGroup(shared: desktop.displays, settings: settings)
        images.choose(for: group, collection: collection, sorting: .random, history: &history)
        try images.validate()
        destinations = images.destinations
    case .random(nil), .next:
        for group in groups where targets.contains(where: { group.ids.contains($0.id) }) {
            images.choose(for: group, sorting: selection == .next ? group.settings.sorting ?? .random : .random, history: &history)
        }
        try images.validate()
        destinations = images.destinations
    case .set(let file):
        for target in targets { destinations[target.id] = file.path }
    case .pick:
        preconditionFailure("pick is resolved to a file before the change")
    }
    if selection != .previous && current.merging(destinations, uniquingKeysWith: { $1 }) != current { history.remember(current) }

    /// Return the displays that will show an image.
    func displays(showing path: String) -> [Display] { targets.filter { destinations[$0.id] == path } }

    /// Record a change that succeeded.
    func finish() throws {
        history.markChanged(destinations.keys, at: .now)
        try save(history, to: historyFile)
    }

    /// Run the command of the user. It starts with the animation, so that what it changes follows the wallpaper.
    func runCommand() {
        guard let command = settings.onChange, !command.isEmpty else { return }
        // A command that cannot start is not a failure of the change.
        do { try ChangeCommand.run(command, for: ChangeCommand.all(for: destinations, on: targets), log: Files.changeLog) }
        catch { warn("onChange: \(error.localizedDescription)") }
    }

    let isChosen = if case .set = selection { true } else { false }
    let request = RenderRequest(paths: destinations, effect: effect, seconds: seconds,
                                angle: options.angle ?? settings.angle, layout: options.layout(over: settings.layout),
                                isChosen: isChosen)
    if options.dryRun {
        for path in Set(destinations.values) {
            _ = try decodeImage(path, filling: pixelSize(displays(showing: path)))
            print("\(effect.rawValue) · \(seconds)s · \(path)")
        }
        return
    }
    if let resident {
        images.prepareReturn(history, groups: groups)
        let decoded = try Set(destinations.values).map { path in
            let displays = displays(showing: path), size = pixelSize(displays)
            return try images.take(path, for: displays) ?? decoder?.image(path, filling: size) ?? DecodedImage(path, filling: size)
        }
        // The animation leaves this process idle for long enough to decode the images of the later changes.
        let preparation = DispatchGroup()
        for work in images.preparations {
            preparation.enter()
            // Started right away, it would slow down the start of the animation.
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.1) {
                work.run()
                preparation.leave()
            }
        }
        runCommand()
        try resident.render(request, images: decoded)
        try finish()
        print("Completed \(effect.rawValue) on \(destinations.count) display(s) in resident mode")
        preparation.wait()
        PreparedImage.removeUnused(keeping: groups, in: Files.caches)
        return
    }
    let screens = try connectedScreens().filter { destinations[$0.displayID] != nil }
    // Exits the process, which also releases the change lock.
    runApp(timeout: .seconds(20)) {
        try await changeNatively(request, from: current, screens: screens, willAnimate: runCommand, save: finish)
        print("Completed \(effect.rawValue) on \(screens.count) display(s)")
    }
}

/// Return the path of this executable, for the agent started at login.
func executablePath() throws -> String {
    guard let path = Bundle.main.executablePath else { throw TentureError.residentDidNotStart }
    return path
}

/// Return the login agent if it can start the resident now: `autostart` obeys the setting, and the agent must
/// point to this executable.
func usableLoginItem(_ settings: Settings) throws -> LoginItem? {
    let path = try executablePath()
    return settings.launchAtLogin == true && Files.loginItem.executable == path ? Files.loginItem : nil
}

/// Print the interval, the order and the pause of the automatic changes.
///
/// - Parameter state: State of the resident, or `nil` when it is not running.
func showAutoChange(_ state: DesktopState?) throws {
    let settings = try loadSettings()
    let displays = try (state ?? desktopState(nil)).displays, pauses = state?.pauses ?? [:]

    /// Describe the slideshow of a display, or of several that share it.
    func description(_ settings: Settings, _ pause: SlideshowClock.Pause?) -> String {
        guard let interval = settings.autoChange, interval != .off else { return "off" }
        let suffix = switch pause {
        case .requested: ", paused"
        case .chosen: ", paused on the wallpaper you chose, until the next change"
        case nil: ""
        }
        return "every \(interval), \((settings.sorting ?? .random).rawValue)\(suffix)"
    }

    let groups = settings.groups(of: displays)
    if groups.allSatisfy(\.isShared), Set(displays.map { pauses[$0.id] }).count <= 1 {
        print("Automatic changes: \(description(settings, displays.first.flatMap { pauses[$0.id] }))")
    } else {
        print("Automatic changes:")
        for display in displays {
            guard let group = groups.first(where: { $0.ids.contains(display.id) }) else { continue }
            print("  \(display.name): \(description(group.settings, pauses[display.id]))")
        }
    }
    // Also shows a misspelled name.
    for name in settings.displays.keys.sorted() where !displays.contains(where: { $0.rank(of: name) != nil }) {
        print("  \(name): not connected")
    }
    if state == nil, groups.contains(where: { $0.settings.autoChange ?? .off != .off }) {
        print("Waiting for the resident: run `tenture start`")
    }
}

/// Execute a parsed command.
func run(_ command: Command) throws {
    switch command {
    case .help:
        print(Command.usage)
    case .version:
        print("tenture \(Command.versionNumber)")
    case .showMode:
        print(ResidentClient.isRunning ? "Resident active" : "Native")
    case .setMode(let mode):
        switch mode {
        case .resident:
            try Settings.save(mode: mode, to: Files.config)
            try ResidentClient.start(with: usableLoginItem(load(Files.config, fallback: Settings())))
        case .native:
            // Stop first: a mistake in the settings must not prevent it.
            try ResidentClient.stop()
            try? FileManager.default.removeItem(at: Files.validConfig)
            try Settings.save(mode: mode, to: Files.config)
        }
        try run(.showMode)
    case .showLogin:
        let settings = try loadSettings()
        let isOn = settings.launchAtLogin == true
        print(isOn ? "Launch at login: on" : "Launch at login: off")
        if isOn && settings.mode == .native { print("Ignored in native mode") }
    case .setLogin(let isOn):
        // Install first: a failure must not leave the setting on without its agent.
        if isOn { try Files.loginItem.install(executable: executablePath()) } else { try Files.loginItem.remove() }
        try Settings.save(launchAtLogin: isOn, to: Files.config)
        try run(.showLogin)
    case .showAutoChange:
        // Also applies a setting edited by hand.
        try showAutoChange(ResidentClient()?.slideshow(.refresh))
    case .setAutoChange(let interval):
        try Settings.save(autoChange: interval, to: Files.config)
        try run(.showAutoChange)
    case .slideshow(let action, let choice):
        guard let resident = ResidentClient() else { throw TentureError.residentNeeded }
        let display = try choice.map { choice in
            let state = try resident.state()
            return try choice.display(in: state.displays, cursor: state.cursor).id
        }
        try showAutoChange(resident.slideshow(action, on: display))
    case .advance(let ids):
        let settings = try loadSettings()
        // A request of the user that arrives in the meantime replaces this one.
        _ = try ChangeQueue.withLatestRequest(in: Files.storage) {
            try change(.next, .defaults, settings: settings, only: ids)
        }
    case .check:
        let warnings = try Settings.warnings(in: Files.config)
        warnings.forEach { print($0) }
        if warnings.isEmpty { print("The settings are valid") }
    case .autostart:
        // The copy exists unless the user stopped the resident.
        let hasCopy = FileManager.default.fileExists(atPath: Files.validConfig.path)
        let settings = try (try? load(Files.config, fallback: Settings()))
            ?? load(hasCopy ? Files.validConfig : Files.config, fallback: Settings())
        guard settings.launchAtLogin == true, settings.mode != .native, !ResidentClient.isRunning else { return }
        try run(.serve)
    case .list(let collection):
        try loadSettings().images(collection: collection).forEach { print($0.path) }
    case .history:
        let file = ResidentClient.isRunning ? Files.residentHistory : Files.nativeHistory
        for item in try load(file, fallback: History()).previous.reversed() {
            print(Set(item.values).sorted().joined(separator: " | "))
        }
    case .current:
        let desktop = try desktopState(ResidentClient())
        for display in desktop.displays { print("\(display.name): \(desktop.paths[display.id] ?? "unknown")") }
    case .serve:
        connectApp()
        try serve()
    case .demo:
        connectApp()
        let settings = try loadSettings()
        let seconds = try validDuration(settings.duration)
        let screens = try connectedScreens()
        // Each effect is followed by a pause of one second.
        let timeout = Duration.seconds(20 + Double(Effect.allCases.count) * (seconds + 1))
        runApp(timeout: timeout) { try await demo(settings, screens: screens, seconds: seconds) }
    case .preview:
        connectApp(.regular)
        let settings = try loadSettings()
        let seconds = try validDuration(settings.duration)
        runApp { try await preview(settings, seconds: seconds) }
    case .change(var selection, var options):
        let settings = try loadSettings()
        var decoder: EarlyDecoder?
        if selection == .pick {
            connectApp()
            guard let choice = try pickFile(settings, for: &options.display) else { return }
            selection = .set(choice.file)
            decoder = choice.decoder
        }
        if options.dryRun {
            try change(selection, options, settings: settings)
        } else {
            // A newer request replacing this one is a normal outcome.
            _ = try ChangeQueue.withLatestRequest(in: Files.storage) {
                try Files.loginItem.update(enabled: settings.launchAtLogin == true, executable: executablePath())
                try change(selection, options, settings: settings, decoder: decoder)
            }
        }
    }
}

do { try run(Command(arguments: Array(CommandLine.arguments.dropFirst()))) } catch { fail(error) }
