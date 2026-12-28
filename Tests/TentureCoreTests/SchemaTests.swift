import Foundation
import Testing
@testable import TentureCore

/// Keep `config.schema.json`, which only editors read, in step with the settings.
struct SchemaTests {
    private typealias Object = [String: Any]

    private func json(_ name: String) throws -> Object {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../\(name)")
        return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file), options: .json5Allowed) as? Object)
    }

    private func keys(_ value: Any) -> Set<String> { Set(Mirror(reflecting: value).children.compactMap(\.label)) }

    @Test func `the schema describes every setting and its default`() throws {
        let schema = try json("config.schema.json"), example = try json("config.example.jsonc")
        let properties = try #require(schema["properties"] as? [String: Object])
        #expect(Set(properties.keys) == keys(Settings()).union(["$schema"]))
        for (key, property) in properties {
            #expect(property["description"] != nil, "\(key) has no description")
            // The example holds the default values, which another test checks.
            guard key != "$schema" else { continue }
            #expect(property["default"] as? NSObject == example[key] as? NSObject, "\(key)")
        }
        let display = try #require(properties["displays"]?["additionalProperties"] as? Object)
        #expect(try Set(#require(display["properties"] as? Object).keys) == keys(DisplaySettings()))
    }

    @Test func `the schema accepts the same values`() throws {
        let schema = try json("config.schema.json")
        let properties = try #require(schema["properties"] as? [String: Object])
        let values = [
            "transition": Transition.allCases.map(\.rawValue), "mode": WallpaperMode.allCases.map(\.rawValue),
            "sorting": Sorting.allCases.map(\.rawValue), "scaling": Scaling.allCases.map(\.rawValue),
            "anchor": Anchor.allCases.map(\.rawValue), "pickerStyle": PickerLook.allCases.map(\.rawValue),
        ]
        for (key, values) in values {
            #expect(try Set(#require(properties[key]?["enum"] as? [String])) == Set(values), "\(key)")
        }
        #expect(properties["duration"]?["minimum"] as? Double == 0.1 && properties["duration"]?["maximum"] as? Double == 5)
        #expect(properties["angle"]?["minimum"] as? Double == 0 && properties["angle"]?["maximum"] as? Double == 360)

        let interval = try #require((schema["definitions"] as? [String: Object])?["interval"])
        let pattern = try Regex(#require(interval["pattern"] as? String))
        for text in ["off", "0", "30", "1.5", "10s", "1h30m", "1h 30m", "7d"] {
            #expect(throws: Never.self) { try Interval(text) }
            #expect(text.wholeMatch(of: pattern) != nil, "\(text)")
        }
        for text in ["", "m", "10x", "5m3", "-5", "often"] { #expect(text.wholeMatch(of: pattern) == nil, "\(text)") }
    }
}
