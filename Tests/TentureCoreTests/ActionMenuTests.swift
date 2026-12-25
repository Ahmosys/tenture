import Testing
@testable import TentureCore

struct ActionMenuTests {
    @Test func `moves within the list`() {
        var menu = ActionMenu(hasSelection: true)
        #expect(menu.actions == PickerAction.allCases)
        #expect(menu.selection == .apply)
        menu.move(by: -1)
        #expect(menu.selection == .apply)
        menu.move(by: 2)
        #expect(menu.selection == .random)
        menu.move(by: 10)
        #expect(menu.selection == .close)
    }

    @Test func `lists only what is possible without an image`() {
        var menu = ActionMenu(hasSelection: false)
        #expect(menu.actions == [.settings, .close])
        menu.select(.apply)
        #expect(menu.selection == .settings)
        menu.select(.close)
        #expect(menu.selection == .close)
    }

    @Test func `a line sets the actions on the image apart`() {
        let menu = ActionMenu(hasSelection: true)
        #expect(menu.actions.filter(menu.hasLineAbove) == [.settings])
        let short = ActionMenu(hasSelection: false)
        #expect(short.actions.filter(short.hasLineAbove).isEmpty)
    }
}
