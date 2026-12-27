import Foundation
import Testing
@testable import TentureCore

struct GalleryTests {
    private let root = URL(fileURLWithPath: "/walls")

    private func gallery(_ paths: [String], selected: String? = nil, columns: Int = 4) -> Gallery {
        Gallery(paths.map { Wallpaper(root.appendingPathComponent($0), in: root) },
                selected: selected.map { root.appendingPathComponent($0).path }, columns: columns)
    }

    @Test func `describes nested and root images`() {
        let nested = Wallpaper(URL(fileURLWithPath: "/walls/nature/alps/lake.v2.jpg"), in: root)
        #expect(nested.name == "lake.v2")
        #expect(nested.folder == "nature/alps")
        #expect(Wallpaper(URL(fileURLWithPath: "/walls/a.png"), in: root).folder == "")
    }

    @Test func `finds the folders of a library behind a link`() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let real = directory.appendingPathComponent("real"), link = directory.appendingPathComponent("link")
        try FileManager.default.createDirectory(at: real.appendingPathComponent("nature/alps"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        for (files, root) in [(real, link), (link, real), (real.resolvingSymlinksInPath(), link), (link, link)] {
            let paths = ["a.png", "nature/alps/b.png"].map(files.appendingPathComponent)
            #expect(Wallpaper.all(paths, in: root).map(\.folder) == ["", "nature/alps"])
        }
        // A folder whose name only starts like the library is outside.
        #expect(Wallpaper(directory.appendingPathComponent("real 2/a.png"), in: real).folder == "")
    }

    @Test(arguments: [
        ("", 3), ("foret", 1), ("NATURE", 2), ("nature lac", 1), ("  lac  ", 1), ("jpg", 0), ("nature city", 0),
    ])
    func `searches words in names and folders`(query: String, count: Int) {
        var gallery = gallery(["nature/Forêt.jpg", "nature/lac.jpg", "city/night.jpg"])
        gallery.query = query
        #expect(gallery.visible.count == count)
        #expect((gallery.selection == nil) == (count == 0))
    }

    @Test func `keeps the selection while it matches`() {
        var gallery = gallery(["a/one.jpg", "a/two.jpg", "b/three.jpg"], selected: "a/two.jpg")
        #expect(gallery.selection?.name == "two")
        gallery.query = "t"
        #expect(gallery.selection?.name == "two")
        gallery.query = "three"
        #expect(gallery.selection?.name == "three")
    }

    @Test func `shows a folder with its subfolders`() {
        var gallery = gallery(["root.jpg", "nature/lake.jpg", "nature/alps/peak.jpg", "nature 2/lake.jpg"],
                              selected: "nature/alps/peak.jpg")
        gallery.folder = "nature"
        #expect(gallery.visible.map(\.name) == ["lake", "peak"])
        #expect(gallery.selection?.name == "peak")
        gallery.query = "lake"
        #expect(gallery.visible.map(\.folder) == ["nature"])
        gallery.query = "alps"
        #expect(gallery.visible.map(\.name) == ["peak"])
        gallery.query = "nature"
        #expect(gallery.visible.isEmpty)
        gallery.query = "lake"
        gallery.folder = nil
        #expect(gallery.visible.map(\.folder) == ["nature", "nature 2"])
    }

    @Test func `tells when a search has results in other folders`() {
        var gallery = gallery(["nature/lake.jpg", "city/night.jpg"])
        gallery.query = "night"
        #expect(!gallery.isFoundElsewhere)
        gallery.folder = "nature"
        #expect(gallery.visible.isEmpty)
        #expect(gallery.isFoundElsewhere)
        gallery.query = "nothing"
        #expect(!gallery.isFoundElsewhere)
        gallery.query = "lake"
        #expect(!gallery.isFoundElsewhere)
    }

    @Test func `selects only an image that is shown`() {
        var gallery = gallery(["a/one.jpg", "a/two.jpg", "b/three.jpg"])
        let images = gallery.visible
        gallery.select(images[1])
        #expect(gallery.selection?.name == "two")
        gallery.folder = "a"
        gallery.select(images[2])
        #expect(gallery.selection?.name == "two")
    }

    /// Six images in rows of four: 0 1 2 3 / 4 5
    @Test(arguments: [
        (0, .left, 0), (0, .up, 0), (3, .right, 4), (5, .right, 5), (1, .down, 5), (3, .down, 5), (4, .down, 4), (5, .up, 1),
    ] as [(Int, Gallery.Direction, Int)])
    func `moves inside the grid`(start: Int, direction: Gallery.Direction, end: Int) {
        var gallery = gallery((0..<6).map { "\($0).jpg" }, selected: "\(start).jpg")
        gallery.move(direction)
        #expect(gallery.selection?.name == "\(end)")
    }

    /// Fourteen images in rows of four, moved by pages of three rows: the last row is 12 13
    @Test(arguments: [
        (1, .down, 13), (3, .down, 13), (5, .down, 13), (13, .down, 13), (13, .up, 1), (9, .up, 1), (2, .up, 2),
        (6, .first, 0), (6, .last, 13),
    ] as [(Int, Gallery.Direction, Int)])
    func `moves by pages and to the ends`(start: Int, direction: Gallery.Direction, end: Int) {
        var gallery = gallery((0..<14).map { "\($0).jpg" }, selected: "\(start).jpg")
        gallery.move(direction, rows: 3)
        #expect(gallery.selection?.name == "\(end)")
    }

    @Test func `selects another shown image at random`() {
        var gallery = gallery(["a/one.jpg", "a/two.jpg", "b/three.jpg"])
        gallery.folder = "a"
        gallery.selectRandom()
        #expect(gallery.selection?.name == "two")
        gallery.query = "two"
        gallery.selectRandom()
        #expect(gallery.selection?.name == "two")
        gallery.query = "zzz"
        gallery.selectRandom()
        #expect(gallery.selection == nil)
    }

    @Test func `moving in an empty grid does nothing`() {
        var gallery = gallery([])
        gallery.move(.down)
        #expect(gallery.selection == nil)
    }
}
