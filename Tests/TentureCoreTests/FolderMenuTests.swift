import Foundation
import Testing
@testable import TentureCore

struct FolderMenuTests {
    private let root = URL(fileURLWithPath: "/walls")

    private func choices(_ paths: [String]) -> [FolderChoice] {
        FolderChoice.all(for: paths.map { Wallpaper(root.appendingPathComponent($0), in: root) })
    }

    @Test func `counts the images of each folder and its subfolders`() {
        let choices = choices(["a.jpg", "nature/alps/1.jpg", "nature 2/1.jpg", "nature/1.jpg", "City/1.jpg"])
        #expect(choices.map(\.folder) == [nil, "City", "nature", "nature/alps", "nature 2"])
        #expect(choices.map(\.count) == [5, 1, 2, 1, 1])
    }

    @Test func `lists only the library without folders`() {
        #expect(choices(["a.jpg", "b.jpg"]) == [FolderChoice(folder: nil, count: 2)])
    }

    @Test func `opens on the folder in use and stops at the ends`() {
        var menu = FolderMenu(choices(["a/1.jpg", "b/1.jpg"]), selected: "b")
        menu.query = ""
        #expect(menu.selection?.folder == "b")
        menu.move(by: 1)
        #expect(menu.selection?.folder == "b")
        menu.move(by: -1)
        #expect(menu.selection?.folder == "a")
        menu.move(by: -5)
        #expect(menu.selection == menu.visible.first)
    }

    @Test func `selects only a folder that is shown`() {
        var menu = FolderMenu(choices(["a/1.jpg", "b/1.jpg"]), selected: nil)
        let choices = menu.visible
        menu.select(choices[2])
        #expect(menu.selection?.folder == "b")
        menu.query = "b"
        menu.select(choices[1])
        #expect(menu.selection?.folder == "b")
    }

    @Test func `searches folders and selects the first result`() {
        var menu = FolderMenu(choices(["Forêt/1.jpg", "nature/alps/1.jpg", "nature/1.jpg"]), selected: nil)
        menu.query = "foret"
        #expect(menu.selection?.folder == "Forêt")
        menu.query = "nat alp"
        #expect(menu.visible.map(\.folder) == ["nature/alps"])
        menu.query = "zzz"
        #expect(menu.selection == nil)
        menu.move(by: 1)
        #expect(menu.selection == nil)
        menu.query = ""
        #expect(menu.visible.count == 4)
        #expect(menu.selection?.folder == .some(nil))
    }
}
