import AppKit
import TentureCore

/// Locations of the settings and of the saved history.
nonisolated enum Files {
    private static let home = FileManager.default.homeDirectoryForCurrentUser
    /// User settings, editable by hand.
    static let config = home.appendingPathComponent(".config/tenture/config.json")
    /// Folder holding the histories and the change lock.
    static let storage = home.appendingPathComponent("Library/Application Support/Tenture")
    /// History of the changes made in native mode.
    static let nativeHistory = storage.appendingPathComponent("history.json")
    /// History of the resident, kept across restarts. See `History.replacing(_:ifOlderThan:)`.
    static let residentHistory = storage.appendingPathComponent("resident-history.json")
    /// Agent that starts the resident at login.
    static let loginItem = LoginItem(directory: home.appendingPathComponent("Library/LaunchAgents"))
    /// Thumbnails of the picker. macOS or the user can delete them.
    static let thumbnails = home.appendingPathComponent("Library/Caches/Tenture/thumbnails")
    /// Next random wallpaper, already decoded. macOS or the user can delete it.
    static let prepared = home.appendingPathComponent("Library/Caches/Tenture/next-wallpaper")
}

/// Write a history to disk atomically, creating its folder when needed.
func save(_ history: History, to file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(history).write(to: file, options: .atomic)
}

/// Print an error to stderr and exit with status 1.
func fail(_ error: any Error) -> Never {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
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
func pickFile(_ settings: Settings, for display: inout DisplayChoice?) throws -> URL? {
    let wallpapers = settings.images().map { Wallpaper($0, in: settings.root) }
    guard !wallpapers.isEmpty else { throw TentureError.noImages(directory: settings.root.path) }
    let desktop = try desktopState(ResidentClient())
    let target = try display?.display(in: desktop.displays, cursor: desktop.cursor).id
    display = target.map(DisplayChoice.named)
    return try ChangeQueue.withPickerLock(in: Files.storage) {
        try pickWallpaper(wallpapers, current: desktop.paths, target: target)
    } ?? nil
}

/// Choose the next wallpaper and show it with the active mode.
///
/// In resident mode this returns once the animation is over. In native mode it exits the process.
///
/// - Parameters:
///   - selection: What to show. `.pick` must already be resolved to a file.
///   - options: Command-line values, which win over the settings.
///   - settings: Settings loaded from `Files.config`.
func change(_ selection: Selection, _ options: ChangeOptions, settings: Settings) throws {
    let seconds = try validDuration(options.duration ?? settings.duration)
    let effect = (options.transition ?? settings.transition).resolved()

    if !options.dryRun {
        if settings.mode == .resident { try ResidentClient.start(with: usableLoginItem(settings)) }
        if settings.mode == .native { try ResidentClient.stop() }
    }
    let resident = ResidentClient()
    let historyFile = resident == nil ? Files.nativeHistory : Files.residentHistory
    let desktop = try desktopState(resident)
    let target = try options.display?.display(in: desktop.displays, cursor: desktop.cursor)
    let targets = target.map { [$0] } ?? desktop.displays
    let current = desktop.paths, shown = targets.compactMap { current[$0.id] }
    // A prepared image suits any display. The others are decoded for those that show them.
    let preparedSize = pixelSize(desktop.displays), size = pixelSize(targets)
    var history = try load(historyFile, fallback: History())

    /// Show the same file on every display to change.
    func onTargets(_ file: URL) -> Snapshot {
        Dictionary(targets.map { ($0.id, file.path) }) { first, _ in first }
    }
    let destinations: Snapshot
    var prepared: PreparedImage?
    var prepareNext: (@Sendable () -> Void)?
    switch selection {
    case .previous:
        if let target {
            guard let path = history.back(from: current, on: target.id) else { throw TentureError.noEarlierWallpaper }
            destinations = [target.id: path]
        } else {
            guard let last = history.back(from: current, displays: desktop.displays.map(\.id))
            else { throw TentureError.noEarlierWallpaper }
            // Displays that already show their earlier wallpaper have nothing to animate.
            destinations = last.filter { current[$0.key] != $0.value }
        }
    case .next where settings.sorting ?? .random != .random:
        let sorting = settings.sorting!, files = settings.images()
        // No folder has such a name, so a random draw never takes this image for its own.
        let order = "/" + sorting.rawValue
        guard let file = sorting.file(after: targets.first.flatMap { current[$0.id] }, in: files), Set(shown) != [file.path]
        else { throw TentureError.noDifferentWallpaper }
        prepared = PreparedImage(from: Files.prepared, collection: order, filling: preparedSize)
        destinations = onTargets(file)
        if let next = sorting.file(after: file.path, in: files)?.path {
            prepareNext = { try? PreparedImage.save(next, collection: order, filling: preparedSize, to: Files.prepared) }
        }
    case .random, .next:
        let collection: String? = if case .random(let name) = selection { name } else { nil }
        let files = settings.images(collection: collection)
        prepared = PreparedImage(from: Files.prepared, collection: collection, filling: preparedSize)
        guard let file = history.draw(files, collection: collection, current: current, preferring: prepared?.image.path)
        else { throw TentureError.noDifferentWallpaper }
        destinations = onTargets(file)
        // Drawn on a copy: the real draw happens at the next change, which can still refuse this image.
        var upcoming = history
        let after = current.merging(destinations) { $1 }
        if let next = upcoming.draw(files, collection: collection, current: after)?.path {
            prepareNext = { try? PreparedImage.save(next, collection: collection, filling: preparedSize, to: Files.prepared) }
        }
    case .set(let file):
        destinations = onTargets(file)
    case .pick:
        preconditionFailure("pick is resolved to a file before the change")
    }
    if selection != .previous && current.merging(destinations, uniquingKeysWith: { $1 }) != current { history.remember(current) }

    let isChosen = if case .set = selection { true } else { false }
    let request = RenderRequest(paths: destinations, effect: effect, seconds: seconds,
                                layout: options.layout(over: settings.layout), isChosen: isChosen)
    if options.dryRun {
        for path in Set(destinations.values) {
            _ = try decodeImage(path, filling: size)
            print("\(effect.rawValue) · \(seconds)s · \(path)")
        }
        return
    }
    if let resident {
        let images = try Set(destinations.values).map { path in
            if let image = prepared?.image, image.path == path { return image }
            return try DecodedImage(path, filling: size)
        }
        // The animation leaves this process idle for long enough to decode the next image.
        let preparation = DispatchGroup()
        if let prepareNext { DispatchQueue.global(qos: .userInitiated).async(group: preparation, execute: prepareNext) }
        try resident.render(request, images: images)
        try save(history, to: historyFile)
        print("Completed \(effect.rawValue) on \(destinations.count) display(s) in resident mode")
        preparation.wait()
        return
    }
    let screens = try connectedScreens().filter { destinations[$0.displayID] != nil }
    // Exits the process, which also releases the change lock.
    runApp(timeout: .seconds(20)) {
        try await changeNatively(request, from: current, screens: screens) { try save(history, to: historyFile) }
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
    let settings = try load(Files.config, fallback: Settings())
    guard let interval = settings.autoChange, interval != .off else { return print("Automatic changes: off") }
    print("Automatic changes: every \(interval), \((settings.sorting ?? .random).rawValue)")
    switch state?.pause {
    case _ where state == nil: print("Waiting for the resident: run `tenture start`")
    case .requested: print("Paused")
    case .chosen: print("Paused on the wallpaper you chose, until the next change")
    case nil: break
    }
}

/// Execute a parsed command.
func run(_ command: Command) throws {
    switch command {
    case .help:
        print(Command.usage)
    case .showMode:
        print(ResidentClient.isRunning ? "Resident active" : "Native")
    case .setMode(let mode):
        try Settings.save(mode: mode, to: Files.config)
        switch mode {
        case .resident: try ResidentClient.start(with: usableLoginItem(load(Files.config, fallback: Settings())))
        case .native: try ResidentClient.stop()
        }
        try run(.showMode)
    case .showLogin:
        let settings = try load(Files.config, fallback: Settings())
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
    case .slideshow(let action):
        guard let resident = ResidentClient() else { throw TentureError.residentNeeded }
        try showAutoChange(resident.slideshow(action))
    case .autostart:
        let settings = try load(Files.config, fallback: Settings())
        guard settings.launchAtLogin == true, settings.mode != .native, !ResidentClient.isRunning else { return }
        try run(.serve)
    case .list(let collection):
        try load(Files.config, fallback: Settings()).images(collection: collection).forEach { print($0.path) }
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
        let settings = try load(Files.config, fallback: Settings())
        let seconds = try validDuration(settings.duration)
        let screens = try connectedScreens()
        runApp(timeout: .seconds(20 + 4 * seconds)) { try await demo(settings, screens: screens, seconds: seconds) }
    case .preview:
        connectApp(.regular)
        let settings = try load(Files.config, fallback: Settings())
        let seconds = try validDuration(settings.duration)
        runApp { try await preview(settings, seconds: seconds) }
    case .change(var selection, var options):
        let settings = try load(Files.config, fallback: Settings())
        if selection == .pick {
            connectApp()
            guard let file = try pickFile(settings, for: &options.display) else { return }
            selection = .set(file)
        }
        if options.dryRun {
            try change(selection, options, settings: settings)
        } else {
            // A newer request replacing this one is a normal outcome.
            _ = try ChangeQueue.withLatestRequest(in: Files.storage) {
                try Files.loginItem.update(enabled: settings.launchAtLogin == true, executable: executablePath())
                try change(selection, options, settings: settings)
            }
        }
    }
}

do { try run(Command(arguments: Array(CommandLine.arguments.dropFirst()))) } catch { fail(error) }
