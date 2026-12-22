import AppKit
import os
import TentureCore

/// Changes the wallpapers of the resident at regular intervals.
///
/// Each change runs `tenture advance` in its own process, like a keyboard shortcut would. It takes the change
/// lock, updates the history, and keeps the image decoder out of the resident.
final class AutoChange {
    /// The only instance: a single timer waits for the next change of any display.
    static let shared = AutoChange()

    private let log = Logger(subsystem: "local.tenture", category: "auto")
    /// Shortest wait. A change that is starting the resident, or displays waking up, need time to finish.
    private let grace = 10.0
    private var slideshow = Slideshow(origin: .now)
    /// Wait before the next change.
    private var timer: Task<Void, Never>?

    /// Displays that are paused.
    var pauses: [String: SlideshowClock.Pause] { slideshow.pauses }

    /// Take the dates of the changes made by earlier processes. `schedule` then starts the wait.
    ///
    /// - Parameters:
    ///   - lastChanges: Date of the last change of each display.
    ///   - origin: Date used for the other displays.
    func start(lastChanges: [String: Date], origin: Date) {
        slideshow = Slideshow(lastChanges: lastChanges, origin: origin)
    }

    /// Count again from a change that just ended on some displays.
    func changed(_ ids: Set<String>, isChosen: Bool) {
        let groups = groups()
        slideshow.changed(ids, isChosen: isChosen, in: groups, at: .now)
        schedule(groups)
    }

    /// Apply a request of the CLI, to one display or to all of them.
    func perform(_ action: SlideshowAction, on display: String?) {
        let groups = groups()
        let ids = display.map { [$0] } ?? Set(NSScreen.screens.map(\.displayID))
        slideshow.perform(action, on: ids, in: groups, at: .now)
        schedule(groups)
    }

    /// Stop waiting.
    func cancel() {
        timer?.cancel()
        timer = nil
    }

    /// Read the settings and wait for the next change, replacing the current wait.
    func schedule() { schedule(groups()) }

    /// Wait for the next change of these groups, replacing the current wait.
    private func schedule(_ groups: [DisplayGroup]) {
        cancel()
        guard let next = slideshow.next(in: groups, at: .now) else { return }
        timer = Task {
            // The tolerance lets macOS group this wake-up with others.
            try? await Task.sleep(for: .seconds(max(grace, next.delay)),
                                  tolerance: .seconds(min(30, Double(next.interval.seconds) / 20)))
            if !Task.isCancelled { fire() }
        }
    }

    /// Return the connected displays by group, or nothing when no automatic change is possible.
    private func groups() -> [DisplayGroup] {
        do {
            // Read each time, so that editing the settings needs no restart.
            let settings = try load(Files.config, fallback: Settings())
            return settings.mode == .native ? [] : settings.groups(of: NSScreen.screens.map(Display.init))
        } catch {
            log.error("Automatic changes are off: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    /// Change the wallpapers that are due, unless nobody can see them.
    private func fire() {
        // Waking the displays schedules the change again.
        guard NSScreen.screens.contains(where: { CGDisplayIsAsleep(CGDirectDisplayID($0.displayID) ?? 0) == 0 }) else { return }
        // Empty when the settings were edited in the meantime.
        let due = slideshow.due(in: groups(), at: .now)
        guard !due.isEmpty else { return schedule() }
        // A successful change does this too. After a failure, the next attempt waits for a whole interval.
        changed(due, isChosen: false)
        do {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: try executablePath())
            process.arguments = ["advance"] + due.sorted()
            process.terminationHandler = { [log] process in
                if process.terminationStatus != 0 { log.error("Automatic change failed (\(process.terminationStatus))") }
            }
            try process.run()
        } catch {
            log.error("Cannot start an automatic change: \(error.localizedDescription, privacy: .public)")
        }
    }
}
