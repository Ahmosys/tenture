import Foundation

/// A setting limited to a few words. An unknown one is refused with the list of those accepted.
package protocol SettingsChoice: RawRepresentable, CaseIterable, Codable, Sendable where RawValue == String {}

extension SettingsChoice {
    package init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let choice = Self(rawValue: text) else {
            let accepted = Self.allCases.map(\.rawValue).joined(separator: ", ")
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "\"\(text)\" is not one of \(accepted)")
        }
        self = choice
    }
}

extension Settings {
    /// Read settings from the content of a file.
    package init(json: Data) throws { self = try decoder().decode(Self.self, from: json) }

    /// Look for mistakes that do not prevent the settings from being used.
    ///
    /// - Returns: One message per mistake.
    /// - Throws: `TentureError.unreadable` when the settings cannot be used at all.
    package static func warnings(in file: URL) throws -> [String] {
        let settings = try load(file, fallback: Settings())
        guard let data = try? Data(contentsOf: file),
              let object = try JSONSerialization.jsonObject(with: data, options: .json5Allowed) as? [String: Any]
        else { return ["\(file.path) does not exist: the default settings apply"] }

        /// Describe the keys that are not settings, which are otherwise ignored.
        func unknown(_ keys: some Sequence<String>, besides known: Any, in path: String = "") -> [String] {
            let known = Set(Mirror(reflecting: known).children.compactMap(\.label))
            return keys.filter { !known.contains($0) }.sorted().map { "\(path)\($0): unknown key, ignored" }
        }
        var result = unknown(object.keys.filter { $0 != "$schema" }, besides: settings)
        var folders = [("directory", settings.root)]
        let displays = object["displays"] as? [String: [String: Any]] ?? [:]
        for (name, display) in settings.displays.sorted(by: { $0.key < $1.key }) {
            result += unknown((displays[name] ?? [:]).keys, besides: display, in: "displays.\(name).")
            if let directory = display.directory {
                folders.append(("displays.\(name).directory", URL(fileURLWithPath: (directory as NSString).expandingTildeInPath)))
            }
        }
        for (key, folder) in folders {
            var isDirectory: ObjCBool = false
            if !FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory) || !isDirectory.boolValue {
                result.append("\(key): no folder at \(folder.path)")
            }
        }
        return result
    }
}

/// Return the reason of a reading error, with the key it is about.
func explanation(of error: any Error) -> String {
    let context: DecodingError.Context
    switch error as? DecodingError {
    case .dataCorrupted(let value), .keyNotFound(_, let value), .typeMismatch(_, let value), .valueNotFound(_, let value):
        context = value
    default: return error.localizedDescription
    }
    guard !context.codingPath.isEmpty else {
        let details = (context.underlyingError as? NSError)?.userInfo[NSDebugDescriptionErrorKey] as? String
        return details ?? context.debugDescription
    }
    return context.codingPath.map(\.stringValue).joined(separator: ".") + ": " + context.debugDescription
}
