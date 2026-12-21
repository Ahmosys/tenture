import Darwin
import Foundation

/// Makes wallpaper changes from separate processes run one at a time.
package enum ChangeQueue {
    /// Run a change while holding the lock shared by all processes.
    ///
    /// While a change is running, only the latest waiting request is kept. The lock is scoped to the call
    /// instead of an object's `deinit`, and the kernel releases it if the process exits inside `body`.
    ///
    /// - Parameters:
    ///   - directory: Folder of the lock file, created when missing.
    ///   - body: The change to run.
    /// - Returns: The result of `body`, or `nil` when a newer request replaced this one.
    package static func withLatestRequest<T>(in directory: URL, _ body: () throws -> T) throws -> T? {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fd = open(directory.appendingPathComponent("running.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw lastError() }
        defer { close(fd) }

        let latest = directory.appendingPathComponent("latest-request")
        let ticket = Data(UUID().uuidString.utf8)
        try ticket.write(to: latest, options: .atomic)
        let deadline = ContinuousClock.now + .seconds(25)
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR else { throw lastError() }
            if try Data(contentsOf: latest) != ticket { return nil }
            if ContinuousClock.now >= deadline { throw POSIXError(.ETIMEDOUT) }
            usleep(30_000)
        }
        guard try Data(contentsOf: latest) == ticket else { return nil }
        return try body()
    }

    /// Run `body` unless another process is already in it, so that only one picker is open.
    ///
    /// - Returns: The result of `body`, or `nil` when the lock is taken.
    package static func withPickerLock<T>(in directory: URL, _ body: () throws -> T) throws -> T? {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fd = open(directory.appendingPathComponent("picker.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw lastError() }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK { return nil }
            throw lastError()
        }
        return try body()
    }

    /// Convert `errno` to a Swift error.
    private static func lastError() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}
