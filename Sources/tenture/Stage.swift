// Desktop overlay and wipe adapted from Paul Couach's WalBridge (see LICENSE-WalBridge).
import AppKit
import QuartzCore
import TentureCore

extension NSScreen {
    var displayID: String {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! NSNumber).stringValue
    }
}

// Pixels needed to fill the largest screen.
func pixelSize(_ screens: [NSScreen]) -> CGSize {
    screens.reduce(CGSize.zero) { size, screen in
        let frame = screen.frame.size, scale = screen.backingScaleFactor
        return CGSize(width: max(size.width, frame.width * scale), height: max(size.height, frame.height * scale))
    }
}

func withoutActions(_ body: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    body()
    CATransaction.commit()
}

private func animate(_ layer: CALayer, _ key: String, from: Any, to: Any, seconds: Double) {
    let motion = CABasicAnimation(keyPath: key)
    motion.fromValue = from
    motion.toValue = to
    motion.duration = seconds
    motion.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    layer.add(motion, forKey: key)
}

final class Stage {
    enum Kind { case desktop, preview }

    let window: NSWindow
    let screen: NSScreen
    private let root = CALayer()
    private var current: CALayer?

    var isCovered: Bool { current != nil }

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

    // contents is a CGImage or an IOSurface, as CALayer.contents accepts.
    private func addLayer(_ contents: Any) -> CALayer {
        let layer = CALayer()
        layer.frame = root.bounds
        layer.contents = contents
        layer.contentsGravity = .resizeAspectFill
        root.addSublayer(layer)
        current = layer
        return layer
    }

    func show(_ contents: Any) { _ = addLayer(contents) }

    // Animate every stage together. done runs once all of them have finished.
    static func transition(_ stages: [Stage], effect: Effect, seconds: Double,
                           contents: (Stage) -> Any, done: @escaping () -> Void) {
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
            stage.reveal(stage.addLayer(contents(stage)), effect: effect, seconds: seconds, cursor: cursor)
        }
        CATransaction.commit()
    }

    private func reveal(_ next: CALayer, effect: Effect, seconds: Double, cursor: CGPoint) {
        let bounds = root.bounds
        switch effect {
        case .fade:
            animate(next, "opacity", from: 0, to: 1, seconds: seconds)
        case .slide:
            animate(next, "position.x", from: -bounds.midX, to: bounds.midX, seconds: seconds)
        case .wipe:
            let mask = CALayer()
            mask.backgroundColor = CGColor.white
            mask.frame = bounds
            next.mask = mask
            animate(mask, "position.x", from: -bounds.midX, to: bounds.midX, seconds: seconds)
        case .grow:
            let local = window.convertPoint(fromScreen: cursor)
            let p = bounds.contains(local) ? local : CGPoint(x: bounds.midX, y: bounds.midY)
            let radius = hypot(max(p.x, bounds.width - p.x), max(p.y, bounds.height - p.y)) + 1
            func circle(_ r: CGFloat) -> CGPath {
                CGPath(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r), transform: nil)
            }
            let mask = CAShapeLayer()
            mask.frame = bounds
            mask.path = circle(radius)
            next.mask = mask
            animate(mask, "path", from: circle(0.1), to: circle(radius), seconds: seconds)
        }
    }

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
