// Desktop overlay and wipe adapted from Paul Couach's WalBridge (see LICENSE-WalBridge).
import AppKit
import IOSurface
import QuartzCore
import TentureCore

extension NSScreen {
    /// Core Graphics display ID, used as the key of every `Snapshot`.
    var displayID: String {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! NSNumber).stringValue
    }
}

extension Display {
    /// Describe a screen.
    init(_ screen: NSScreen) {
        let frame = screen.frame.size, scale = screen.backingScaleFactor
        self.init(id: screen.displayID, name: screen.localizedName,
                  size: CGSize(width: frame.width * scale, height: frame.height * scale))
    }
}

/// Return the pixel size needed to fill the largest screen.
func pixelSize(_ screens: [NSScreen]) -> CGSize { pixelSize(screens.map(Display.init)) }

/// Return the screen under the pointer.
func screenUnderCursor(_ screens: [NSScreen]) -> NSScreen? {
    screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
}

/// An image that a layer can draw.
protocol LayerImage {
    var width: Int { get }
    var height: Int { get }
}

extension CGImage: LayerImage {}
extension IOSurface: LayerImage {}

extension NSWorkspace {
    /// Set the wallpaper of macOS with the placement of Tenture. macOS has no anchor: it always cuts evenly.
    func setWallpaper(_ path: String, for screen: NSScreen, layout: Layout) throws {
        let scaling: NSImageScaling = layout.scaling == .stretch ? .scaleAxesIndependently : .scaleProportionallyUpOrDown
        try setDesktopImageURL(URL(fileURLWithPath: path), for: screen, options: [
            .imageScaling: NSNumber(value: scaling.rawValue),
            .allowClipping: NSNumber(value: layout.scaling == .fill),
            .fillColor: NSColor(cgColor: layout.background.cgColor) ?? .black,
        ])
    }
}

/// Change layers at once, without the implicit Core Animation effects.
func withoutActions(_ body: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    body()
    CATransaction.commit()
}

/// Add an eased animation to one property of a layer.
private func animate(_ layer: CALayer, _ key: String, from: Any, to: Any, seconds: Double) {
    let motion = CABasicAnimation(keyPath: key)
    motion.fromValue = from
    motion.toValue = to
    motion.duration = seconds
    motion.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    layer.add(motion, forKey: key)
}

/// A window that draws wallpapers on one screen and animates between them.
final class Stage {
    /// Whether the stage covers the desktop, below the Finder icons, or is a regular window.
    enum Kind { case desktop, preview }

    /// Window holding the layers. The caller decides when to show it.
    let window: NSWindow
    /// Screen this stage was created for.
    let screen: NSScreen
    /// Parent of the wallpaper layers, clipped to the window.
    private let root = CALayer()
    /// Layer of the latest wallpaper, or `nil` while the stage is transparent.
    private var current: CALayer?

    /// Whether the stage hides what is behind it.
    var isCovered: Bool { current != nil }

    /// Create a stage without showing its window.
    init(_ screen: NSScreen, kind: Kind) {
        self.screen = screen
        let frame = kind == .preview ? CGRect(x: 0, y: 0, width: 896, height: 504) : screen.frame
        window = NSWindow(contentRect: frame,
                          styleMask: kind == .preview ? [.titled, .closable, .miniaturizable] : .borderless,
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        switch kind {
        case .preview:
            window.center()
            window.title = "Tenture"
        case .desktop:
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

    /// Add a wallpaper on top of the others and make it current.
    private func addLayer(_ image: any LayerImage, _ layout: Layout) -> CALayer {
        let layer = CALayer()
        layer.frame = root.bounds
        layer.contents = image
        if layout.scaling == .fit {
            layer.contentsGravity = .resizeAspect
            layer.backgroundColor = layout.background.cgColor
        } else {
            layer.contentsGravity = .resize
            layer.contentsRect = layout.visiblePart(of: CGSize(width: image.width, height: image.height), in: root.bounds.size)
        }
        root.addSublayer(layer)
        current = layer
        return layer
    }

    /// Show a wallpaper immediately, without animation.
    func show(_ image: any LayerImage, layout: Layout) { _ = addLayer(image, layout) }

    /// Animate every stage to its new wallpaper together.
    ///
    /// - Parameters:
    ///   - stages: Stages to animate.
    ///   - effect: Animation to play. `.grow` starts from the pointer, and `.outer` ends there.
    ///   - seconds: Length of the animation.
    ///   - angle: Direction of `.wipe` and `.wave` in degrees.
    ///   - layout: Placement of the wallpapers.
    ///   - image: Returns the wallpaper of a stage.
    ///   - done: Runs once all stages have finished and their old layers are gone.
    static func transition(_ stages: [Stage], effect: Effect, seconds: Double, angle: Double, layout: Layout,
                           image: (Stage) -> any LayerImage, done: @escaping () -> Void) {
        let covered = stages.compactMap(\.current)
        let cursor = NSEvent.mouseLocation
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock {
            withoutActions {
                covered.forEach { $0.removeFromSuperlayer() }
                stages.forEach { $0.current?.mask = nil }
            }
            done()
        }
        for stage in stages {
            stage.reveal(stage.addLayer(image(stage), layout), effect: effect, seconds: seconds, angle: angle, cursor: cursor)
        }
        CATransaction.commit()
    }

    /// Attach the animation of an effect to a new layer.
    ///
    /// - Parameters:
    ///   - angle: Direction of `.wipe` and `.wave` in degrees.
    ///   - cursor: Pointer location in screen coordinates. `.grow` and `.outer` use the center when it is on another
    ///     screen.
    private func reveal(_ next: CALayer, effect: Effect, seconds: Double, angle: Double, cursor: CGPoint) {
        let bounds = root.bounds
        switch effect {
        case .fade:
            animate(next, "opacity", from: 0, to: 1, seconds: seconds)
        case .slide:
            animate(next, "position.x", from: -bounds.midX, to: bounds.midX, seconds: seconds)
        case .wipe, .wave:
            let sweep = Sweep(across: bounds.size, angle: angle, isWavy: effect == .wave)
            let mask = CAShapeLayer()
            mask.frame = bounds
            mask.path = sweep.path
            next.mask = mask
            let start = CGPoint(x: bounds.midX + sweep.start.width, y: bounds.midY + sweep.start.height)
            animate(mask, "position", from: start, to: mask.position, seconds: seconds)
        case .grow, .outer:
            let local = window.convertPoint(fromScreen: cursor)
            let p = bounds.contains(local) ? local : CGPoint(x: bounds.midX, y: bounds.midY)
            let radius = hypot(max(p.x, bounds.width - p.x), max(p.y, bounds.height - p.y)) + 1
            /// Return a circle around the pointer, or for `.outer` everything around it.
            func shape(_ r: CGFloat) -> CGPath {
                let path = CGMutablePath()
                if effect == .outer { path.addRect(bounds.insetBy(dx: -2 * radius, dy: -2 * radius)) }
                path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                return path
            }
            let (start, end) = effect == .outer ? (radius, 0.1) : (0.1, radius)
            let mask = CAShapeLayer()
            mask.frame = bounds
            mask.fillRule = .evenOdd
            mask.path = shape(end)
            next.mask = mask
            animate(mask, "path", from: shape(start), to: shape(end), seconds: seconds)
        }
    }

    /// Fade the stages out to reveal the real desktop.
    static func fadeOut(_ stages: [Stage], seconds: Double) async {
        await withCheckedContinuation { continuation in
            CATransaction.begin()
            CATransaction.setCompletionBlock { continuation.resume() }
            for stage in stages {
                stage.root.opacity = 0
                animate(stage.root, "opacity", from: 1, to: 0, seconds: seconds)
            }
            CATransaction.commit()
        }
    }
}
