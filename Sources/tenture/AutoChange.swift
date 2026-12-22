import AppKit
import os
import TentureCore

/// Changes the wallpaper of the resident at a regular interval.
///
/// Each change runs `tenture next` in its own process, like a keyboard shortcut would. It takes the change
/// lock, updates the history, and keeps the image decoder out of the resident.
final class AutoChange {
    /// The only instance: a resident has a single timer.
    static let shared = AutoChange()

    private let log = Logger(subsystem: "local.tenture", category: "auto")
    /// Shortest wait. A change that is starting the resident, or displays waking up, need time to finish.
    private let grace = 10.0
    private var clock = SlideshowClock(lastChange: .now)
    /// Wait before the next change.
    private var timer: Task<Void, Never>?

    /// Current pause, if any.
    var pause: SlideshowClock.Pause? { clock.pause }

    /// Start waiting when the resident starts.
    ///
    /// - Parameter lastChange: Date of the last change, made by an earlier process.
    func start(lastChange: Date) {
        clock = SlideshowClock(lastChange: lastChange)
        schedule()
    }

    /// Count again from a change that just ended.
    func changed(isChosen: Bool) {
        clock.changed(at: .now, isChosen: isChosen)
        schedule()
    }

    /// Apply a request of the CLI.
    func perform(_ action: SlideshowAction) {
        switch action {
        case .refresh: break
        case .pause: clock.pause(at: .now)
        case .resume: clock.resume(at: .now)
        case .toggle: if clock.pause == nil { clock.pause(at: .now) } else { clock.resume(at: .now) }
        }
        schedule()
    }

    /// Stop waiting.
    func cancel() {
        timer?.cancel()
        timer = nil
    }

    /// Read the interval and wait for the next change, replacing the current wait.
    func schedule() {
        cancel()
        let interval = interval()
        guard let delay = clock.delay(interval, at: .now) else { return }
        timer = Task {
            // The tolerance lets macOS group this wake-up with others.
            try? await Task.sleep(for: .seconds(max(grace, delay)), tolerance: .seconds(min(30, Double(interval.seconds) / 20)))
            if !Task.isCancelled { fire() }
        }
    }

    /// Interval of the settings, or `.off` when they cannot be read.
    private func interval() -> Interval {
        do {
            // Read each time, so that editing the settings needs no restart.
            let settings = try load(Files.config, fallback: Settings())
            return settings.mode == .native ? .off : settings.autoChange ?? .off
        } catch {
            log.error("Automatic changes are off: \(error.localizedDescription, privacy: .public)")
            return .off
        }
    }

    /// Change the wallpaper, unless nobody can see it or the setting was turned off in the meantime.
    private func fire() {
        // Waking the displays schedules the change again.
        let isVisible = NSScreen.screens.contains { CGDisplayIsAsleep(CGDirectDisplayID($0.displayID) ?? 0) == 0 }
        guard interval() != .off, isVisible else { return }
        // A successful change does this too. After a failure, the next attempt waits for a whole interval.
        changed(isChosen: false)
        do {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: try executablePath())
            process.arguments = ["next"]
            process.terminationHandler = { [log] process in
                if process.terminationStatus != 0 { log.error("Automatic change failed (\(process.terminationStatus))") }
            }
            try process.run()
        } catch {
            log.error("Cannot start an automatic change: \(error.localizedDescription, privacy: .public)")
        }
    }
}
