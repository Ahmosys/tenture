// Desktop overlay and wipe adapted from Paul Couach's WalBridge (see LICENSE-WalBridge).
import AppKit
import ImageIO
import UniformTypeIdentifiers
import QuartzCore

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

enum Effect: String, CaseIterable { case grow, wipe, slide, fade }

func image(_ url: URL, size: CGSize, cache: Bool = true) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: cache] as CFDictionary),
          let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
          let w = props[kCGImagePropertyPixelWidth as String] as? CGFloat,
          let h = props[kCGImagePropertyPixelHeight as String] as? CGFloat,
          w > 0, h > 0 else { return nil }
    let scale = min(1, max(size.width / w, size.height / h))
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCache: cache, kCGImageSourceShouldCacheImmediately: cache,
        kCGImageSourceThumbnailMaxPixelSize: ceil(max(w,h) * scale)
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

func animate(_ layer: CALayer, _ key: String, from: Any, to: Any, seconds: Double) {
    let motion = CABasicAnimation(keyPath: key)
    motion.fromValue = from
    motion.toValue = to
    motion.duration = seconds
    motion.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    layer.add(motion, forKey: key)
}

final class Stage {
    let window: NSWindow
    let screen: NSScreen
    let root = CALayer()
    var current: CALayer?
    init(_ screen: NSScreen, preview: Bool) {
        self.screen = screen
        let frame = preview ? CGRect(x: 0, y: 0, width: 896, height: 504) : screen.frame
        window = NSWindow(contentRect: frame, styleMask: preview ? [.titled,.closable,.miniaturizable] : .borderless,
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        if preview {
            window.center()
            window.title = "Wall"
        } else {
            window.animationBehavior = .none
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
            window.ignoresMouseEvents = true
            window.hasShadow = false
            window.collectionBehavior = [.stationary, .canJoinAllSpaces]
        }
        window.isOpaque = false
        window.backgroundColor = .clear
        root.frame = CGRect(origin: .zero, size: frame.size)
        root.masksToBounds = true
        window.contentView?.layer = root
        window.contentView?.wantsLayer = true
    }

    func show(_ image: AnyObject, effect: Effect, seconds: Double, cursor: CGPoint) {
        let bounds = root.bounds
        let next = CALayer()
        next.frame = bounds
        next.contents = image
        next.contentsGravity = .resizeAspectFill
        root.addSublayer(next)
        current = next
        guard seconds > 0 else { return }
        switch effect {
        case .fade:
            animate(next, "opacity", from: 0, to: 1, seconds: seconds)
        case .slide, .wipe:
            let target: CALayer
            if effect == .wipe {
                let mask = CALayer()
                mask.backgroundColor = CGColor.white
                mask.frame = bounds
                next.mask = mask
                target = mask
            } else { target = next }
            animate(target, "position.x", from: -bounds.midX, to: bounds.midX, seconds: seconds)
        case .grow:
            let local = window.convertPoint(fromScreen: cursor)
            let p = bounds.contains(local) ? local : CGPoint(x: bounds.midX, y: bounds.midY)
            let radius = hypot(max(p.x, bounds.width - p.x), max(p.y, bounds.height - p.y)) + 1
            let mask = CAShapeLayer()
            mask.frame = bounds
            func circle(_ r: CGFloat) -> CGPath {
                CGPath(ellipseIn: CGRect(x: p.x-r, y: p.y-r, width: 2*r, height: 2*r), transform: nil)
            }
            mask.path = circle(radius)
            next.mask = mask
            animate(mask, "path", from: circle(0.1), to: circle(radius), seconds: seconds)
        }
    }
}

let usage = """
wallctl random [--collection NAME] | previous | pick | set PATH
        [--transition grow|wipe|slide|fade|random] [--duration 0.1...5] [--dry-run]
wallctl list [--collection NAME] | current | history | demo | preview
wallctl mode [resident|native] | start | status | stop
Settings: ~/.config/wall/config.json
"""
var args = Array(CommandLine.arguments.dropFirst())
let mode = args.isEmpty ? "preview" : args.removeFirst()
if ["help","-h","--help"].contains(mode) { print(usage); exit(0) }
let preview = mode == "preview"
let applying = ["random","previous","pick","set"].contains(mode)
let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser
let config = home.appendingPathComponent(".config/wall/config.json")
let storage = home.appendingPathComponent("Library/Application Support/WallCLI")
let nativeHistory = storage.appendingPathComponent("history.json")
let testHistory = storage.appendingPathComponent("resident-history.json")
var stateFile = nativeHistory
func load<T: Decodable>(_ path: URL, fallback: T) -> T {
    guard fm.fileExists(atPath: path.path) else { return fallback }
    do { return try JSONDecoder().decode(T.self, from: Data(contentsOf: path)) }
    catch { fail("Cannot read \(path.path): \(error)") }
}
if mode == "status" || mode == "mode" && args.isEmpty {
    guard args.isEmpty else { fail(usage) }
    print(residentPort() == nil ? "Native" : "Resident active")
    exit(0)
}
if ["mode","start","stop"].contains(mode) {
    let choice: WallpaperMode
    if mode == "mode", args.count == 1, let value = WallpaperMode(rawValue: args[0]) {
        choice = value
    } else if mode == "start" && args.isEmpty { choice = .resident }
    else if mode == "stop" && args.isEmpty { choice = .native }
    else { fail(usage) }
    do {
        let path = config.resolvingSymlinksInPath()
        let existing = fm.fileExists(atPath: path.path) ? try Data(contentsOf: path) : try JSONEncoder().encode(Settings())
        guard var object = try JSONSerialization.jsonObject(with: existing) as? [String: Any] else { fail("Invalid settings") }
        object["mode"] = choice.rawValue
        // Avoid writing 1.1 as 1.1000000000000001.
        if let value = object["duration"] as? Double { object["duration"] = NSDecimalNumber(string: String(value)) }
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        _ = try JSONDecoder().decode(Settings.self, from: data)
        try fm.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (data + Data([10])).write(to: path, options: .atomic)
    } catch { fail("Cannot save mode: \(error)") }
    if choice == .resident { startResident() }
    else { stopResident(); print("Native") }
    exit(0)
}
guard applying || ["serve","demo","preview","current","list","history"].contains(mode) else { fail(usage) }
let settings = load(config, fallback: Settings())
var collection: String?
var transition = settings.transition
var seconds = String(settings.duration)
var dryRun = false
var file: URL?
if mode == "set" {
    guard !args.isEmpty else { fail(usage) }
    file = URL(fileURLWithPath: (args.removeFirst() as NSString).expandingTildeInPath)
    if let name = args.first, !name.hasPrefix("--") {
        transition = args.removeFirst()
        if let value = args.first, !value.hasPrefix("--") { seconds = args.removeFirst() }
    }
}
while !args.isEmpty {
    switch args.removeFirst() {
    case "--collection" where ["random","list"].contains(mode) && !args.isEmpty: collection = args.removeFirst()
    case "--transition" where applying && !args.isEmpty: transition = args.removeFirst()
    case "--duration" where applying && !args.isEmpty: seconds = args.removeFirst()
    case "--dry-run" where applying: dryRun = true
    default: fail(usage)
    }
}
guard let selected = transition == "random" ? Effect.allCases.randomElement() : Effect(rawValue: transition),
      let duration = Double(seconds), (0.1...5).contains(duration) else { fail(usage) }
if mode == "list" {
    settings.images(collection: collection).forEach { print($0.path) }
    exit(0)
}
if mode == "history" {
    let saved = load(residentPort() == nil ? nativeHistory : testHistory, fallback: History())
    for item in saved.previous.reversed() { print(Set(item.values).sorted().joined(separator: " | ")) }
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(preview ? .regular : .accessory)
if mode == "serve" {
    serve()
}
if mode == "pick" {
    let panel = NSOpenPanel()
    panel.directoryURL = settings.root
    panel.allowedContentTypes = [.image]
    panel.prompt = "Apply"
    app.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK else { exit(0) }
    file = panel.url
}
var changeQueue: ChangeQueue?
if applying && !dryRun {
    do {
        changeQueue = try ChangeQueue(directory: storage)
        guard try changeQueue!.acquire() else { exit(0) }
    } catch { fail("Cannot coordinate wallpaper change: \(error.localizedDescription)") }
}
if applying && !dryRun {
    if settings.mode == .resident && residentPort() == nil { startResident() }
    if settings.mode == .native { stopResident() }
}
let screens = preview ? [NSScreen.main].compactMap { $0 } : NSScreen.screens
guard !screens.isEmpty else { fail("No desktop session available") }
func displayID(_ screen: NSScreen) -> String {
    let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! NSNumber
    return number.stringValue
}
let resident = applying || mode == "current" ? residentPort() : nil
if resident != nil { stateFile = testHistory }
var current = resident.map { send($0) } ?? Snapshot()
for screen in screens {
    if current[displayID(screen)] == nil, let url = NSWorkspace.shared.desktopImageURL(for: screen) {
        current[displayID(screen)] = url.path
    }
    if mode == "current" { print("\(screen.localizedName): \(current[displayID(screen)] ?? "unknown")") }
}
if mode == "current" { exit(0) }
var history = applying ? load(stateFile, fallback: History()) : History()
var destinations = Snapshot()
if applying {
    if mode == "previous" {
        guard let last = history.back(from: current, displays: screens.map(displayID)) else { fail("No earlier wallpaper available") }
        destinations = last
    } else {
        if mode == "random" {
            file = history.draw(settings.images(collection: collection), collection: collection, current: current)
        }
        guard let file else { fail("No different wallpaper available in this collection") }
        for screen in screens { destinations[displayID(screen)] = file.path }
        if destinations != current { history.remember(current) }
    }
}
var status: Int32 = 0
if let resident, applying && !dryRun {
    let job = RenderRequest(paths: destinations, effect: selected.rawValue, seconds: duration)
    _ = send(resident, render: job)
    saveHistory()
    print("Completed \(selected.rawValue) on \(screens.count) display(s) in resident mode")
    exit(status)
}
func pixelSize(_ screens: [NSScreen]) -> CGSize {
    screens.reduce(CGSize.zero) { size, screen in
        let frame = screen.frame.size, scale = screen.backingScaleFactor
        return CGSize(width: max(size.width, frame.width * scale), height: max(size.height, frame.height * scale))
    }
}
let pixels = pixelSize(screens)
let target = preview ? CGSize(width: 1792, height: 1008) : pixels
let urls = applying ? [] : Array(settings.images(collection: nil).shuffled().prefix(4))
var bitmaps = [String:CGImage]()
if applying {
    for path in Set(destinations.values) {
        guard let bitmap = image(URL(fileURLWithPath: path), size: target) else { fail("Cannot decode \(path)") }
        bitmaps[path] = bitmap
        print("\(selected.rawValue) · \(duration)s · \(path)")
    }
    if dryRun { exit(0) }
}
let stages = screens.map { Stage($0, preview: preview) }
let effects = applying ? [selected] : Effect.allCases
var index = 0
func later(_ delay: Double, _ action: @escaping () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now()+delay, execute: action)
}
func finish() {
    CATransaction.begin()
    CATransaction.setCompletionBlock { exit(status) }
    for stage in stages {
        stage.root.opacity = 0
        animate(stage.root, "opacity", from: 1, to: 0, seconds: 0.45)
    }
    CATransaction.commit()
}
var nativeStart: TimeInterval?
func applyNative(_ stage: Stage) {
    let screen = stage.screen
    let url = URL(fileURLWithPath: destinations[displayID(screen)]!)
    do { try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:]) }
    catch { status = 1; fputs("\(screen.localizedName): \(error)\n", stderr) }
    nativeStart = ProcessInfo.processInfo.systemUptime
}
func saveHistory() {
    guard status == 0 else { return }
    do { try JSONEncoder().encode(history).write(to: stateFile, options: .atomic) }
    catch { status = 1; fputs("History write failed: \(error)\n", stderr) }
}
func step() {
    if index == effects.count {
        if preview { index = 0 } else { finish(); return }
    }
    let effect = effects[index]
    let sample = applying ? nil : image(urls[index % urls.count], size: target)
    if !applying && sample == nil { fail("Cannot decode sample") }
    let old = stages.compactMap { $0.current }
    let covered = stages.filter { $0.current != nil }
    let uncovered = stages.filter { $0.current == nil }
    let cursor = NSEvent.mouseLocation
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    CATransaction.setCompletionBlock {
        old.forEach { $0.removeFromSuperlayer() }
        stages.forEach { $0.current?.mask = nil }
        if applying {
            // Dynamic wallpapers may not have a usable source image.
            uncovered.forEach(applyNative)
            if !uncovered.isEmpty { saveHistory() }
            // Leave enough time for short transitions and unsupported old images.
            let elapsed = ProcessInfo.processInfo.systemUptime - (nativeStart ?? 0)
            later(max(0, 0.65 - elapsed)) {
                stages.forEach { $0.window.orderOut(nil) }
                print("Completed \(effect.rawValue) on \(screens.count) display(s)")
                exit(status)
            }
            return
        }
        print("Completed \(effect.rawValue) on \(screens.count) display(s)")
        index += 1
        later(1.0, step)
    }
    for stage in stages {
        if preview { stage.window.title = "Wall   /   \(effect.rawValue.capitalized)   ·   \(index+1) of \(effects.count)   —   Esc to close" }
        let bitmap = sample ?? bitmaps[destinations[displayID(stage.screen)]!]!
        stage.show(bitmap, effect: effect, seconds: duration, cursor: cursor)
    }
    CATransaction.commit()
    if applying {
        CATransaction.flush()
        covered.forEach(applyNative)
        if uncovered.isEmpty { saveHistory() }
    }
}
guard applying || !urls.isEmpty else { fail("No images in \(settings.root.path)") }
if preview {
    guard let initial = image(urls.last!, size: target) else { fail("Cannot open preview image") }
    stages[0].show(initial, effect: .fade, seconds: 0, cursor: .zero)
    NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: stages[0].window, queue: .main) { _ in exit(0) }
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
        if event.keyCode == 53 || (event.modifierFlags.contains(.command) && ["q","w"].contains(event.charactersIgnoringModifiers ?? "")) { exit(0) }
        return event
    }
}
if applying {
    // Shield the desktop during the native update, using each display's own image.
    var originals = [String: CGImage]()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for stage in stages {
        guard let path = current[displayID(stage.screen)] else { continue }
        if let bitmap = originals[path] ?? image(URL(fileURLWithPath: path), size: target) {
            originals[path] = bitmap
            stage.show(bitmap, effect: .fade, seconds: 0, cursor: .zero)
        }
    }
    CATransaction.commit()
}
for stage in stages {
    print("\(stage.screen.localizedName): \(stage.window.frame)")
    if preview { stage.window.makeKeyAndOrderFront(nil) } else { stage.window.orderFrontRegardless() }
}
if preview { app.activate(ignoringOtherApps: true) }
if !preview { later(20) { fail("Animation timed out") } }
later(preview ? 0.8 : 0.15, step)
app.run()
