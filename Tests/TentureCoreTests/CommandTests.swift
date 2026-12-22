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
        (["auto", "30"], .setAutoChange(30)),
        (["auto", "off"], .setAutoChange(0)),
        (["previous"], .change(.previous, ChangeOptions())),
        (["list", "--collection", "natures"], .list(collection: "natures")),
        (["random", "--collection", "natures", "--dry-run"],
         .change(.random(collection: "natures"), ChangeOptions(dryRun: true))),
        (["set", "/a.png", "wipe", "2"],
         .change(.set(URL(fileURLWithPath: "/a.png")), ChangeOptions(transition: .wipe, duration: 2))),
        (["set", "/a.png", "--duration", "0.3"],
         .change(.set(URL(fileURLWithPath: "/a.png")), ChangeOptions(duration: 0.3))),
    ] as [([String], Command)])
    func parses(arguments: [String], expected: Command) throws {
        #expect(try Command(arguments: arguments) == expected)
    }

    @Test(arguments: [
        ["foo"], ["mode", "foo"], ["login", "maybe"], ["login", "on", "extra"], ["auto", "often"], ["auto", "5", "extra"], ["set"], ["status", "extra"], ["previous", "--collection", "a"],
        ["random", "--transition"], ["random", "--transition", "spin"], ["random", "--duration", "abc"],
    ])
    func rejects(arguments: [String]) {
        #expect(throws: TentureError.usage) { try Command(arguments: arguments) }
    }

    @Test(arguments: ["0", "0.5", "1441", "-5", "nan"])
    func `interval must stay in range`(value: String) {
        #expect(throws: TentureError.self) { try Command(arguments: ["auto", value]) }
    }

    @Test(arguments: ["0", "6", "nan"])
    func `duration must stay in range`(value: String) {
        #expect(throws: TentureError.self) { try Command(arguments: ["random", "--duration", value]) }
    }
}
