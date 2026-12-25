/// Something the picker can do, listed in its action menu.
package enum PickerAction: CaseIterable, Identifiable, Sendable {
    case apply, showInFinder, random, settings, close

    package var id: Self { self }

    package var title: String {
        switch self {
        case .apply: "Apply"
        case .showInFinder: "Show in Finder"
        case .random: "Random Image"
        case .settings: "Settings…"
        case .close: "Close"
        }
    }

    /// Name of the SF Symbol shown before the title.
    package var symbol: String {
        switch self {
        // Not a check mark, which tells that an item of a menu is on.
        case .apply: "photo"
        case .showInFinder: "folder"
        case .random: "shuffle"
        case .settings: "gearshape"
        case .close: "xmark"
        }
    }

    /// Keys that do the same without the menu.
    package var keys: String {
        switch self {
        case .apply: "↩"
        case .showInFinder: "⌘↩"
        case .random: "⌘R"
        case .settings: "⌘,"
        case .close: "⌘W"
        }
    }

    /// Whether it needs a selected image.
    var needsSelection: Bool {
        switch self {
        case .apply, .showInFinder, .random: true
        case .settings, .close: false
        }
    }
}

/// State of the open action menu: a short list with one selected action.
package struct ActionMenu {
    /// Actions that are possible now.
    package let actions: [PickerAction]
    /// Selected action.
    package private(set) var selection: PickerAction

    /// Open the menu on its first action.
    ///
    /// - Parameter hasSelection: Whether an image is selected in the grid.
    package init(hasSelection: Bool) {
        actions = PickerAction.allCases.filter { hasSelection || !$0.needsSelection }
        selection = actions[0]
    }

    /// Tell whether a line goes above an action, to set those on the image apart from the others.
    package func hasLineAbove(_ action: PickerAction) -> Bool {
        action != actions.first && action == actions.first { !$0.needsSelection }
    }

    /// Move the selection by a number of rows. It stops at the ends of the list.
    package mutating func move(by rows: Int) {
        guard let index = actions.firstIndex(of: selection) else { return }
        selection = actions[min(max(index + rows, 0), actions.count - 1)]
    }

    /// Select an action. One that is not listed is ignored.
    package mutating func select(_ action: PickerAction) {
        if actions.contains(action) { selection = action }
    }
}
