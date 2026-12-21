import AppKit
import TentureCore

/// Change the wallpaper macOS itself displays, hiding the switch behind an animation.
///
/// Each screen is covered with its current image, animated to the new one, and the native setting is
/// updated underneath. A failed screen does not roll back the others.
///
/// - Parameters:
///   - request: Wallpaper of each display, with the effect and its duration.
///   - current: Wallpapers shown before the change.
///   - screens: Screens to update.
///   - save: Persists the history. Called only when every screen was updated.
func changeNatively(_ request: RenderRequest, from current: Snapshot, screens: [NSScreen],
                    save: () throws -> Void) async throws {
    let images = await decodeImages(Set(request.paths.values).union(current.values), filling: pixelSize(screens))
    var destinations = [String: CGImage]()
    for screen in screens {
        guard let path = request.paths[screen.displayID] else { throw TentureError.noDisplay }
        guard let image = images[path] else { throw TentureError.cannotDecode(path: path) }
        destinations[screen.displayID] = image
    }

    let stages = screens.map { Stage($0, kind: .desktop) }
    withoutActions {
        for stage in stages {
            if let image = current[stage.screen.displayID].flatMap({ images[$0] }) { stage.show(image) }
        }
    }
    stages.forEach { $0.window.orderFrontRegardless() }
    try await Task.sleep(for: .milliseconds(150))

    var failures = [String]()
    var updated = ContinuousClock.now
    /// Set the native wallpaper of one screen and collect its error, if any.
    func applyNative(_ stage: Stage) {
        let url = URL(fileURLWithPath: request.paths[stage.screen.displayID]!)
        do { try NSWorkspace.shared.setDesktopImageURL(url, for: stage.screen, options: [:]) }
        catch { failures.append("\(stage.screen.localizedName): \(error.localizedDescription)") }
        updated = .now
    }
    // Dynamic wallpapers may have no usable source image. Those screens wait
    // until the destination hides the native update.
    let covered = stages.filter(\.isCovered)
    let uncovered = stages.filter { !$0.isCovered }
    await withCheckedContinuation { continuation in
        Stage.transition(stages, effect: request.effect, seconds: request.seconds,
                         contents: { destinations[$0.screen.displayID]! }) { continuation.resume() }
        CATransaction.flush()
        covered.forEach(applyNative)
    }
    uncovered.forEach(applyNative)
    if failures.isEmpty { try save() }
    // Leave macOS enough time to draw before removing the cover.
    try await Task.sleep(until: updated + .milliseconds(650), clock: .continuous)
    stages.forEach { $0.window.orderOut(nil) }
    guard failures.isEmpty else { throw TentureError.nativeChangeFailed(failures) }
}
