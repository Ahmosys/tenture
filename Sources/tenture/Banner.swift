import AppKit

/// Message at the top of the screen about a mistake in the settings. It never takes the keyboard.
final class Banner {
    private var panel: NSPanel?
    /// Shape of the panel. A corner radius would leave the corners of the blurred background visible.
    private static let roundedMask: NSImage = {
        let radius = 14.0, side = 2 * radius + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { area in
            NSBezierPath(roundedRect: area, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        return image
    }()

    /// Show a message, replacing the current one.
    func show(_ reason: String) {
        hide()
        guard let screen = screenUnderCursor(NSScreen.screens) else { return }

        let title = NSTextField(labelWithString: "Tenture: mistake in config.json")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        let message = NSTextField(wrappingLabelWithString: reason)
        message.isSelectable = false
        message.maximumNumberOfLines = 4
        message.preferredMaxLayoutWidth = 380
        let note = NSTextField(labelWithString: "The last valid settings still apply.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        let text = NSStackView(views: [title, message, note])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 3

        let icon = NSImageView(image: NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Warning")!)
        icon.contentTintColor = .systemOrange
        icon.symbolConfiguration = .init(pointSize: 22, weight: .regular)
        let open = NSButton(title: "Open", target: self, action: #selector(openSettings))
        let close = NSButton(title: "Hide", target: self, action: #selector(dismiss))
        let buttons = NSStackView(views: [open, close])
        buttons.orientation = .vertical
        let row = NSStackView(views: [icon, text, buttons])
        row.spacing = 14
        row.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.maskImage = Self.roundedMask
        row.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: background.topAnchor), row.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: background.trailingAnchor),
        ])

        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = background
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let size = background.fittingSize, area = screen.visibleFrame
        panel.setFrame(NSRect(x: area.midX - size.width / 2, y: area.maxY - size.height - 12, width: size.width, height: size.height),
                       display: true)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    /// Remove the message.
    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    /// Hide the message until the next mistake.
    @objc private func dismiss() { hide() }

    /// Open the settings in the default editor.
    @objc private func openSettings() { NSWorkspace.shared.open(Files.config) }
}
