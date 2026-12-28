import AppKit
import TentureCore

/// Pick one random image per effect from the library.
private func samples(_ settings: Settings) throws -> [String] {
    let paths = settings.images().shuffled().prefix(Effect.allCases.count).map(\.path)
    guard !paths.isEmpty else { throw TentureError.noImages(directory: settings.root.path) }
    return paths
}

/// Play one effect on the given stages and wait for it to finish.
///
/// - Parameter turn: Number of effects played before this one. It decides the effect and the image.
private func play(_ turn: Int, on stages: [Stage], paths: [String], size: CGSize, seconds: Double,
                  settings: Settings) async throws {
    let path = paths[turn % paths.count]
    guard let image = await decodeImages([path], filling: size)[path] else { throw TentureError.cannotDecode(path: path) }
    let effect = Effect.allCases[turn % Effect.allCases.count]
    await withCheckedContinuation { continuation in
        Stage.transition(stages, effect: effect, seconds: seconds, angle: settings.angle, layout: settings.layout,
                         image: { _ in image }) { continuation.resume() }
    }
    print("Completed \(effect.rawValue) on \(stages.count) display(s)")
}

/// Play every effect once over the desktop, without changing any setting.
func demo(_ settings: Settings, screens: [NSScreen], seconds: Double) async throws {
    let paths = try samples(settings)
    let stages = screens.map { Stage($0, kind: .desktop) }
    stages.forEach { $0.window.orderFrontRegardless() }
    try await Task.sleep(for: .milliseconds(150))
    for index in Effect.allCases.indices {
        try await play(index, on: stages, paths: paths, size: pixelSize(screens), seconds: seconds, settings: settings)
        try await Task.sleep(for: .seconds(1))
    }
    await Stage.fadeOut(stages, seconds: 0.45)
}

/// Loop over the effects in a window until it is closed.
func preview(_ settings: Settings, seconds: Double) async throws {
    guard let screen = NSScreen.main else { throw TentureError.noDisplay }
    let paths = try samples(settings)
    let size = CGSize(width: 1792, height: 1008)
    let stage = Stage(screen, kind: .preview)
    stage.show(try decodeImage(paths[paths.count - 1], filling: size), layout: settings.layout)
    _ = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: stage.window,
                                               queue: .main) { _ in exit(0) }
    _ = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
        let closing = event.modifierFlags.contains(.command)
            && ["q", "w"].contains(event.charactersIgnoringModifiers ?? "")
        if event.keyCode == 53 || closing { exit(0) }
        return event
    }
    stage.window.makeKeyAndOrderFront(nil)
    NSApplication.shared.activate(ignoringOtherApps: true)
    try await Task.sleep(for: .milliseconds(800))
    // Counted across the loops, so that two effects in a row never show the same image.
    var turn = 0
    while true {
        for (index, effect) in Effect.allCases.enumerated() {
            stage.window.title = "Tenture   /   \(effect.rawValue.capitalized)   ·   \(index + 1) of \(Effect.allCases.count)   —   Esc to close"
            try await play(turn, on: [stage], paths: paths, size: size, seconds: seconds, settings: settings)
            turn += 1
            try await Task.sleep(for: .seconds(1))
        }
    }
}
