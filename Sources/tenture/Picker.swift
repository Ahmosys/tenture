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
    var gallery: Gallery {
        didSet {
            guard gallery.selection != oldValue.selection else { return }
            // Nothing to prepare for the wallpaper that is already there.
            decoder?.select(gallery.selection?.id == current ? nil : gallery.selection?.id)
        }
    }
    /// Size of the panel and of its grid.
    let size: PickerSize
    /// ID of the wallpaper already on the display, marked in the grid.
    let current: Wallpaper.ID?
    /// Folder menu, or `nil` while it is closed.
    var menu: FolderMenu?
    /// Action menu, or `nil` while it is closed.
    var actions: ActionMenu?
    /// Whether the pointer is over the button of the action menu.
    var isOverActions = false
    /// Whether the pointer is over the folder button.
    var isOverFolders = false
    /// Whether the controls are made of Liquid Glass.
    let isGlass: Bool
    /// Whether Esc clears the search before it closes.
    private let escClearsSearch: Bool
    /// Whether Esc would clear the search that has the keyboard, rather than close.
    var escClears: Bool { escClearsSearch && !(menu?.query ?? gallery.query).isEmpty }
    /// Whether there are folders to choose from.
    var hasFolders: Bool { gallery.folders.count > 1 }
    /// What to say when no image matches the search.
    var emptyMessage: String {
        "No results for “\(gallery.query)”" + (gallery.folder.map { " in “\($0)”" } ?? "")
    }
    /// Color of the less important text. On the panel, `secondary` has less contrast than the 4.5:1 Apple asks for.
    let secondaryColor = Color.primary.opacity(0.75)
    /// Thumbnails loaded so far, by wallpaper.
    private(set) var images = [Wallpaper.ID: CGImage]()
    /// Wallpapers whose file cannot be read.
    private(set) var unreadable = Set<Wallpaper.ID>()
    /// Position of the pointer when the picker opened, a key was pressed or a folder was chosen. `nil` once it has moved.
    ///
    /// Images and folders can come under a still pointer, as their list scrolls or changes. They must not take the selection.
    @ObservationIgnored private var stillPointer: CGPoint? = NSEvent.mouseLocation
    /// Image under the pointer, even when another one is selected.
    @ObservationIgnored private var hovered: Wallpaper?
    /// Whether the selection follows the pointer rather than the keyboard.
    var isPointing: Bool { stillPointer == nil }
    /// Scroll view of the grid, whose scroll bar shows when the pointer moves.
    @ObservationIgnored weak var scrollView: NSScrollView?
    /// Source of the images shown in the grid.
    @ObservationIgnored private let thumbnails: Thumbnails
    /// Decodes the selected image in advance. `nil` in native mode, which does not use its pixels.
    @ObservationIgnored private let decoder: EarlyDecoder?
    /// Closes the panel with the chosen file, or `nil` to cancel.
    @ObservationIgnored let finish: (URL?) -> Void

    init(_ gallery: Gallery, current: Wallpaper.ID?, size: PickerSize, isGlass: Bool, escClearsSearch: Bool,
         thumbnails: Thumbnails, decoder: EarlyDecoder?, finish: @escaping (URL?) -> Void) {
        self.gallery = gallery
        self.current = current
        self.size = size
        self.isGlass = isGlass
        self.escClearsSearch = escClearsSearch
        self.thumbnails = thumbnails
        self.decoder = decoder
        self.finish = finish
        // The first image is selected when the current one is not in the library.
        if let selection = gallery.selection, selection.id != current { decoder?.select(selection.id) }
    }

    /// Load the thumbnail of a wallpaper that became visible.
    func load(_ wallpaper: Wallpaper) async {
        guard images[wallpaper.id] == nil else { return }
        let start = ContinuousClock.now
        let image = await thumbnails.image(for: wallpaper.file)
        // Loading also gives nothing when the image left the screen before the end.
        if image == nil, Task.isCancelled { return }
        // Fade in only what people saw missing: the others would flicker as the grid scrolls.
        let isLate = ContinuousClock.now - start > .milliseconds(100)
        withAnimation(isLate ? .easeOut(duration: 0.15) : nil) { images[wallpaper.id] = image }
        if image == nil { unreadable.insert(wallpaper.id) }
    }

    /// Open the folder menu, or close it without a choice.
    func toggleMenu() {
        actions = nil
        menu = menu == nil && hasFolders ? FolderMenu(gallery.folders, selected: gallery.folder) : nil
    }

    /// Open the action menu, or close it without a choice.
    func toggleActions() {
        stillPointer = NSEvent.mouseLocation
        menu = nil
        actions = actions == nil ? ActionMenu(hasSelection: gallery.selection != nil) : nil
    }

    /// Close the action menu and do one of its actions.
    func perform(_ action: PickerAction) {
        actions = nil
        switch action {
        case .apply: if let selection = gallery.selection { finish(selection.file) }
        case .showInFinder: if let selection = gallery.selection { showInFinder(selection) }
        case .random: selectRandom()
        case .settings: openSettings()
        case .close: finish(nil)
        }
    }

    /// Show the images of a folder and close the menu.
    func choose(_ choice: FolderChoice) {
        stillPointer = NSEvent.mouseLocation
        gallery.folder = choice.folder
        menu = nil
    }

    /// Show the scroll bar of the grid for a moment, above the images.
    ///
    /// SwiftUI can remove the bar again when it updates the grid, so add it each time.
    func showScroller() {
        guard let scrollView else { return }
        if scrollView.scrollerStyle != .overlay { scrollView.scrollerStyle = .overlay }
        if !scrollView.hasVerticalScroller { scrollView.hasVerticalScroller = true }
        scrollView.flashScrollers()
    }

    /// Move the selection with the keyboard, and scroll to it.
    private func move(_ direction: Gallery.Direction, rows: Int = 1) {
        gallery.move(direction, rows: rows)
        scrollToSelection()
    }

    /// Scroll just enough to show the whole selected image.
    ///
    /// SwiftUI can lose a `scrollTo` made during the animation of the previous one, as when a key repeats. The
    /// rows all have the same height, so scroll the view of AppKit instead.
    private func scrollToSelection() {
        guard let scrollView, let index = gallery.visible.firstIndex(where: { $0 == gallery.selection }) else { return }
        let top = Layout.gridPadding + CGFloat(index / gallery.columns) * Layout.row
        let bounds = scrollView.contentView.bounds, insets = scrollView.contentInsets
        // Even when the image is visible now, an animation in progress could take it away.
        scroll(to: PickerSize.offset(showing: top...(top + Layout.row), from: bounds.minY, height: bounds.height,
                                     top: insets.top, bottom: insets.bottom),
               duration: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.12)
    }

    /// Stop the grid where it is, before SwiftUI scrolls it.
    func stopScrolling() {
        if let scrollView { scroll(to: scrollView.contentView.bounds.minY, duration: 0) }
    }

    /// Scroll the grid. It replaces the animation in progress, if any.
    private func scroll(to offset: CGFloat, duration: TimeInterval) {
        guard let scrollView else { return }
        let clip = scrollView.contentView
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            clip.animator().setBoundsOrigin(CGPoint(x: clip.bounds.minX, y: offset))
        }
        scrollView.reflectScrolledClipView(clip)
    }

    /// Search for the text of the field, after an undo that SwiftUI does not see.
    func search(_ text: String) {
        if menu == nil { gallery.query = text } else { menu?.query = text }
    }

    /// Show a wallpaper in the Finder and close the picker.
    func showInFinder(_ wallpaper: Wallpaper) {
        NSWorkspace.shared.activateFileViewerSelecting([wallpaper.file])
        finish(nil)
    }

    /// Select another image at random, and scroll to it.
    func selectRandom() {
        stillPointer = NSEvent.mouseLocation
        gallery.selectRandom()
        scrollToSelection()
    }

    /// Open the settings in an editor and close the picker.
    func openSettings() {
        if NSWorkspace.shared.openSettings() { finish(nil) } else { NSSound.beep() }
    }

    /// Do what Esc does in the grid.
    func clearOrClose() {
        if escClears { clearSearch() } else { finish(nil) }
    }

    /// Show all the images of the folder again.
    func clearSearch() {
        stillPointer = NSEvent.mouseLocation
        gallery.query = ""
    }

    /// Search the whole library instead of one folder.
    func searchAllFolders() {
        stillPointer = NSEvent.mouseLocation
        gallery.folder = nil
    }

    /// Select the image under the pointer.
    func hover(_ wallpaper: Wallpaper) {
        hovered = wallpaper
        // The grid still sees the pointer through the menus.
        guard menu == nil, actions == nil, pointerHasMoved(), wallpaper != gallery.selection else { return }
        gallery.select(wallpaper)
    }

    /// Tell whether a point of the panel is on the header or the footer, with faded images below it.
    func isOnBar(_ point: CGPoint) -> Bool {
        isGlass && (point.y < Layout.header || point.y > size.panel.height - Layout.glassFooter)
    }

    /// Forget an image that the pointer has left.
    func leave(_ wallpaper: Wallpaper) {
        if hovered == wallpaper { hovered = nil }
    }

    /// Open the action menu for the image under the pointer. Returns `false` when the click is not for it.
    ///
    /// The menus of SwiftUI open in this panel but do nothing: macOS ignores their actions while a window is modal.
    func handleClick(_ event: NSEvent) -> Bool {
        let isSecondary = event.type == .rightMouseDown || event.modifierFlags.contains(.control)
        guard isSecondary, menu == nil, actions == nil, let hovered else { return false }
        gallery.select(hovered)
        // It can be partly hidden.
        scrollToSelection()
        toggleActions()
        return true
    }

    /// Select the folder under the pointer.
    func hover(_ choice: FolderChoice) {
        guard pointerHasMoved(), choice != menu?.selection else { return }
        menu?.select(choice)
    }

    /// Select the action under the pointer.
    func hover(_ action: PickerAction) {
        guard pointerHasMoved(), action != actions?.selection else { return }
        actions?.select(action)
    }

    /// Tell whether the pointer has the selection, and give it if it just moved.
    private func pointerHasMoved() -> Bool {
        if stillPointer != NSEvent.mouseLocation { stillPointer = nil }
        return isPointing
    }

    /// Handle a key. Returns `false` for the keys that belong to the search field.
    func handle(_ event: NSEvent) -> Bool {
        stillPointer = NSEvent.mouseLocation
        // While an input method composes text, such as Japanese, every key is for it: Return accepts the text.
        if let field = event.window?.firstResponder as? NSTextView, field.hasMarkedText() { return false }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if modifiers == .command, handleCommand(event) { return true }
        // With a modifier, the other arrows move the cursor in the text or select it.
        let arrows: [NSEvent.SpecialKey] = [.leftArrow, .rightArrow, .upArrow, .downArrow]
        if !modifiers.isEmpty, let key = event.specialKey, arrows.contains(key) { return false }
        if actions != nil { return handleInActions(event) }
        return menu == nil ? handleInGrid(event) : handleInMenu(event)
    }

    /// Handle a key pressed with Command. Returns `false` for those that have no special meaning.
    private func handleCommand(_ event: NSEvent) -> Bool {
        switch event.specialKey {
        case .upArrow where actions != nil: actions?.move(by: -PickerAction.allCases.count)
        case .downArrow where actions != nil: actions?.move(by: PickerAction.allCases.count)
        case .upArrow: if menu == nil { move(.first) } else { menu?.move(by: -gallery.folders.count) }
        case .downArrow: if menu == nil { move(.last) } else { menu?.move(by: gallery.folders.count) }
        case .carriageReturn, .enter:
            guard menu == nil, let selection = gallery.selection else { return false }
            showInFinder(selection)
        default:
            // Ask for the key with Command: some layouts only have Latin letters there.
            switch event.characters(byApplyingModifiers: .command)?.lowercased() {
            case "p": toggleMenu()
            case "k": toggleActions()
            case "r": if menu == nil { perform(.random) }
            case "w": finish(nil)
            case ",": openSettings()
            default: return false
            }
        }
        return true
    }

    /// Handle a key while the action menu is open. The search must not change behind it, so no key is left to it.
    private func handleInActions(_ event: NSEvent) -> Bool {
        switch event.specialKey {
        case .upArrow: actions?.move(by: -1)
        case .downArrow: actions?.move(by: 1)
        case .carriageReturn, .enter: if let action = actions?.selection { perform(action) }
        default: if event.charactersIgnoringModifiers == "\u{1b}" { actions = nil }
        }
        return true
    }

    private func handleInMenu(_ event: NSEvent) -> Bool {
        switch event.specialKey {
        case .upArrow: menu?.move(by: -1)
        case .downArrow: menu?.move(by: 1)
        case .pageUp: menu?.move(by: -Int(Layout.menuRows))
        case .pageDown: menu?.move(by: Int(Layout.menuRows))
        case .carriageReturn, .enter:
            if let selection = menu?.selection { choose(selection) }
        default:
            guard event.charactersIgnoringModifiers == "\u{1b}" else { return false }
            if escClears { menu?.query = "" } else { menu = nil }
        }
        return true
    }

    private func handleInGrid(_ event: NSEvent) -> Bool {
        switch event.specialKey {
        case .leftArrow: move(.left)
        case .rightArrow: move(.right)
        case .upArrow: move(.up)
        case .downArrow: move(.down)
        case .pageUp: move(.up, rows: size.rows)
        case .pageDown: move(.down, rows: size.rows)
        case .carriageReturn, .enter:
            if let selection = gallery.selection {
                finish(selection.file)
            } else if gallery.isFoundElsewhere {
                searchAllFolders()
            }
        default:
            guard event.charactersIgnoringModifiers == "\u{1b}" else { return false }
            clearOrClose()
        }
        return true
    }
}

/// Sizes of the picker, in points.
private enum Layout {
    static let cell = CGSize(width: 236, height: 148)
    static let spacing: CGFloat = 16
    static let margin: CGFloat = 24
    /// Height of the name below an image, with the space between them.
    static let name: CGFloat = 21
    /// Height of a row of the grid, with the space around it.
    static let row = cell.height + name + spacing
    /// Space above and below the rows of the grid.
    static let gridPadding = margin - spacing / 2
    /// Panel on a screen that is large enough.
    static let panel = CGSize(width: 1040, height: 700)
    /// Smallest space between the panel and the edges of the screen.
    static let screenMargin: CGFloat = 16
    static let header: CGFloat = 60
    /// Height of the footer, with the line above it.
    static let footer: CGFloat = 41
    /// Height of the footer over the images, the same as the header.
    static let glassFooter: CGFloat = 60
    /// Height of the glass controls.
    static let control: CGFloat = 38
    static let menuWidth: CGFloat = 280
    static let menuRow: CGFloat = 32
    static let menuPadding: CGFloat = 6
    /// Most rows of the folder menu shown at once. The half row tells that the list goes on.
    static let menuRows = 10.5
    /// Height of the search of the folder menu, with the line below it.
    static let menuSearch: CGFloat = 38

    /// Size of the picker on a screen.
    @MainActor
    static func size(on screen: NSScreen) -> PickerSize {
        PickerSize(fitting: screen.visibleFrame.insetBy(dx: screenMargin, dy: screenMargin).size, largest: panel,
                   cell: CGSize(width: cell.width, height: cell.height + name),
                   spacing: spacing, margin: margin, bars: header + footer)
    }
}

/// Make VoiceOver say what the keyboard selected. Its own cursor stays in the search field.
@MainActor
private func announce(_ text: String) {
    guard let window = NSApplication.shared.keyWindow else { return }
    NSAccessibility.post(element: window, notification: .announcementRequested,
                         userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
}

/// Liquid Glass, kept for what floats above the images. Apple advises against it for backgrounds, so the panel has none.
extension View {
    /// Draw a control of the header on a glass capsule, or leave it as it is.
    @ViewBuilder
    fileprivate func glassControl(_ isGlass: Bool) -> some View {
        if #available(macOS 26, *), isGlass {
            padding(.horizontal, 14).frame(height: Layout.control).glassEffect(.regular.interactive(), in: .capsule)
        } else {
            self
        }
    }

    /// Draw the folder menu on glass, like the popovers of the system, or on a blurred background.
    @ViewBuilder
    fileprivate func menuSurface(_ isGlass: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        if #available(macOS 26, *), isGlass {
            clipShape(shape).glassEffect(.regular, in: shape)
        } else {
            background(.thickMaterial)
                .clipShape(shape)
                .overlay { shape.strokeBorder(.separator) }
                .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
        }
    }

    /// Draw a row of a menu.
    fileprivate func menuRow(isSelected: Bool) -> some View {
        padding(.horizontal, 8)
            .frame(height: Layout.menuRow)
            .background(isSelected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
            .contentShape(.rect)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// Keep the clicks around the controls of a bar from reaching the images below it.
    private func blocksClicks() -> some View {
        background { Color.clear.contentShape(.rect).onTapGesture {}.accessibilityHidden(true) }
    }

    /// Put the header above the grid and the footer below it. With glass, the images scroll below both.
    ///
    /// They fade there to keep the text readable. The scroll edge effect of the system does nothing in this panel.
    @ViewBuilder
    fileprivate func bars(_ isGlass: Bool, header: some View, footer: some View) -> some View {
        if #available(macOS 26, *), isGlass {
            mask {
                VStack(spacing: 0) {
                    LinearGradient(stops: [.init(color: .black.opacity(0.1), location: 0),
                                           .init(color: .black.opacity(0.3), location: 0.8),
                                           .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: Layout.header)
                    Color.black
                    // Stronger than at the top: most of the footer is text without glass behind it.
                    LinearGradient(stops: [.init(color: .black, location: 0),
                                           .init(color: .black.opacity(0.05), location: 0.35),
                                           .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: Layout.glassFooter)
                }
                .ignoresSafeArea()
            }
            .safeAreaInset(edge: .top, spacing: 0) { GlassEffectContainer { header.blocksClicks() } }
            .safeAreaInset(edge: .bottom, spacing: 0) { GlassEffectContainer { footer.blocksClicks() } }
        } else {
            VStack(spacing: 0) {
                header
                Divider()
                self
                Divider()
                footer
            }
        }
    }
}

/// Makes a menu grow from its button and fade in, then go away faster.
///
/// With Reduce Motion, it only fades.
private struct MenuTransition: SwiftUI.Transition {
    /// Corner of the menu next to its button.
    let anchor: UnitPoint
    let reduceMotion: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.94, anchor: anchor)
            .opacity(phase.isIdentity ? 1 : 0)
            // A menu that is closing must not take a second click.
            .allowsHitTesting(phase.isIdentity)
            .animation(.easeOut(duration: phase == .didDisappear ? 0.1 : 0.15), value: phase)
    }
}

/// Finds the scroll view it is in, since SwiftUI cannot show a scroll bar on demand.
private struct ScrollViewFinder: NSViewRepresentable {
    let model: PickerModel

    final class Finder: NSView {
        weak var model: PickerModel?
        override func viewDidMoveToWindow() { model?.scrollView = enclosingScrollView }
    }

    func makeNSView(context: Context) -> Finder {
        let view = Finder()
        view.model = model
        return view
    }

    func updateNSView(_ view: Finder, context: Context) {}
}

/// Background of a button without glass, stronger under the pointer or while its menu is open.
private struct ButtonBackground: View {
    let isActive: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 8).fill(.quaternary)
            .overlay { RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(isActive ? 0.08 : 0)) }
    }
}

/// One image of the grid, with its name.
private struct Cell: View {
    let wallpaper: Wallpaper
    let isSelected: Bool
    /// Whether it is already the wallpaper of the display.
    let isCurrent: Bool
    /// Color of the name when the image is not selected.
    let nameColor: Color
    /// Thumbnail, or `nil` while it loads.
    let image: CGImage?
    /// Whether the file cannot be read.
    let isUnreadable: Bool
    /// What VoiceOver says after the name.
    private var status: String {
        [isCurrent ? "Current wallpaper" : nil, isUnreadable ? "Cannot be read" : nil].compactMap(\.self)
            .joined(separator: ", ")
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Rectangle().fill(.quaternary)
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else if isUnreadable {
                    VStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle").font(.title2)
                        Text("Cannot be read").font(.callout)
                    }
                    .foregroundStyle(nameColor)
                }
            }
            .frame(width: Layout.cell.width, height: Layout.cell.height)
            .overlay(alignment: .bottomTrailing) {
                if isCurrent {
                    // White on black stays readable on any image.
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.6))
                        .font(.title3)
                        .padding(7)
                }
            }
            .clipShape(.rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 3)
                    .padding(-5)
            }
            Text(wallpaper.name)
                .font(.callout)
                .foregroundStyle(isSelected ? .primary : nameColor)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(width: Layout.cell.width)
        // Rows are spaced here, so that scrolling to a cell keeps its outline visible.
        .padding(.vertical, Layout.spacing / 2)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(wallpaper.name)
        .accessibilityValue(status)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// List of folders below the button that opens it.
private struct FolderMenuView: View {
    let model: PickerModel
    let menu: FolderMenu

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search folders", text: Binding { menu.query } set: { model.menu?.query = $0 })
                .textFieldStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            Divider()
            if menu.visible.isEmpty {
                Text("No folder found").foregroundStyle(model.secondaryColor).padding(12)
            } else {
                list
            }
        }
        .font(.body)
        .frame(width: Layout.menuWidth)
        .onChange(of: menu.selection) { _, selection in
            guard !model.isPointing else { return }
            announce(selection.map { $0.folder ?? "All folders" } ?? "No folder found")
        }
        .menuSurface(model.isGlass)
        // VoiceOver must not reach the images below the menu.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    /// Height of the list: that of its rows, up to a limit or to the bottom of a small panel.
    private var listHeight: CGFloat {
        min(CGFloat(menu.visible.count) * Layout.menuRow + 2 * Layout.menuPadding,
            Layout.menuRows * Layout.menuRow + Layout.menuPadding,
            model.size.panel.height - Layout.header - Layout.menuSearch - Layout.margin)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(menu.visible) { choice in
                        row(choice)
                            .onContinuousHover { if case .active = $0 { model.hover(choice) } }
                            .onTapGesture { model.choose(choice) }
                            // VoiceOver cannot press a tap gesture.
                            .accessibilityAction { model.choose(choice) }
                    }
                }
                .padding(Layout.menuPadding)
            }
            .frame(height: listHeight)
            .onAppear {
                if let id = menu.selection?.id { proxy.scrollTo(id, anchor: .center) }
            }
            .onChange(of: menu.selection) { _, selection in
                if !model.isPointing, let id = selection?.id { proxy.scrollTo(id) }
            }
        }
    }

    private func row(_ choice: FolderChoice) -> some View {
        HStack {
            Text(choice.folder ?? "All folders").lineLimit(1).truncationMode(.middle)
            Spacer()
            if choice.folder == model.gallery.folder { Image(systemName: "checkmark").font(.caption) }
            Text("\(choice.count)").monospacedDigit().foregroundStyle(model.secondaryColor)
        }
        .menuRow(isSelected: choice == menu.selection)
        .accessibilityElement(children: .combine)
    }
}

/// List of actions above the button that opens it.
private struct ActionMenuView: View {
    let model: PickerModel
    let menu: ActionMenu

    var body: some View {
        VStack(spacing: 0) {
            ForEach(menu.actions) { action in
                if menu.hasLineAbove(action) { Divider().padding(.horizontal, 8).padding(.vertical, 5) }
                HStack {
                    // One width for all, so that the titles line up.
                    Image(systemName: action.symbol).frame(width: 20)
                    Text(action.title)
                    Spacer()
                    Text(action.keys).foregroundStyle(model.secondaryColor)
                }
                .menuRow(isSelected: action == menu.selection)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(action.title)
                .onContinuousHover { if case .active = $0 { model.hover(action) } }
                .onTapGesture { model.perform(action) }
                // VoiceOver cannot press a tap gesture.
                .accessibilityAction { model.perform(action) }
            }
        }
        .padding(Layout.menuPadding)
        .font(.body)
        .frame(width: Layout.menuWidth)
        .onAppear { announce(menu.selection.title) }
        .onChange(of: menu.selection) { _, selection in
            if !model.isPointing { announce(selection.title) }
        }
        .menuSurface(model.isGlass)
        // VoiceOver must not reach the images below the menu.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// Content of the panel: search field, grid and details of the selection.
private struct PickerView: View {
    @Bindable var model: PickerModel
    @FocusState private var focus: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The two text fields, of which one has the keyboard.
    private enum Field { case search, folders }

    var body: some View {
        grid.bars(model.isGlass, header: header, footer: footer)
            .frame(width: model.size.panel.width, height: model.size.panel.height)
        .background(.regularMaterial)
        .overlay {
            // A click outside the menus only closes them.
            if model.menu != nil || model.actions != nil {
                Color.clear.contentShape(.rect)
                    .onTapGesture { (model.menu, model.actions) = (nil, nil) }
                    .transition(.identity)
            }
        }
        .overlay(alignment: .topTrailing) {
            // The stack stays when the menu closes: the menu moves inside it, from its own corner.
            ZStack {
                if let menu = model.menu {
                    FolderMenuView(model: model, menu: menu)
                        .focused($focus, equals: .folders)
                        .onAppear { focus = .folders }
                        .transition(MenuTransition(anchor: .topTrailing, reduceMotion: reduceMotion))
                }
            }
            .padding(.top, model.isGlass ? Layout.header : Layout.header - 6)
            .padding(.trailing, Layout.margin)
        }
        .overlay(alignment: .bottomTrailing) {
            ZStack {
                if let menu = model.actions {
                    ActionMenuView(model: model, menu: menu)
                        .transition(MenuTransition(anchor: .bottomTrailing, reduceMotion: reduceMotion))
                }
            }
            .padding(.bottom, model.isGlass ? Layout.glassFooter : Layout.footer + 6)
            .padding(.trailing, Layout.margin)
        }
        .clipShape(.rect(cornerRadius: 20))
        .onAppear { focus = .search }
        .onChange(of: model.menu == nil) { _, isClosed in
            // A menu that opens again before it is gone does not appear a second time.
            focus = isClosed ? .search : .folders
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(model.secondaryColor)
                TextField("Search by name or folder", text: $model.gallery.query)
                    .textFieldStyle(.plain)
                    .focused($focus, equals: .search)
                if !model.gallery.query.isEmpty {
                    Button { model.clearSearch() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.body)
                            .foregroundStyle(model.secondaryColor)
                            .frame(width: 24, height: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .glassControl(model.isGlass)
            if model.hasFolders { folderButton }
        }
        .font(.title2)
        .padding(.horizontal, Layout.margin)
        .frame(height: Layout.header)
    }

    private var folderButton: some View {
        let isActive = model.isOverFolders || model.menu != nil
        let detailColor = isActive ? .primary : model.secondaryColor
        return Button { model.toggleMenu() } label: {
            HStack(spacing: 8) {
                Image(systemName: "folder")
                Text(model.gallery.folder ?? "All folders").lineLimit(1).truncationMode(.middle)
                Text("⌘P").foregroundStyle(detailColor)
                Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(detailColor)
            }
            .font(.callout)
            .padding(.horizontal, model.isGlass ? 0 : 10)
            .padding(.vertical, 6)
            .background {
                // Glass has its own background and its own effect under the pointer.
                if !model.isGlass { ButtonBackground(isActive: isActive) }
            }
            .glassControl(model.isGlass)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { model.isOverFolders = $0 }
        .frame(maxWidth: Layout.menuWidth, alignment: .trailing)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel("Folder: \(model.gallery.folder ?? "all")")
    }

    private var grid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(Layout.cell.width), spacing: Layout.spacing),
                                         count: model.size.columns), spacing: 0) {
                    ForEach(model.gallery.visible) { wallpaper in
                        Cell(wallpaper: wallpaper, isSelected: wallpaper == model.gallery.selection,
                             isCurrent: wallpaper.id == model.current,
                             nameColor: model.secondaryColor, image: model.images[wallpaper.id],
                             isUnreadable: model.unreadable.contains(wallpaper.id))
                            .task { await model.load(wallpaper) }
                            // Unlike `onHover`, it also tells when the pointer moves again inside an image.
                            .onContinuousHover(coordinateSpace: .global) { phase in
                                if case .active(let point) = phase, !model.isOnBar(point) {
                                    model.hover(wallpaper)
                                } else {
                                    model.leave(wallpaper)
                                }
                            }
                            .onTapGesture { model.finish(wallpaper.file) }
                            // VoiceOver cannot press a tap gesture.
                            .accessibilityAction { model.finish(wallpaper.file) }
                    }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.vertical, Layout.gridPadding)
                .background { ScrollViewFinder(model: model) }
            }
            // The bar of the system takes space with some mice, and would push the grid off center.
            .scrollIndicators(.never)
            .onContinuousHover { if case .active = $0, model.menu == nil, model.actions == nil { model.showScroller() } }
            .overlay {
                if model.gallery.visible.isEmpty { emptyState }
            }
            // Unwrap the ID first: an optional one compiles but never matches a cell.
            .onAppear {
                if let id = model.gallery.selection?.id { proxy.scrollTo(id, anchor: .center) }
            }
            .onChange(of: model.gallery.selection) { _, selection in
                if !model.isPointing { announce(selection?.name ?? model.emptyMessage) }
            }
            // The selection can stay the same while the images around it change.
            .onChange(of: [model.gallery.folder, model.gallery.query]) {
                model.stopScrolling()
                if let id = model.gallery.selection?.id { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    /// What the grid shows when nothing matches, with a way out when the folder is the cause.
    private var emptyState: some View {
        VStack(spacing: 12) {
            Text(model.emptyMessage).font(.title3).lineLimit(2).truncationMode(.middle)
            if model.gallery.isFoundElsewhere {
                Button("Search All Folders  ↩") { model.searchAllFolders() }
                    .controlSize(.large)
                    .accessibilityLabel("Search All Folders")
            } else {
                Text("Try another word.").foregroundStyle(model.secondaryColor)
            }
        }
        .multilineTextAlignment(.center)
        .padding(Layout.margin)
    }

    private var footer: some View {
        HStack {
            if let menu = model.menu {
                // The menu shortens long paths, so show the whole one here.
                Text(menu.selection?.folder ?? "").lineLimit(1).truncationMode(.middle)
            } else if let selection = model.gallery.selection {
                Text(selection.folder.isEmpty ? selection.name : "\(selection.folder) / \(selection.name)")
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            hints
        }
        .font(.callout)
        .foregroundStyle(model.secondaryColor)
        .padding(.horizontal, Layout.margin)
        .frame(height: model.isGlass ? Layout.glassFooter : Layout.footer - 1)
    }

    /// Number of images, the main keys, then the button that opens every action.
    private var hints: some View {
        HStack(spacing: model.isGlass ? 18 : 10) {
            Text("\(model.gallery.visible.count) of \(model.gallery.total)   \(model.gallery.selection == nil ? "" : "·   ↩ Apply   ")·   esc \(model.escClears ? "Clear" : "Close")\(model.isGlass ? "" : "   ·")")
                .monospacedDigit()
            actionButton
        }
        .fixedSize()
    }

    private var actionButton: some View {
        let isActive = model.isOverActions || model.actions != nil
        return Button { model.toggleActions() } label: {
            HStack(spacing: 8) {
                Text("Actions").foregroundStyle(.primary)
                Text("⌘K").foregroundStyle(isActive ? .primary : model.secondaryColor)
            }
            .padding(.horizontal, model.isGlass ? 0 : 10)
            .frame(height: 26)
            .background {
                if !model.isGlass { ButtonBackground(isActive: isActive) }
            }
            .glassControl(model.isGlass)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { model.isOverActions = $0 }
        .accessibilityLabel("Actions")
    }
}

/// Borderless panel that takes the keyboard without activating the process.
///
/// The app in front stays active, so it gets the keyboard back when the panel closes.
private final class PickerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    /// Always above the other apps. macOS lowers a panel that is no longer modal, which would hide the end of its closing.
    override var level: NSWindow.Level {
        get { super.level }
        set { super.level = .modalPanel }
    }

    init(on screen: NSScreen, size: CGSize) {
        let area = screen.visibleFrame
        let origin = CGPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
        super.init(contentRect: CGRect(origin: origin, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .modalPanel
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    /// Fade in while growing slightly, without a bounce. With Reduce Motion, it only fades.
    func animateOpening() {
        // Draw the content first: it would take the start of the animation.
        displayIfNeeded()
        CATransaction.flush()
        fade(to: 1, duration: 0.15)
        // Slow enough at the start to be seen while the panel is still fading in.
        scale(from: smaller, to: CATransform3DIdentity, duration: 0.3)
    }

    /// Do the opposite, faster, and return once the panel is gone. It can start before the end of the opening.
    func animateClosing() {
        let duration = 0.12
        ignoresMouseEvents = true
        fade(to: 0, duration: duration)
        scale(from: contentView?.layer?.presentation()?.transform ?? CATransform3DIdentity, to: smaller,
              duration: duration)
        let end = Date(timeIntervalSinceNow: duration)
        while end.timeIntervalSinceNow > 0, RunLoop.main.run(mode: .default, before: end) {}
        orderOut(nil)
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = alpha
        }
    }

    private func scale(from start: CATransform3D, to end: CATransform3D, duration: TimeInterval) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let animation = CABasicAnimation(keyPath: "transform")
        animation.fromValue = start
        animation.toValue = end
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.61, 0.36, 1)
        // Without this, the panel would be back at its full size just before it goes away.
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = CATransform3DIsIdentity(end)
        contentView?.layer?.add(animation, forKey: "scale")
    }

    /// Size of the panel before it opens and after it closes, scaled from its center.
    private var smaller: CATransform3D {
        guard let layer = contentView?.layer else { return CATransform3DIdentity }
        let center = CGPoint(x: layer.bounds.width * (0.5 - layer.anchorPoint.x),
                             y: layer.bounds.height * (0.5 - layer.anchorPoint.y))
        let scaled = CATransform3DScale(CATransform3DMakeTranslation(center.x, center.y, 0), 0.96, 0.96, 1)
        return CATransform3DTranslate(scaled, -center.x, -center.y, 0)
    }
}

/// Create the menu that gives text fields their editing shortcuts, such as ⌘A.
///
/// macOS looks for these shortcuts in the main menu, even that of a process which never shows it.
private func editingMenu() -> NSMenu {
    let edit = NSMenu(title: "Edit")
    // AppKit has no Swift declaration for these two.
    edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
    let menu = NSMenu()
    menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
    return menu
}

/// Update the search after each undo and redo. They change the text of a field without telling SwiftUI.
private func observeUndo(in panel: NSPanel, _ model: PickerModel) -> [any NSObjectProtocol] {
    [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange].map { name in
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak panel, weak model] _ in
            MainActor.assumeIsolated {
                if let editor = panel?.firstResponder as? NSTextView { model?.search(editor.string) }
            }
        }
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
///   - style: Look of the controls. Before macOS 26, `glass` gives the standard one.
///   - escClearsSearch: Whether Esc clears the search before it closes the panel.
/// - Returns: The chosen file, or `nil` when the panel is cancelled.
func pickWallpaper(_ wallpapers: [Wallpaper], current: Snapshot, target: String?,
                   style: PickerLook, escClearsSearch: Bool, decoder: EarlyDecoder?) throws -> URL? {
    let screens = try connectedScreens()
    let screen = screenUnderCursor(screens) ?? screens[0]
    let isGlass = if #available(macOS 26, *) { style == .glass } else { false }
    let size = Layout.size(on: screen)
    let panel = PickerPanel(on: screen, size: size.panel)
    let shown = current[target ?? screen.displayID]
    var choice: URL?
    let model = PickerModel(
        Gallery(wallpapers, selected: shown, columns: size.columns),
        current: shown,
        size: size,
        isGlass: isGlass,
        escClearsSearch: escClearsSearch,
        // One size for all screens, so that they share the cache.
        thumbnails: Thumbnails(directory: Files.thumbnails,
                               size: CGSize(width: Layout.cell.width * 2, height: Layout.cell.height * 2)),
        decoder: decoder
    ) { file in
        choice = file
        // The panel closes in the meantime.
        if let file { decoder?.confirm(file.path) }
        NSApplication.shared.stopModal()
    }
    panel.contentView = NSHostingView(rootView: PickerView(model: model))
    NSApplication.shared.mainMenu = editingMenu()

    let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { model.handle($0) ? nil : $0 }
    let clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
        model.handleClick($0) ? nil : $0
    }
    let focus = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel,
                                                       queue: .main) { _ in
        MainActor.assumeIsolated { model.finish(nil) }
    }
    let undo = observeUndo(in: panel, model)
    // Only the look is late: the panel has the keyboard from the start.
    panel.alphaValue = 0
    panel.makeKeyAndOrderFront(nil)
    panel.animateOpening()
    NSApplication.shared.runModal(for: panel)
    // Stop observing first: closing the panel also takes the keyboard away from it.
    NotificationCenter.default.removeObserver(focus)
    undo.forEach(NotificationCenter.default.removeObserver)
    for monitor in [keys, clicks] { if let monitor { NSEvent.removeMonitor(monitor) } }
    panel.animateClosing()
    return choice
}
