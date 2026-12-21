import AppKit
import TentureCore

/// Requests the CLI can send to the resident.
nonisolated enum ResidentMessage: Int32 { case snapshot, render, stop }

/// Answer of the resident to any message.
nonisolated struct RenderReply: Codable {
    /// Wallpapers on screen after the request.
    var paths = Snapshot()
    /// Reason of the failure, or `nil` on success.
    var error: String?
}

/// Name of the local message port, unique per user.
nonisolated let residentPortName = "local.tenture.resident.\(getuid())"

/// CLI side of the resident mode: finds, starts, calls and stops the background process.
struct ResidentClient {
    /// Connection to the running resident.
    private let port: CFMessagePort

    /// Connect to the resident, or return `nil` when none is running.
    init?() {
        guard let port = CFMessagePortCreateRemote(nil, residentPortName as CFString) else { return nil }
        self.port = port
    }

    /// Whether a resident is currently listening.
    static var isRunning: Bool { ResidentClient() != nil }

    /// Send a message and wait for the reply, for up to 20 seconds.
    @discardableResult
    private func send(_ message: ResidentMessage, _ payload: Data = Data()) throws -> Snapshot {
        var result: Unmanaged<CFData>?
        let code = CFMessagePortSendRequest(port, message.rawValue, payload as CFData, 2, 20,
                                            CFRunLoopMode.defaultMode.rawValue, &result)
        guard code == kCFMessagePortSuccess, let data = result?.takeRetainedValue(),
              let reply = try? JSONDecoder().decode(RenderReply.self, from: data as Data)
        else { throw TentureError.residentUnavailable(code: code) }
        if let error = reply.error { throw TentureError.residentRejected(error) }
        return reply.paths
    }

    /// Return the wallpapers the resident is showing.
    func snapshot() throws -> Snapshot { try send(.snapshot) }

    /// Decode the images of a request and have the resident animate them.
    ///
    /// Returns once the animation has finished on every display.
    func render(_ request: RenderRequest, filling size: CGSize) throws {
        var images = [String: CGImage]()
        for path in Set(request.paths.values) {
            images[path] = try decodeImage(path, filling: size, cache: false)
        }
        try send(.render, FramePayload.encode(request, images: images))
    }

    /// Stop the resident, if any, and wait until it is gone.
    static func stop() throws {
        guard let client = ResidentClient() else { return }
        try client.send(.stop)
        CFMessagePortInvalidate(client.port)
        for _ in 0..<50 {
            if !isRunning { return }
            usleep(30_000)
        }
        throw TentureError.residentDidNotStop
    }

    /// Return a client for the running resident, starting it first when needed.
    @discardableResult
    static func start() throws -> ResidentClient {
        if let client = ResidentClient() { return client }
        let pid = try spawnDetached(["serve"])
        for _ in 0..<100 {
            if let client = ResidentClient() {
                _ = try client.snapshot()
                return client
            }
            var status: Int32 = 0
            if waitpid(pid, &status, WNOHANG) == pid { break }
            usleep(50_000)
        }
        throw TentureError.residentDidNotStart
    }

    /// Launch this executable in the background, in its own session.
    ///
    /// `Foundation.Process` keeps the child in the caller's session, so closing the terminal could take the
    /// resident with it.
    private static func spawnDetached(_ arguments: [String]) throws -> pid_t {
        guard let executable = Bundle.main.executablePath else { throw TentureError.residentDidNotStart }
        var attributes: posix_spawnattr_t?
        var actions: posix_spawn_file_actions_t?
        posix_spawnattr_init(&attributes)
        posix_spawn_file_actions_init(&actions)
        defer {
            posix_spawnattr_destroy(&attributes)
            posix_spawn_file_actions_destroy(&actions)
        }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
        for descriptor in 0...2 as ClosedRange<Int32> {
            posix_spawn_file_actions_addopen(&actions, descriptor, "/dev/null", O_RDWR, 0)
        }
        var argv = ([executable] + arguments).map { strdup($0) } + [nil]
        var environment = ProcessInfo.processInfo.environment.map { strdup("\($0)=\($1)") } + [nil]
        defer { (argv + environment).forEach { free($0) } }
        var pid: pid_t = 0
        let code = posix_spawn(&pid, executable, &actions, &attributes, &argv, &environment)
        guard code == 0 else { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
        return pid
    }
}
