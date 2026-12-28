import Foundation
import Testing
@testable import TentureCore

struct CommandTests {
    @Test(arguments: [
        ([], Command.preview),
        (["start"], .setMode(.resident)),
        (["mode", "native"], .setMode(.native)),
        (["mode"], .showMode),
        (["login"], .showLogin),
        (["login", "on"], .setLogin(true)),
        (["login", "off"], .setLogin(false)),
        (["auto"], .showAutoChange),
        (["auto", "1h30m"], .setAutoChange(try! Interval("90"))),
        (["auto", "off"], .setAutoChange(.off)),
        (["auto", "toggle"], .slideshow(.toggle, nil)),
        (["auto", "pause", "--display", "dell"], .slideshow(.pause, .named("dell"))),
        (["check"], .check),
        (["--version"], .version),
        (["advance", "2", "1"], .advance(["1", "2"])),
        (["next", "--dry-run"], .change(.next, ChangeOptions(dryRun: true))),
        (["previous"], .change(.previous, ChangeOptions())),
        (["list", "--collection", "natures"], .list(collection: "natures")),
        (["random", "--collection", "natures", "--dry-run"],
         .change(.random(collection: "natures"), ChangeOptions(dryRun: true))),
        (["set", "/a.png", "wipe", "2"],
         .change(.set(URL(fileURLWithPath: "/a.png")), ChangeOptions(transition: .wipe, duration: 2))),
        (["set", "/a.png", "--duration", "0.3"],
         .change(.set(URL(fileURLWithPath: "/a.png")), ChangeOptions(duration: 0.3))),
        (["random", "--transition", "wave", "--angle", "45"],
         .change(.random(collection: nil), ChangeOptions(transition: .wave, angle: 45))),
        (["next", "--display", "cursor"], .change(.next, ChangeOptions(display: .cursor))),
        (["pick", "--display", "Built-in"], .change(.pick, ChangeOptions(display: .named("Built-in")))),
    ] as [([String], Command)])
    func parses(arguments: [String], expected: Command) throws {
        #expect(try Command(arguments: arguments) == expected)
    }

    @Test(arguments: [
        ["foo"], ["mode", "foo"], ["login", "maybe"], ["login", "on", "extra"], ["next", "--collection", "a"], ["auto", "5", "extra"], ["auto", "5", "--display", "dell"], ["auto", "pause", "--display"], ["auto", "pause", "extra"], ["advance"], ["set"], ["status", "extra"], ["previous", "--collection", "a"],
        ["random", "--transition"], ["next", "--display"], ["random", "--transition", "spin"], ["random", "--duration", "abc"],
        ["random", "--angle"], ["random", "--angle", "left"],
    ])
    func rejects(arguments: [String]) {
        #expect(throws: TentureError.usage) { try Command(arguments: arguments) }
    }

    @Test(arguments: ["often", "refresh", "5s"])
    func `an unknown interval is explained`(value: String) {
        #expect(throws: TentureError.invalidInterval(value)) { try Command(arguments: ["auto", value]) }
    }

    @Test func `the version follows Semantic Versioning`() {
        #expect(Command.versionNumber.wholeMatch(of: /(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)/) != nil)
    }

    @Test(arguments: ["0", "6", "nan"])
    func `duration must stay in range`(value: String) {
        #expect(throws: TentureError.self) { try Command(arguments: ["random", "--duration", value]) }
    }

    @Test(arguments: ["-1", "361", "nan"])
    func `angle must stay in range`(value: String) {
        #expect(throws: TentureError.self) { try Command(arguments: ["random", "--angle", value]) }
    }
}
