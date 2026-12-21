import Foundation

/// The launchd agent that starts the resident when the user logs in.
///
/// Only the file is managed: launchd reads the folder at login. Loading or unloading the agent right away
/// would start or kill a resident for nothing.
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
}
