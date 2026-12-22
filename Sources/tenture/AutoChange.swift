import AppKit
import os
import TentureCore

/// Changes the wallpaper of the resident at a regular interval.
///
/// Each change runs `tenture random` in its own process, like a keyboard shortcut would. It takes the change
/// lock, updates the history, and keeps the image decoder out of the resident.
final class AutoChange {
    /// The only instance: a resident has a single timer.
    static let shared = AutoChange()

    private let log = Logger(subsystem: "local.tenture", category: "auto")
    /// Shortest wait. A change that is starting the resident, or displays waking up, need time to finish.
    private let grace = 10.0
    /// Last wallpaper change, by the user or by the timer.
    private var last = Date.now
    /// Wait before the next change.
    private var timer: Task<Void, Never>?

    /// Read the interval and wait for the next change, replacing the current wait.
    ///
    /// - Parameter change: Date of a new wallpaper change, or `nil` to count from the last known one.
    func schedule(after change: Date? = nil) {
        cancel()
        if let change { last = min(change, .now) }
        guard let interval = interval() else { return }
        let delay = max(grace, last.addingTimeInterval(interval).timeIntervalSinceNow)
        timer = Task {
            // The tolerance lets macOS group this wake-up with others.
            try? await Task.sleep(for: .seconds(delay), tolerance: .seconds(min(30, interval / 20)))
            if !Task.isCancelled { fire() }
        }
    }

    /// Stop waiting.
    func cancel() {
        timer?.cancel()
        timer = nil
    }

    /// Seconds between two changes, or `nil` when they are off.
    private func interval() -> TimeInterval? {
        do {
            // Read each time, so that editing the settings needs no restart.
            let settings = try load(Files.config, fallback: Settings())
            return settings.mode == .native ? nil : try settings.autoChangeInterval()
        } catch {
            log.error("Automatic changes are off: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Change the wallpaper, unless nobody can see it or the setting was turned off in the meantime.
    private func fire() {
        // Waking the displays schedules the change again.
        let isVisible = NSScreen.screens.contains { CGDisplayIsAsleep(CGDirectDisplayID($0.displayID) ?? 0) == 0 }
        guard interval() != nil, isVisible else { return }
        // A successful change does this too. After a failure, the next attempt waits for a whole interval.
        schedule(after: .now)
        do {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: try executablePath())
            process.arguments = ["random"]
            process.terminationHandler = { [log] process in
                if process.terminationStatus != 0 { log.error("Automatic change failed (\(process.terminationStatus))") }
            }
            try process.run()
        } catch {
            log.error("Cannot start an automatic change: \(error.localizedDescription, privacy: .public)")
        }
    }
}
