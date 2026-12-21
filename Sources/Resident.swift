import IOSurface
import AppKit
import QuartzCore

private let portName = "local.wall.resident.\(getuid())" as CFString
private let requests = DispatchQueue(label: "wall.requests")

struct RenderRequest: Codable {
    let paths: Snapshot
    let effect: String
    let seconds: Double
}

struct RenderReply: Codable {
    var paths = Snapshot()
    var error: String?
}

func residentPort() -> CFMessagePort? {
    CFMessagePortCreateRemote(nil, portName)
}

func send(_ port: CFMessagePort, render: RenderRequest? = nil, stop: Bool = false) -> Snapshot {
    let payload = render.map { renderPayload($0, size: pixelSize(NSScreen.screens)) } ?? (Data() as CFData)
    var result: Unmanaged<CFData>?
    let code = CFMessagePortSendRequest(port, stop ? 2 : (render == nil ? 0 : 1),
                                       payload as CFData, 2, 20, CFRunLoopMode.defaultMode.rawValue, &result)
    guard code == 0, let data = result?.takeRetainedValue(),
          let reply = try? JSONDecoder().decode(RenderReply.self, from: data as Data)
    else { fail("Resident unavailable (\(code))") }
    if let error = reply.error { fail(error) }
    return reply.paths
}

func stopResident() {
    guard let port = residentPort() else { return }
    _ = send(port, stop: true)
    CFMessagePortInvalidate(port)
    for _ in 0..<50 {
        if residentPort() == nil { return }
        usleep(30000)
    }
    fail("Resident did not stop")
}

func startResident() {
    if residentPort() == nil {
        let child = Process()
        child.executableURL = Bundle.main.executableURL
        child.arguments = ["serve"]
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        do { try child.run() } catch { fail(error.localizedDescription) }
        for _ in 0..<100 {
            if residentPort() != nil || !child.isRunning { break }
            usleep(50000)
        }
    }
    guard let port = residentPort() else { fail("Cannot start resident") }
    _ = send(port)
    print("Resident active")
}

// Only the main queue touches AppKit or the current layers.
private final class Desktop {
    var stages = [Stage]()
    var paths = Snapshot()
    var images = [String: IOSurface]()
    var generation = 0

    func rebuild() {
        generation += 1
        let old = stages
        stages = NSScreen.screens.map { Stage($0, preview: false) }
        let shared = Set(paths.values).count == 1 ? paths.values.first : nil
        var restored = Snapshot()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for stage in stages {
            let id = displayID(stage.screen)
            if let path = paths[id] ?? shared, let bitmap = images[path] {
                stage.show(bitmap, effect: .fade, seconds: 0, cursor: .zero)
                stage.window.orderFrontRegardless()
                restored[id] = path
            }
        }
        paths = restored
        old.forEach { $0.window.orderOut(nil) }
        CATransaction.commit()
    }

    func show(_ request: RenderRequest, effect: Effect, bitmaps: [String: IOSurface],
              done: DispatchSemaphore) {
        let old = stages.compactMap { $0.current }
        let active = stages
        let cursor = NSEvent.mouseLocation
        paths = request.paths
        images = bitmaps
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            old.forEach { $0.removeFromSuperlayer() }
            active.forEach { $0.current?.mask = nil }
            CATransaction.commit()
            done.signal()
        }
        for stage in active {
            let path = paths[displayID(stage.screen)]!
            stage.show(bitmaps[path]!, effect: effect, seconds: request.seconds, cursor: cursor)
            if !stage.window.isVisible { stage.window.orderFrontRegardless() }
        }
        CATransaction.commit()
    }
}

private let desktop = Desktop()

// Serialize requests off the main thread. The CLI holds the existing queue
// lock until Core Animation acknowledges completion on all displays.
private func handle(_ id: Int32, _ data: CFData?) -> RenderReply {
    if id == 0 { return DispatchQueue.main.sync { RenderReply(paths: desktop.paths) } }
    if id == 2 {
        DispatchQueue.main.asyncAfter(deadline: .now()+0.1) { exit(0) }
        return RenderReply()
    }
    let (generation, ids) = DispatchQueue.main.sync {
        (desktop.generation, Set(desktop.stages.map { displayID($0.screen) }))
    }
    guard id == 1, let data, let (job, decoded) = readPayload(data, ids: ids),
          let effect = Effect(rawValue: job.effect), (0.1...5).contains(job.seconds)
    else { return RenderReply(error: "Invalid frame or displays changed") }
    let done = DispatchSemaphore(value: 0)
    let started = DispatchQueue.main.sync {
        guard generation == desktop.generation else { return false }
        desktop.show(job, effect: effect, bitmaps: decoded, done: done)
        return true
    }
    guard started else { return RenderReply(error: "Displays changed during decoding") }
    guard done.wait(timeout: .now()+job.seconds+3) == .success
    else { return RenderReply(error: "Resident animation timed out") }
    return RenderReply(paths: job.paths)
}

func serve() -> Never {
    desktop.rebuild()
    _ = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                object: nil, queue: .main) { _ in desktop.rebuild() }
    guard let port = CFMessagePortCreateLocal(nil, portName, { _, id, data, _ in
        autoreleasepool {
            let reply = handle(id, data)
            return Unmanaged.passRetained(try! JSONEncoder().encode(reply) as CFData)
        }
    }, nil, nil) else { fail("Resident already active or port unavailable") }
    do {
        try fm.createDirectory(at: storage, withIntermediateDirectories: true)
        let initial = load(nativeHistory, fallback: History())
        try JSONEncoder().encode(initial).write(to: testHistory, options: .atomic)
    } catch { fail("Cannot initialize resident history: \(error)") }
    CFMessagePortSetDispatchQueue(port, requests)
    withExtendedLifetime(port) { NSApplication.shared.run() }
    exit(0)
}
