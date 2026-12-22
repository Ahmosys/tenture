import Foundation
import Testing
@testable import TentureCore

struct SlideshowTests {
    private let files = ["/a", "/b", "/c"].map { URL(fileURLWithPath: $0) }
    private let start = Date(timeIntervalSince1970: 1_000)

    @Test(arguments: [
        (.ascending, "/a", "/b"), (.ascending, "/c", "/a"), (.ascending, "/bb", "/c"), (.ascending, nil, "/a"),
        (.descending, "/b", "/a"), (.descending, "/a", "/c"), (.descending, "/bb", "/b"), (.descending, nil, "/c"),
    ] as [(Sorting, String?, String)])
    func `images follow each other by path`(sorting: Sorting, current: String?, next: String) {
        #expect(sorting.file(after: current, in: files)?.path == next)
        #expect(sorting.file(after: current, in: []) == nil)
    }

    @Test(arguments: [
        ("30", 1800, "30m"), ("1.5", 90, "1m30s"), ("10s", 10, "10s"), ("1h30m", 5400, "1h30m"), ("1h 30m", 5400, "1h30m"),
        ("90m", 5400, "1h30m"), ("7d", 604_800, "7d"), ("0", 0, "off"), ("off", 0, "off"),
    ])
    func `intervals are read and written`(text: String, seconds: Int, written: String) throws {
        let interval = try Interval(text)
        #expect(interval.seconds == seconds && interval.description == written)
        #expect(try JSONDecoder().decode([Interval].self, from: JSONEncoder().encode([interval])) == [interval])
    }

    @Test(arguments: ["", "9s", "8d", "m", "10x", "5m3", "-5", "nan", "inf", "1e9", "often"])
    func `other intervals are refused`(text: String) {
        #expect(throws: TentureError.invalidInterval(text)) { try Interval(text) }
    }

    @Test func `the clock counts from the last change`() throws {
        let minute = try Interval("1m")
        var clock = SlideshowClock(lastChange: start)
        #expect(clock.delay(minute, at: start + 20) == 40)
        #expect(clock.delay(minute, at: start + 500) == 0)
        #expect(clock.delay(minute, at: start - 500) == 60)
        #expect(clock.delay(.off, at: start) == nil)
        clock.changed(at: start + 50, isChosen: false)
        #expect(clock.delay(minute, at: start + 50) == 60)
    }

    @Test func `a requested pause keeps the time left and survives changes`() throws {
        let minute = try Interval("1m")
        var clock = SlideshowClock(lastChange: start)
        clock.pause(at: start + 20)
        clock.pause(at: start + 30)
        #expect(clock.delay(minute, at: start + 500) == nil)
        clock.resume(at: start + 1_000)
        #expect(clock.delay(minute, at: start + 1_000) == 40)
        clock.pause(at: start + 1_000)
        clock.changed(at: start + 1_010, isChosen: false)
        #expect(clock.pause == .requested)
        clock.changed(at: start + 1_010, isChosen: true)
        #expect(clock.pause == .requested)
        clock.resume(at: start + 2_000)
        #expect(clock.delay(minute, at: start + 2_000) == 60)
    }

    @Test func `a chosen wallpaper stays until another change`() throws {
        let minute = try Interval("1m")
        var clock = SlideshowClock(lastChange: start)
        clock.changed(at: start, isChosen: true)
        #expect(clock.pause == .chosen && clock.delay(minute, at: start + 500) == nil)
        clock.changed(at: start + 500, isChosen: false)
        #expect(clock.pause == nil && clock.delay(minute, at: start + 500) == 60)
    }

    /// Displays 1 and 2 change together every minute, 3 changes alone every 10 minutes.
    private func groups() throws -> [DisplayGroup] {
        var settings = Settings()
        settings.autoChange = try Interval("1m")
        settings.displays = ["3": DisplaySettings(autoChange: try Interval("10m"))]
        return settings.groups(of: ["1", "2", "3"].map { Display(id: $0, name: "Screen", size: .zero) })
    }

    @Test func `each group has its own count`() throws {
        let groups = try groups()
        var slideshow = Slideshow(lastChanges: ["3": start + 30], origin: start)
        #expect(slideshow.next(in: groups, at: start + 20)?.delay == 40)
        #expect(slideshow.due(in: groups, at: start + 20).isEmpty)
        #expect(slideshow.due(in: groups, at: start + 60) == ["1", "2"])
        #expect(slideshow.due(in: groups, at: start + 630) == ["1", "2", "3"])

        // A change on one display restarts the count of its group only.
        slideshow.changed(["1"], isChosen: false, in: groups, at: start + 50)
        #expect(slideshow.due(in: groups, at: start + 109).isEmpty == false)
        #expect(slideshow.due(in: groups, at: start + 100).isEmpty)
        #expect(slideshow.next(in: groups, at: start + 629)?.delay == 0)
        slideshow.changed(["3"], isChosen: false, in: groups, at: start + 100)
        #expect(slideshow.next(in: groups, at: start + 60)?.delay == 50)
        #expect(slideshow.next(in: [], at: start) == nil)
    }

    @Test func `a chosen wallpaper stays on its display only`() throws {
        let groups = try groups()
        var slideshow = Slideshow(origin: start)
        slideshow.changed(["1"], isChosen: true, in: groups, at: start)
        #expect(slideshow.pauses == ["1": .chosen])
        #expect(slideshow.due(in: groups, at: start + 60) == ["2"])
        // The change of the other display keeps the pause.
        slideshow.changed(["2"], isChosen: false, in: groups, at: start + 60)
        #expect(slideshow.pauses == ["1": .chosen])
        slideshow.changed(["1", "2"], isChosen: false, in: groups, at: start + 70)
        #expect(slideshow.pauses.isEmpty)
    }

    @Test func `displays are paused alone or together`() throws {
        let groups = try groups(), all: Set = ["1", "2", "3"]
        var slideshow = Slideshow(origin: start)
        slideshow.perform(.pause, on: ["3"], in: groups, at: start + 60)
        #expect(slideshow.due(in: groups, at: start + 900) == ["1", "2"])
        slideshow.perform(.resume, on: ["3"], in: groups, at: start + 900)
        #expect(slideshow.due(in: groups, at: start + 1_439) == all)

        slideshow.perform(.pause, on: ["1"], in: groups, at: start + 900)
        slideshow.perform(.toggle, on: all, in: groups, at: start + 900)
        #expect(Set(slideshow.pauses.keys) == all && slideshow.next(in: groups, at: start + 900) == nil)
        slideshow.perform(.toggle, on: all, in: groups, at: start + 900)
        #expect(slideshow.pauses.isEmpty)
    }

    @Test func `toggle ignores the displays without an interval`() throws {
        var settings = Settings()
        settings.displays = ["3": DisplaySettings(autoChange: try Interval("10m"))]
        let groups = settings.groups(of: ["1", "3"].map { Display(id: $0, name: "Screen", size: .zero) })
        var slideshow = Slideshow(origin: start)
        slideshow.perform(.pause, on: ["3"], in: groups, at: start)
        slideshow.perform(.toggle, on: ["1", "3"], in: groups, at: start)
        #expect(slideshow.pauses.isEmpty)
    }
}
