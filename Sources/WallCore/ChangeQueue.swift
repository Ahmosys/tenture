import Darwin
import Foundation

package enum ChangeQueue {
    // Run body while holding the lock, or return nil when a newer request
    // replaced this one. The lock is scoped to the call instead of an object's
    // deinit, and the kernel releases it if the process exits inside body.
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

    private static func lastError() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}
