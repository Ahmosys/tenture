import AppKit
import CoreServices
import os
import TentureCore
import UniformTypeIdentifiers

extension NSWorkspace {
    /// Open the settings file, created when missing, in the app that the user chose for JSON files.
    ///
    /// Without such an app, use the one for plain text: TextEdit, unless the user chose another.
    ///
    /// - Returns: Whether an app was found to open the file.
    @discardableResult
    func openSettings() -> Bool {
        try? Settings.createIfMissing(Files.config)
        if urlForApplication(toOpen: Files.config) != nil { return open(Files.config) }
        guard let editor = urlForApplication(toOpen: .plainText) else { return false }
        open([Files.config], withApplicationAt: editor, configuration: OpenConfiguration())
        return true
    }
}

/// Settings of the resident, read again as soon as the file is saved.
///
/// A mistake in the file does not stop anything: the last valid settings still apply, and a banner explains the
/// mistake until it is fixed. They are also copied to disk, for the commands and for the next start.
final class LiveSettings {
    /// The only instance: there is a single settings file.
    static let shared = LiveSettings()

    private let log = Logger(subsystem: "local.tenture", category: "settings")
    private var settings = Settings()
    /// Content of the file when it was last taken into account. `nil` when there is no file.
    private var content: Data?
    /// Second look at a file with a mistake.
    private var confirmation: Task<Void, Never>?
    private let banner = Banner()

    /// Read the file and follow its changes.
    func start() {
        // Used when the file already has a mistake.
        settings = (try? load(Files.validConfig, fallback: Settings())) ?? Settings()
        accept(read())
        watch()
    }

    /// Return the settings that apply now.
    func latest() -> Settings {
        reload()
        return settings
    }

    /// Take the file into account if it changed.
    ///
    /// Some editors empty or delete the file before they write it, so a mistake is looked at again one second later.
    private func reload() {
        confirmation?.cancel()
        let content = read()
        guard content != self.content else { return }
        if let content, (try? Settings(json: content)) != nil { return accept(content) }
        confirmation = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { accept(read()) }
        }
    }

    /// Return the content of the file.
    private func read() -> Data? { try? Data(contentsOf: Files.config) }

    /// Apply the content of the file, or explain why it cannot be used.
    private func accept(_ content: Data?) {
        self.content = content
        do {
            settings = try load(Files.config, fallback: Settings())
        } catch {
            log.error("\(error.localizedDescription, privacy: .public)")
            let reason = if case .unreadable(_, let reason) = error as? TentureError { reason } else { error.localizedDescription }
            return banner.show(reason)
        }
        banner.hide()
        if let content, content != (try? Data(contentsOf: Files.validConfig)) {
            try? FileManager.default.createDirectory(at: Files.storage, withIntermediateDirectories: true)
            do { try content.write(to: Files.validConfig, options: .atomic) }
            catch { log.error("Cannot copy the settings: \(error.localizedDescription, privacy: .public)") }
        }
        AutoChange.shared.schedule()
    }

    /// Follow the folder of the file, since many editors replace the file instead of changing it.
    private func watch() {
        let folder = Files.config.resolvingSymlinksInPath().deletingLastPathComponent().path
        let changed: FSEventStreamCallback = { _, _, _, _, _, _ in
            MainActor.assumeIsolated { LiveSettings.shared.reload() }
        }
        guard let stream = FSEventStreamCreate(nil, changed, nil, [folder] as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2,
                                               FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents))
        else { return log.error("Cannot follow the settings file") }
        // The stream lives as long as the process.
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }
}
