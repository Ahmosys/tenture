import Foundation

/// The launchd agent that starts the resident when the user logs in.
///
/// Installing or removing it only changes the file, which launchd reads at login. Loading or unloading the
/// agent at that point would start or kill a resident for nothing. `launch()` loads it on demand.
package struct LoginItem {
    /// Name of the agent.
    static let label = "local.tenture.login"
    /// Property list of the agent.
    package let file: URL

    /// Describe the agent stored in a `LaunchAgents` folder.
    package init(directory: URL) {
        file = directory.appendingPathComponent(Self.label + ".plist")
    }

    /// Executable the agent starts, or `nil` when it is not installed.
    package var executable: String? {
        guard let data = try? Data(contentsOf: file),
              let agent = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return (agent["ProgramArguments"] as? [String])?.first
    }

    /// Install the agent, replacing an earlier one.
    package func install(executable: String) throws {
        let agent: [String: Any] = [
            "Label": Self.label,
            "ProgramArguments": [executable, "autostart"],
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua",
            // Without this, launchd slows the process down, and the animations with it.
            "ProcessType": "Interactive",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: agent, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }

    /// Remove the agent, if any.
    package func remove() throws {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
    }

    /// Make the agent match a setting edited by hand.
    ///
    /// A working agent is left alone, so that running another build of Tenture does not redirect it.
    package func update(enabled: Bool, executable: String) throws {
        guard enabled else { return try remove() }
        if let installed = self.executable, FileManager.default.isExecutableFile(atPath: installed) { return }
        try install(executable: executable)
    }

    /// Have launchd start the agent now, and return whether it accepted.
    ///
    /// The agent is always loaded again: launchd remembers the signature of the executable, and refuses to
    /// start one that was rebuilt since. This kills a resident that the agent already runs.
    package func launch() -> Bool {
        let domain = "gui/\(getuid())"
        // Fails when the agent is not loaded, which is fine.
        _ = Self.launchctl("bootout", "\(domain)/\(Self.label)")
        // launchd refuses to load an agent whose last process is still ending.
        for attempt in 0..<5 {
            if attempt > 0 { usleep(100_000) }
            if Self.launchctl("bootstrap", domain, file.path) { return true }
        }
        return false
    }

    /// Run `launchctl` silently, and return whether it succeeded.
    private static func launchctl(_ arguments: String...) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
