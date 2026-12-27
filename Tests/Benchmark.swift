// Benchmark of the resident mode on the real desktop.
//
//     swift -O Tests/Benchmark.swift [EXECUTABLE]
//
// The work is the same at each run: generated images, a temporary home folder and fixed transitions. The
// times still depend on the machine, its load and its displays. Your settings and history are not used.
import AppKit
import ImageIO

let executable = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".build/release/tenture")
/// Process to stop when the benchmark fails.
var resident: Process?
let home = FileManager.default.temporaryDirectory.appendingPathComponent("tenture-benchmark-\(getpid())")
let library = home.appendingPathComponent("walls")
/// Length of the transitions, longer than the preparation of the next image.
let seconds = 1.0

/// Print an error, remove the temporary files and exit.
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    resident?.terminate()
    try? FileManager.default.removeItem(at: home)
    exit(1)
}

/// Seeded generator (SplitMix64), so that every run draws the same images.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Write an image made of random shapes and grain, about as hard to decode as a photo.
func writeImage(_ name: String, type: String, width: Int, height: Int, seed: UInt64) {
    var random = Seeded(state: seed)
    func context(_ width: Int, _ height: Int) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    }
    let grain = context(256, 256)
    let bytes = grain.data!.assumingMemoryBound(to: UInt8.self)
    for index in 0..<256 * 256 * 4 { bytes[index] = UInt8.random(in: 0...255, using: &random) }

    let canvas = context(width, height)
    for _ in 0..<300 {
        canvas.setFillColor(red: .random(in: 0...1, using: &random), green: .random(in: 0...1, using: &random),
                            blue: .random(in: 0...1, using: &random), alpha: 0.4)
        let side = CGFloat.random(in: 50...1500, using: &random)
        canvas.fillEllipse(in: CGRect(x: .random(in: -500...CGFloat(width), using: &random),
                                      y: .random(in: -500...CGFloat(height), using: &random), width: side, height: side))
    }
    canvas.setAlpha(0.08)
    canvas.draw(grain.makeImage()!, in: CGRect(x: 0, y: 0, width: 256, height: 256), byTiling: true)

    let file = library.appendingPathComponent(name)
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let output = CGImageDestinationCreateWithURL(file as CFURL, type as CFString, 1, nil) else { fail("Cannot write \(name)") }
    CGImageDestinationAddImage(output, canvas.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(output) else { fail("Cannot write \(name)") }
}

/// Create a process for this executable.
func process(_ arguments: [String]) -> Process {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    return process
}

/// Run a command and return its duration in milliseconds.
///
/// `Process.waitUntilExit` notices the end up to 70 ms late, so this waits with `waitpid`.
func time(_ arguments: [String]) -> Double {
    var argv = ([executable.path] + arguments).map { strdup($0) } + [nil]
    defer { argv.forEach { free($0) } }
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
    var pid: pid_t = 0, status: Int32 = 0
    let elapsed = ContinuousClock().measure {
        guard posix_spawn(&pid, executable.path, &actions, nil, &argv, environ) == 0 else { fail("Cannot run \(executable.path)") }
        while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
    }
    guard status == 0 else { fail("Failed: tenture \(arguments.joined(separator: " "))") }
    return elapsed / .milliseconds(1)
}

/// Memory of a process in megabytes, as Activity Monitor shows it, and its CPU time in seconds.
func usage(_ pid: pid_t) -> (memory: Double, cpu: Double) {
    var info = rusage_info_v4()
    let code = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
    }
    guard code == 0 else { fail("The resident stopped") }
    var base = mach_timebase_info_data_t()
    mach_timebase_info(&base)
    let ticks = Double(info.ri_user_time + info.ri_system_time)
    return (Double(info.ri_phys_footprint) / 1_048_576, ticks * Double(base.numer) / Double(base.denom) / 1e9)
}

/// Print a table row with the median and the worst value.
func report(_ name: String, _ values: [Double], _ unit: String) {
    let sorted = values.sorted()
    print(String(format: "| %@ | %.0f %@ | %.0f %@ |", name, sorted[sorted.count / 2], unit, sorted.last!, unit))
}

// MARK: - Setup

// Every command started from here uses the temporary home folder.
setenv("CFFIXED_USER_HOME", home.path, 1)

let status = process(["status"]), answer = Pipe()
status.standardOutput = answer
do { try status.run() } catch { fail("No executable at \(executable.path). Run: swift build -c release") }
guard String(decoding: answer.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) == "Native\n"
else { fail("Run `tenture stop` first: only one resident can run at a time") }

for index in 0..<16 { writeImage("random/\(index).jpg", type: "public.jpeg", width: 3840, height: 2160, seed: UInt64(index)) }
let formats = [("4K JPEG", "4k.jpg", "public.jpeg", 3840, 2160), ("4K PNG", "4k.png", "public.png", 3840, 2160),
               ("24 MP JPEG", "24mp.jpg", "public.jpeg", 6000, 4000)]
for (index, format) in formats.enumerated() {
    // Two images each, to alternate between them.
    for copy in 0..<2 {
        writeImage("formats/\(copy)-\(format.1)", type: format.2, width: format.3, height: format.4, seed: UInt64(100 + index * 2 + copy))
    }
}
let config = home.appendingPathComponent(".config/tenture/config.json")
try FileManager.default.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
let settings: [String: Any] = ["directory": library.path, "exclude": ["formats"], "transition": "fade", "duration": seconds,
                               "mode": "resident", "syncNative": false]
try JSONSerialization.data(withJSONObject: settings).write(to: config)

let server = process(["serve"])
resident = server
try server.run()
Thread.sleep(forTimeInterval: 2)
guard server.isRunning else { fail("The resident did not start") }

// MARK: - Measures

let prepared = home.appendingPathComponent("Library/Caches/Tenture/next-wallpaper")
var memory = [Double]()
/// Run a change, and return its duration without the animation.
func change(_ arguments: String...) -> Double {
    let elapsed = time(arguments)
    Thread.sleep(forTimeInterval: 0.5)
    memory.append(usage(server.processIdentifier).memory)
    return elapsed - seconds * 1000
}

var size = 0
sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
var brand = [UInt8](repeating: 0, count: size)
sysctlbyname("machdep.cpu.brand_string", &brand, &size, nil, 0)
let displays = NSScreen.screens.map { "\(Int($0.frame.width * $0.backingScaleFactor))x\(Int($0.frame.height * $0.backingScaleFactor))" }
let version = ProcessInfo.processInfo.operatingSystemVersion
print("\(String(decoding: brand.dropLast(), as: UTF8.self)), macOS \(version.majorVersion).\(version.minorVersion), displays: \(displays.joined(separator: ", "))\n")
print("| Measure | Median | Worst |\n|---|---|---|")

_ = change("random") // prepares the next image, and warms the file caches
report("`random`, next image prepared", (0..<20).map { _ in change("random") }, "ms")
report("`random`, nothing prepared", (0..<10).map { _ in
    try? FileManager.default.removeItem(at: prepared)
    return change("random")
}, "ms")
report("`previous`", (0..<10).map { _ in change("previous") }, "ms")
for (name, file, _, _, _) in formats {
    report("`set`, \(name)", (0..<10).map { change("set", library.appendingPathComponent("formats/\($0 % 2)-\(file)").path) }, "ms")
}
report("`current`", (0..<20).map { _ in time(["current"]) }, "ms")
report("Resident memory after a change", memory, "MB")

Thread.sleep(forTimeInterval: 2)
let before = usage(server.processIdentifier).cpu
Thread.sleep(forTimeInterval: 10)
print(String(format: "| Resident CPU when idle, over 10 s | %.2f %% | |", (usage(server.processIdentifier).cpu - before) * 10))

server.terminate()
server.waitUntilExit()
try? FileManager.default.removeItem(at: home)
