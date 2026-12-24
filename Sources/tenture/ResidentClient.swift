import Foundation
import TentureCore

/// Requests the CLI can send to the resident.
nonisolated enum ResidentMessage: Int32 { case state, render, stop, slideshow }

/// Displays and the wallpaper on each one.
nonisolated struct DesktopState: Codable {
    /// Version of the process that made this state. `nil` for 0.1.0, which did not send it.
    var version: String? = Command.versionNumber
    /// Connected displays.
    var displays = [Display]()
    /// Wallpaper of each display. An unknown one is left out.
    var paths = Snapshot()
    /// ID of the display under the pointer.
    var cursor: String?
    /// Pause of the automatic changes, by display. The others are not paused.
    var pauses = [String: SlideshowClock.Pause]()
}

/// Payload of a slideshow message.
nonisolated struct SlideshowRequest: Codable {
    let action: SlideshowAction
    /// ID of the display concerned. `nil` for all of them.
    let display: String?
}

/// Answer of the resident to any message.
nonisolated struct ResidentReply: Codable {
    /// Displays and wallpapers after the request.
    var state = DesktopState()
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
    private func send(_ message: ResidentMessage, _ payload: Data = Data()) throws -> DesktopState {
        var result: Unmanaged<CFData>?
        let code = CFMessagePortSendRequest(port, message.rawValue, payload as CFData, 2, 20,
                                            CFRunLoopMode.defaultMode.rawValue, &result)
        guard code == kCFMessagePortSuccess, let data = result?.takeRetainedValue(),
              let reply = try? JSONDecoder().decode(ResidentReply.self, from: data as Data)
        else { throw TentureError.residentUnavailable(code: code) }
        if let error = reply.error { throw TentureError.residentRejected(error) }
        return reply.state
    }

    /// Return the displays and the wallpapers the resident is showing.
    func state() throws -> DesktopState { try send(.state) }

    /// Have the resident animate to decoded images.
    ///
    /// Returns once the animation has finished on every display.
    func render(_ request: RenderRequest, images: [DecodedImage]) throws {
        try send(.render, FramePayload.encode(request, images: images))
    }

    /// Pause, resume or refresh the automatic changes, and return the resulting state.
    ///
    /// - Parameter display: ID of the display concerned. `nil` for all of them.
    func slideshow(_ action: SlideshowAction, on display: String? = nil) throws -> DesktopState {
        try send(.slideshow, JSONEncoder().encode(SlideshowRequest(action: action, display: display)))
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
    ///
    /// A resident of another version, left running by an update, is replaced. The pauses that the user asked
    /// for are kept.
    ///
    /// - Parameter agent: Login agent of this executable, when the settings allow it to run. launchd then
    ///   owns the resident, which no longer depends on the program that called the CLI.
    @discardableResult
    static func start(with agent: LoginItem?) throws -> ResidentClient {
        guard let running = ResidentClient() else { return try launch(with: agent) }
        let state = try running.state()
        if state.version == Command.versionNumber { return running }
        // It answers its messages one at a time, so a transition in progress ends first.
        try stop()
        let client = try launch(with: agent)
        for (display, pause) in state.pauses where pause == .requested { _ = try client.slideshow(.pause, on: display) }
        return client
    }

    /// Start a resident and return its client.
    private static func launch(with agent: LoginItem?) throws -> ResidentClient {
        if let agent, agent.launch(), let client = try waitUntilReady() { return client }
        // No agent, or launchd refused it: the user can block it in System Settings.
        let pid = try spawnDetached(["serve"])
        guard let client = try waitUntilReady(pid) else { throw TentureError.residentDidNotStart }
        return client
    }

    /// Wait up to 5 seconds for the resident to answer. Returns `nil` when it does not.
    ///
    /// - Parameter pid: Child process to watch, to stop waiting as soon as it ends.
    private static func waitUntilReady(_ pid: pid_t? = nil) throws -> ResidentClient? {
        for _ in 0..<100 {
            if let client = ResidentClient() {
                _ = try client.state()
                return client
            }
            var status: Int32 = 0
            if let pid, waitpid(pid, &status, WNOHANG) == pid { return nil }
            usleep(50_000)
        }
        return nil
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
