import CoreGraphics
import Testing
@testable import TentureCore

struct DisplayTests {
    private let displays = [("1", "Built-in Retina Display"), ("2", "DELL S2721DS"), ("7", "DELL S2721DS (2)"), ("9", "LG")]
        .map { Display(id: $0.0, name: $0.1, size: CGSize(width: 10, height: 10)) }

    @Test(arguments: [
        ("cursor", "9"), ("7", "7"), ("built-in", "1"), ("LG", "9"),
        // Also part of another name, or an ID.
        ("dell s2721ds", "2"), ("2", "2"),
    ])
    func `finds one display`(text: String, id: String) throws {
        #expect(try DisplayChoice(text).display(in: displays, cursor: "9").id == id)
    }

    @Test(arguments: ["dell", "sony", "cursor"])
    func `refuses none or several`(text: String) {
        #expect(throws: TentureError.unknownDisplay(text, connected: displays.map { "\($0.name) (\($0.id))" })) {
            try DisplayChoice(text).display(in: displays, cursor: nil)
        }
    }

    @Test func `a display with its own settings is alone, the others stay together`() throws {
        var settings = Settings()
        settings.directory = "/walls"
        settings.autoChange = try Interval("1h")
        #expect(settings.groups(of: displays).map(\.ids) == [["1", "2", "7", "9"]])

        // An ID wins over the parts of a name, and the longest part over the others.
        settings.displays = [
            "dell": DisplaySettings(directory: "/dell"), "2": DisplaySettings(autoChange: try Interval("5m")),
            "dell s": DisplaySettings(directory: "/other", sorting: .ascending), "sony": DisplaySettings(),
        ]
        let groups = settings.groups(of: displays)
        #expect(groups.map(\.ids) == [["2"], ["7"], ["1", "9"]] && groups.map(\.isShared) == [false, false, true])
        #expect(groups.map(\.settings.directory) == ["/walls", "/other", "/walls"])
        #expect(groups.map(\.collection) == [nil, "/other", nil])
        #expect(groups.map(\.settings.autoChange?.description) == ["5m", "1h", "1h"])
        #expect(groups.map(\.settings.sorting) == [nil, .ascending, nil])
    }

    @Test func `the empty text matches no single display`() {
        #expect(throws: TentureError.self) { try DisplayChoice("").display(in: displays, cursor: nil) }
    }
}
