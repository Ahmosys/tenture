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

    /// IDs of the displays a request must cover.
    var displays: Set<String> { Set(stages.map(\.screen.displayID)) }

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
                    stage.show(image)
                    stage.window.orderFrontRegardless()
                    restored[id] = path
                }
            }
            old.forEach { $0.window.orderOut(nil) }
        }
        paths = restored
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
        paths = request.paths
        self.images = images
        Stage.transition(stages, effect: request.effect, seconds: request.seconds,
                         contents: { images[request.paths[$0.screen.displayID]!]! }, done: done)
        for stage in stages where !stage.window.isVisible { stage.window.orderFrontRegardless() }
        return true
    }
}

/// Run a closure on the main actor and wait for its result. Never call it from the main thread.
private nonisolated func onMain<T: Sendable>(_ body: @MainActor () throws -> T) rethrows -> T {
    try DispatchQueue.main.sync { try MainActor.assumeIsolated(body) }
}

/// Handle a render message and return the wallpapers on screen.
///
/// `CFMessagePort` wants the reply when its callback returns, so this queue blocks until Core Animation
/// finishes. The main thread never waits, and the CLI holds the change lock for the same time.
private nonisolated func render(_ payload: UnsafeRawBufferPointer) throws -> Snapshot {
    let (generation, displays) = onMain { (Desktop.shared.generation, Desktop.shared.displays) }
    let (request, images) = try FramePayload.decode(payload, displays: displays)
    let done = DispatchSemaphore(value: 0)
    guard onMain({ Desktop.shared.show(request, images: images, generation: generation) { done.signal() } })
    else { throw TentureError.invalidFrame("displays changed") }
    guard done.wait(timeout: .now() + request.seconds + 3) == .success else { throw TentureError.animationTimedOut }
    return request.paths
}

/// Dispatch a message to its handler and turn any error into a reply.
private nonisolated func reply(to id: Int32, _ payload: UnsafeRawBufferPointer) -> RenderReply {
    switch ResidentMessage(rawValue: id) {
    case .snapshot:
        return RenderReply(paths: onMain { Desktop.shared.paths })
    case .stop:
        log.notice("Stopping")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { exit(0) }
        return RenderReply()
    case .render:
        do { return RenderReply(paths: try render(payload)) }
        catch {
            log.error("Render failed: \(error.localizedDescription, privacy: .public)")
            return RenderReply(error: error.localizedDescription)
        }
    case nil:
        log.error("Unknown message \(id)")
        return RenderReply(error: "Unknown message \(id)")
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
    guard let port = CFMessagePortCreateLocal(nil, residentPortName as CFString, receive, nil, nil)
    else { throw TentureError.residentDidNotStart }
    try save(load(Files.nativeHistory, fallback: History()), to: Files.residentHistory)
    CFMessagePortSetDispatchQueue(port, requests)
    log.notice("Started")
    withExtendedLifetime(port) { NSApplication.shared.run() }
    exit(0)
}
