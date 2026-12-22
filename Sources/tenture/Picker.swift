import AppKit
import Observation
import SwiftUI
import TentureCore

/// State shared by the panel, its keyboard handling and its views.
///
/// It also holds what `@State` would: that macro needs Xcode, and the Command Line Tools must be enough.
@Observable
private final class PickerModel {
    /// Images, search and selection.
    var gallery: Gallery
    /// Thumbnails loaded so far, by wallpaper.
    private(set) var images = [Wallpaper.ID: CGImage]()
    /// Source of the images shown in the grid.
    @ObservationIgnored private let thumbnails: Thumbnails
    /// Closes the panel with the chosen file, or `nil` to cancel.
    @ObservationIgnored let finish: (URL?) -> Void

    init(_ gallery: Gallery, thumbnails: Thumbnails, finish: @escaping (URL?) -> Void) {
        self.gallery = gallery
        self.thumbnails = thumbnails
        self.finish = finish
    }

    /// Load the thumbnail of a wallpaper that became visible.
    func load(_ wallpaper: Wallpaper) async {
        guard images[wallpaper.id] == nil else { return }
        images[wallpaper.id] = await thumbnails.image(for: wallpaper.file)
    }

    /// Handle a key of the grid. Returns `false` for the keys that belong to the search field.
    func handle(_ event: NSEvent) -> Bool {
        switch event.specialKey {
        case .leftArrow: gallery.move(.left)
        case .rightArrow: gallery.move(.right)
        case .upArrow: gallery.move(.up)
        case .downArrow: gallery.move(.down)
        case .carriageReturn, .enter:
            if let selection = gallery.selection { finish(selection.file) }
        default:
            guard event.charactersIgnoringModifiers == "\u{1b}" else { return false }
            finish(nil)
        }
        return true
    }
}

/// Sizes of the picker, in points.
private enum Layout {
    static let columns = 4
    static let cell = CGSize(width: 236, height: 148)
    static let spacing: CGFloat = 16
    static let margin: CGFloat = 24
    static let panel = CGSize(width: 1040, height: 700)
}

/// One image of the grid, with its name.
private struct Cell: View {
    let wallpaper: Wallpaper
    let isSelected: Bool
    /// Thumbnail, or `nil` while it loads.
    let image: CGImage?

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Rectangle().fill(.quaternary)
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                }
            }
            .frame(width: Layout.cell.width, height: Layout.cell.height)
            .clipShape(.rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 3)
                    .padding(-5)
            }
            Text(wallpaper.name)
                .font(.callout)
                .foregroundStyle(isSelected ? .primary : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(width: Layout.cell.width)
        // Rows are spaced here, so that scrolling to a cell keeps its outline visible.
        .padding(.vertical, Layout.spacing / 2)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(wallpaper.name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Content of the panel: search field, grid and details of the selection.
private struct PickerView: View {
    @Bindable var model: PickerModel
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search by name or folder", text: $model.gallery.query)
                    .textFieldStyle(.plain)
                    .focused($isSearching)
            }
            .font(.title2)
            .padding(.horizontal, Layout.margin)
            .padding(.vertical, 18)
            Divider()
            grid
            Divider()
            footer
        }
        .frame(width: Layout.panel.width, height: Layout.panel.height)
        .background(.regularMaterial)
        .clipShape(.rect(cornerRadius: 20))
        .onAppear { isSearching = true }
    }

    private var grid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(Layout.cell.width), spacing: Layout.spacing),
                                         count: Layout.columns), spacing: 0) {
                    ForEach(model.gallery.visible) { wallpaper in
                        Cell(wallpaper: wallpaper, isSelected: wallpaper == model.gallery.selection,
                             image: model.images[wallpaper.id])
                            .task { await model.load(wallpaper) }
                            .onTapGesture { model.finish(wallpaper.file) }
                    }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.vertical, Layout.margin - Layout.spacing / 2)
            }
            // An always-visible scroll bar would push the grid off center.
            .scrollIndicators(.never)
            .overlay {
                if model.gallery.visible.isEmpty { Text("No wallpaper found").foregroundStyle(.secondary) }
            }
            // Unwrap the ID first: an optional one compiles but never matches a cell.
            .onAppear {
                if let id = model.gallery.selection?.id { proxy.scrollTo(id, anchor: .center) }
            }
            .onChange(of: model.gallery.selection) { _, selection in
                guard let id = selection?.id else { return }
                withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id) }
            }
        }
    }

    private var footer: some View {
        HStack {
            if let selection = model.gallery.selection {
                Text(selection.folder.isEmpty ? selection.name : "\(selection.folder) / \(selection.name)")
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text("\(model.gallery.visible.count) of \(model.gallery.total)   ·   ↩ Apply   ·   esc Close")
                .monospacedDigit()
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Layout.margin)
        .padding(.vertical, 12)
    }
}

/// Borderless panel that takes the keyboard without activating the process.
///
/// The app in front stays active, so it gets the keyboard back when the panel closes.
private final class PickerPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(on screen: NSScreen) {
        let area = screen.visibleFrame
        let origin = CGPoint(x: area.midX - Layout.panel.width / 2, y: area.midY - Layout.panel.height / 2)
        super.init(contentRect: CGRect(origin: origin, size: Layout.panel),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .modalPanel
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }
}

/// Show the library in a panel and wait for a choice.
///
/// The panel opens on the screen of the pointer. Clicking elsewhere cancels it.
///
/// - Parameters:
///   - wallpapers: Images to show.
///   - current: Path of the wallpaper on each display.
///   - target: ID of the display to change. `nil` stands for the one of the panel.
/// - Returns: The chosen file, or `nil` when the panel is cancelled.
func pickWallpaper(_ wallpapers: [Wallpaper], current: Snapshot, target: String?) throws -> URL? {
    let screens = try connectedScreens()
    let screen = screenUnderCursor(screens) ?? screens[0]
    let panel = PickerPanel(on: screen)
    var choice: URL?
    let model = PickerModel(
        Gallery(wallpapers, selected: current[target ?? screen.displayID], columns: Layout.columns),
        // One size for all screens, so that they share the cache.
        thumbnails: Thumbnails(directory: Files.thumbnails,
                               size: CGSize(width: Layout.cell.width * 2, height: Layout.cell.height * 2))
    ) { file in
        choice = file
        NSApplication.shared.stopModal()
    }
    panel.contentView = NSHostingView(rootView: PickerView(model: model))

    let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { model.handle($0) ? nil : $0 }
    let focus = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel,
                                                       queue: .main) { _ in
        MainActor.assumeIsolated { model.finish(nil) }
    }
    panel.makeKeyAndOrderFront(nil)
    NSApplication.shared.runModal(for: panel)
    // Stop observing first: closing the panel also takes the keyboard away from it.
    NotificationCenter.default.removeObserver(focus)
    if let keys { NSEvent.removeMonitor(keys) }
    panel.orderOut(nil)
    return choice
}
