import Foundation

/// JSON source text, edited in place so that comments and layout survive.
///
/// Parsing and writing the object again would drop the comments that settings files can contain.
struct JSONText {
    /// Current source.
    private(set) var text: String

    /// Set a key of the top-level object to a string, a number or a boolean.
    ///
    /// - Parameters:
    ///   - key: Name of the key. It is added at the top of the object when missing.
    ///   - literal: New value, already written as JSON.
    /// - Returns: `false`, without changing the text, when it holds no object.
    mutating func set(_ key: String, to literal: String) -> Bool {
        var index = text.startIndex
        var depth = 0
        var start: String.Index?
        /// Whether the last token was the wanted key, then whether its colon was read.
        var foundKey = false, foundColon = false

        while let token = nextToken(from: &index) {
            if foundColon {
                text.replaceSubrange(token, with: literal)
                return true
            }
            switch text[token.lowerBound] {
            case "{", "[":
                depth += 1
                if start == nil { start = token.upperBound }
            case "}", "]": depth -= 1
            case ":": foundColon = foundKey
            default: break
            }
            foundKey = depth == 1 && text[token] == "\"\(key)\""
        }
        guard let start else { return false }
        text.insert(contentsOf: "\n  \"\(key)\": \(literal),", at: start)
        return true
    }

    /// Return the next string, punctuation mark or bare word, skipping spaces and comments.
    private func nextToken(from index: inout String.Index) -> Range<String.Index>? {
        while index < text.endIndex {
            let rest = text[index...]
            if rest.hasPrefix("//") {
                index = rest.firstIndex(where: \.isNewline) ?? text.endIndex
            } else if rest.hasPrefix("/*") {
                index = rest.dropFirst(2).firstRange(of: "*/")?.upperBound ?? text.endIndex
            } else if rest.first!.isWhitespace {
                index = text.index(after: index)
            } else { break }
        }
        guard index < text.endIndex else { return nil }
        let start = index
        index = text.index(after: index)
        if text[start] == "\"" {
            while index < text.endIndex, text[index] != "\"" {
                if text[index] == "\\" { index = text.index(after: index) }
                if index < text.endIndex { index = text.index(after: index) }
            }
            if index < text.endIndex { index = text.index(after: index) }
        } else if !"{}[]:,".contains(text[start]) {
            while index < text.endIndex, !text[index].isWhitespace, !"{}[]:,/\"".contains(text[index]) {
                index = text.index(after: index)
            }
        }
        return start..<index
    }
}
