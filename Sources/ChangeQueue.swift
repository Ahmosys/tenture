import Foundation
import Darwin

// Only the latest waiting process proceeds. The lock is owned by the process
// for the entire animation, and released by the kernel even on abnormal exit.
final class ChangeQueue {
    private let fd: Int32
    private let latest: URL

    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        latest = directory.appendingPathComponent("latest-request")
        fd = open(directory.appendingPathComponent("running.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    deinit { close(fd) }

    func acquire() throws -> Bool {
        let ticket = Data(UUID().uuidString.utf8)
        try ticket.write(to: latest, options: .atomic)
        let deadline = ProcessInfo.processInfo.systemUptime + 25
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            let code = errno
            guard code == EWOULDBLOCK || code == EINTR else {
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
            if try Data(contentsOf: latest) != ticket { return false }
            if ProcessInfo.processInfo.systemUptime >= deadline { throw POSIXError(.ETIMEDOUT) }
            usleep(30000)
        }
        return try Data(contentsOf: latest) == ticket
    }
}
