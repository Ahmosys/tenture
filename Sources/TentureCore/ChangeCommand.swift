import Foundation

/// The user's command to run after a change: the `onChange` setting.
///
/// It runs once for each new image. The image is given in the environment and never becomes part of the
/// command, so a file name cannot be read as shell code.
package struct ChangeCommand: Equatable {
    /// Path of the new wallpaper.
    package let path: String
    /// Names of the displays that show it.
    package let displays: [String]

    /// Return what to run for the wallpapers that a change gave to the displays, sorted by path.
    package static func all(for wallpapers: Snapshot, on displays: [Display]) -> [ChangeCommand] {
        Set(wallpapers.values).sorted().map { path in
            ChangeCommand(path: path, displays: displays.filter { wallpapers[$0.id] == path }.map(\.name))
        }
    }

    /// Variables added to the environment of the command.
    package var environment: [String: String] {
        ["TENTURE_WALLPAPER": path, "TENTURE_DISPLAYS": displays.joined(separator: "\n")]
    }

    /// Start a command with `/bin/sh` for each image, without waiting for it.
    ///
    /// - Parameter log: File that receives what the commands print. It is emptied first.
    package static func run(_ command: String, for changes: [ChangeCommand], log: URL) throws {
        try Data().write(to: log)
        for change in changes {
            _ = try spawnDetached("/bin/sh", ["-c", command], environment: change.environment, output: log.path)
        }
    }
}

/// Launch a program in the background, in its own session.
///
/// `Foundation.Process` keeps the child in the caller's session, so closing the terminal could take the child
/// with it. The child gets none of the caller's open files, such as the change lock.
///
/// - Parameters:
///   - environment: Variables added to those of this process.
///   - output: File to which the program adds what it prints. Nothing is kept by default.
package func spawnDetached(_ executable: String, _ arguments: [String], environment added: [String: String] = [:],
                           output: String = "/dev/null") throws -> pid_t {
    var attributes: posix_spawnattr_t?
    var actions: posix_spawn_file_actions_t?
    posix_spawnattr_init(&attributes)
    posix_spawn_file_actions_init(&actions)
    defer {
        posix_spawnattr_destroy(&attributes)
        posix_spawn_file_actions_destroy(&actions)
    }
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
    for descriptor in 1...2 as ClosedRange<Int32> {
        posix_spawn_file_actions_addopen(&actions, descriptor, output, O_WRONLY | O_CREAT | O_APPEND, 0o600)
    }
    let variables = ProcessInfo.processInfo.environment.merging(added) { $1 }
    var argv = ([executable] + arguments).map { strdup($0) } + [nil]
    var environment = variables.map { strdup("\($0)=\($1)") } + [nil]
    defer { (argv + environment).forEach { free($0) } }
    var pid: pid_t = 0
    let code = posix_spawn(&pid, executable, &actions, &attributes, &argv, &environment)
    guard code == 0 else { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
    return pid
}
