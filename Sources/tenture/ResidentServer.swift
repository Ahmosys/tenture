import AppKit
import IOSurface
import os
import TentureCore

/// Resident log. The process has no terminal, so nothing it prints would be seen.
private nonisolated let log = Logger(subsystem: "local.tenture", category: "resident")
/// Serial queue on which messages are received, one at a time.
private nonisolated let requests = DispatchQueue(label: "tenture.requests")

/// Windows and wallpapers of the resident. Lives on the main actor.
private final class Desktop {
    /// The only instance: a process draws a single desktop.
    static let shared = Desktop()

    /// Wallpaper shown on each display.
    private(set) var paths = Snapshot()
    /// Number of rebuilds, used to notice displays that changed while a request was decoded.
    private(set) var generation = 0
    /// One stage per connected screen.
    private var stages = [Stage]()
    /// Decoded wallpapers by path, kept to redraw them when the displays change.
    private var images = [String: IOSurface]()
    /// Placement of the wallpapers.
    private var layout = Layout()
    /// Placement given to macOS with its last wallpaper, or `nil` before the first update.
    private var nativeLayout: Layout?
    /// Pending update of the macOS wallpaper, replaced by each new change.
    private var nativeSync: Task<Void, Never>?

    /// IDs of the displays a request must cover.
    var displays: Set<String> { Set(stages.map(\.screen.displayID)) }

    /// Displays and wallpapers, as the CLI needs them. macOS answers for a display without a stage image.
    var state: DesktopState {
        var state = DesktopState(displays: stages.map { Display($0.screen) }, paths: paths, pause: AutoChange.shared.pause)
        for stage in stages where paths[stage.screen.displayID] == nil {
            state.paths[stage.screen.displayID] = nativeWallpaper(of: stage.screen)
        }
        return state
    }

    /// Recreate the windows for the connected screens and restore their wallpapers.
    func rebuild() {
        generation += 1
        let old = stages
        let shared = Set(paths.values).count == 1 ? paths.values.first : nil
        var restored = Snapshot()
        stages = NSScreen.screens.map { Stage($0, kind: .desktop) }
        withoutActions {
            for stage in stages {
                let id = stage.screen.displayID
                if let path = paths[id] ?? shared, let image = images[path] {
                    stage.show(image, layout: layout)
                    stage.window.orderFrontRegardless()
                    restored[id] = path
                }
            }
            old.forEach { $0.window.orderOut(nil) }
        }
        paths = restored
        scheduleNativeSync()
        log.info("Rebuilt \(self.stages.count) display(s)")
    }

    /// Start animating to the requested wallpapers.
    ///
    /// The payload was validated against `displays`, so every stage has an image as long as the generation
    /// has not changed since.
    ///
    /// - Parameters:
    ///   - request: Wallpaper of each display, with the effect and its duration.
    ///   - images: Decoded image of each path.
    ///   - generation: Value read before decoding.
    ///   - done: Runs when the animation ends.
    /// - Returns: `false`, without calling `done`, when the displays changed in the meantime.
    func show(_ request: RenderRequest, images: [String: IOSurface], generation: Int,
              done: @escaping () -> Void) -> Bool {
        guard generation == self.generation else { return false }
        nativeSync?.cancel()
        AutoChange.shared.cancel()
        let replaced = Array(self.images.values)
        paths = request.paths
        self.images = images
        layout = request.layout
        Stage.transition(stages, effect: request.effect, seconds: request.seconds, layout: layout,
                         image: { images[request.paths[$0.screen.displayID]!]! }) {
            done()
            self.scheduleNativeSync()
            AutoChange.shared.changed(isChosen: request.isChosen)
            self.discard(replaced)
        }
        for stage in stages where !stage.window.isVisible { stage.window.orderFrontRegardless() }
        return true
    }

    /// Free the memory of wallpapers that are no longer drawn.
    ///
    /// The window server can keep the surface of a removed layer until a later change, and its memory counts
    /// for this process. Emptying the surface frees it anyway.
    private func discard(_ surfaces: [IOSurface]) {
        Task {
            // Let the window server draw a frame without the old layers first.
            try? await Task.sleep(for: .milliseconds(100))
            for surface in surfaces { surface.setPurgeable(.purgeableEmpty, oldState: nil) }
        }
    }

    /// Update the macOS wallpaper once changes have settled.
    ///
    /// macOS keeps its own wallpaper below the stages. The login screen shows it, and so do apps that
    /// hide the desktop icons during a capture. The call blocks the main thread and can make the menu
    /// bar blink, so it waits for a quiet moment instead of running at each change.
    func scheduleNativeSync() {
        nativeSync?.cancel()
        guard !paths.isEmpty else { return }
        nativeSync = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { syncNative() }
        }
    }

    /// Set the macOS wallpaper of the screens where it, or its placement, differs from the one shown.
    private func syncNative() {
        do {
            // Read each time, so that editing the settings needs no restart.
            guard try load(Files.config, fallback: Settings()).syncNative ?? true else { return }
            for stage in stages {
                guard let path = paths[stage.screen.displayID],
                      nativeWallpaper(of: stage.screen) != path || nativeLayout != layout else { continue }
                try NSWorkspace.shared.setWallpaper(path, for: stage.screen, layout: layout)
                log.info("Updated the macOS wallpaper of display \(stage.screen.displayID, privacy: .public)")
            }
            nativeLayout = layout
        } catch {
            log.error("Cannot update the macOS wallpaper: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Run a closure on the main actor and wait for its result. Never call it from the main thread.
private nonisolated func onMain<T: Sendable>(_ body: @MainActor () throws -> T) rethrows -> T {
    try DispatchQueue.main.sync { try MainActor.assumeIsolated(body) }
}

/// Handle a render message.
///
/// `CFMessagePort` wants the reply when its callback returns, so this queue blocks until Core Animation
/// finishes. The main thread never waits, and the CLI holds the change lock for the same time.
private nonisolated func render(_ payload: UnsafeRawBufferPointer) throws {
    let (generation, displays) = onMain { (Desktop.shared.generation, Desktop.shared.displays) }
    let (request, images) = try FramePayload.decode(payload, displays: displays)
    let done = DispatchSemaphore(value: 0)
    guard onMain({ Desktop.shared.show(request, images: images, generation: generation) { done.signal() } })
    else { throw TentureError.invalidFrame("displays changed") }
    guard done.wait(timeout: .now() + request.seconds + 3) == .success else { throw TentureError.animationTimedOut }
}

/// Dispatch a message to its handler and turn any error into a reply.
private nonisolated func reply(to id: Int32, _ payload: UnsafeRawBufferPointer) -> ResidentReply {
    switch ResidentMessage(rawValue: id) {
    case .state:
        return ResidentReply(state: onMain { Desktop.shared.state })
    case .slideshow:
        guard let action = SlideshowAction(rawValue: String(decoding: payload, as: UTF8.self))
        else { return ResidentReply(error: "Unknown action") }
        return ResidentReply(state: onMain {
            AutoChange.shared.perform(action)
            return Desktop.shared.state
        })
    case .stop:
        log.notice("Stopping")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { exit(0) }
        return ResidentReply()
    case .render:
        do {
            try render(payload)
            return ResidentReply()
        }
        catch {
            log.error("Render failed: \(error.localizedDescription, privacy: .public)")
            return ResidentReply(error: error.localizedDescription)
        }
    case nil:
        log.error("Unknown message \(id)")
        return ResidentReply(error: "Unknown message \(id)")
    }
}

/// C entry point of the message port. The payload is only valid during the call.
private nonisolated let receive: CFMessagePortCallBack = { _, id, data, _ in
    autoreleasepool {
        let answer = reply(to: id, UnsafeRawBufferPointer(start: data.flatMap(CFDataGetBytePtr), count: data.map(CFDataGetLength) ?? 0))
        guard let encoded = try? JSONEncoder().encode(answer) else { return nil }
        return Unmanaged.passRetained(encoded as CFData)
    }
}

/// Run the resident: open the windows, listen for messages and never return.
func serve() throws -> Never {
    Desktop.shared.rebuild()
    _ = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { Desktop.shared.rebuild() }
    }
    // Each Space can have its own macOS wallpaper, and only the active one can be updated.
    _ = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { Desktop.shared.scheduleNativeSync() }
    }
    // Automatic changes wait while the displays are asleep.
    _ = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification,
                                                          object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { AutoChange.shared.schedule() }
    }
    guard let port = CFMessagePortCreateLocal(nil, residentPortName as CFString, receive, nil, nil)
    else { throw TentureError.residentDidNotStart }
    if let history = try History.replacing(Files.residentHistory, ifOlderThan: Files.nativeHistory) {
        try save(history, to: Files.residentHistory)
    }
    // The history is written at each change, so its date survives a restart.
    let lastChange = try? FileManager.default.attributesOfItem(atPath: Files.residentHistory.path)[.modificationDate] as? Date
    AutoChange.shared.start(lastChange: lastChange ?? .now)
    CFMessagePortSetDispatchQueue(port, requests)
    log.notice("Started")
    withExtendedLifetime(port) { NSApplication.shared.run() }
    exit(0)
}
