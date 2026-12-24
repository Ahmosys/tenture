import Foundation

/// The user's command to run at each change: the `onChange` setting.
///
/// It runs once for each new image. The image is given in the environment and never becomes part of the
/// command, so a file name cannot be read as shell code.
package struct ChangeCommand: Equatable {
    /// Path of the new wallpaper.
    package let path: String
    /// Names of the displays that show it.
    package let displays: [String]

    /// Return what to run for the wallpapers that a change gives to the displays, sorted by path.
    package static func all(for wallpapers: Snapshot, on displays: [Display]) -> [ChangeCommand] {
        Set(wallpapers.values).sorted().map { path in
            ChangeCommand(path: path, displays: displays.filter { wallpapers[$0.id] == path }.map(\.name))
        }
    }

    /// Shell script that runs the command, its `$0`, for each pair of arguments: an image and its displays.
    private static let loop = """
        while [ $# -gt 0 ]; do
            TENTURE_WALLPAPER=$1 TENTURE_DISPLAYS=$2 /bin/sh -c "$0"
            shift 2
        done
        """

    /// Run a command with `/bin/sh` for each image, one after the other, without waiting for the end.
    ///
    /// - Parameter log: File that receives what the commands print. It is emptied first.
    package static func run(_ command: String, for changes: [ChangeCommand], log: URL) throws {
        try Data().write(to: log)
        let arguments = changes.flatMap { [$0.path, $0.displays.joined(separator: "\n")] }
        _ = try spawnDetached("/bin/sh", ["-c", loop, command] + arguments, output: log.path)
    }
}

/// Launch a program in the background, in its own session.
///
/// `Foundation.Process` keeps the child in the caller's session, so closing the terminal could take the child
/// with it. The child gets none of the caller's open files, such as the change lock.
///
/// - Parameter output: File to which the program adds what it prints. Nothing is kept by default.
package func spawnDetached(_ executable: String, _ arguments: [String], output: String = "/dev/null") throws -> pid_t {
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
    var argv = ([executable] + arguments).map { strdup($0) } + [nil]
    var environment = ProcessInfo.processInfo.environment.map { strdup("\($0)=\($1)") } + [nil]
    defer { (argv + environment).forEach { free($0) } }
    var pid: pid_t = 0
    let code = posix_spawn(&pid, executable, &actions, &attributes, &argv, &environment)
    guard code == 0 else { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
    return pid
}
