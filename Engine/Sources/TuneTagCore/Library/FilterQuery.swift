import Foundation

/// The search field's language: plain words match anything, and terms like these narrow it down:
///
///     artist:beatles  year>=1990  genre="Hip Hop"  -live  missing:artwork  has:lyrics  is:lossless  rock OR pop
public struct FilterQuery: Sendable {
    enum Comparison: String { case contains = ":", equals = "=", greater = ">", less = "<", atLeast = ">=", atMost = "<=" }
    indirect enum Term: Sendable {
        case text(String)
        case field(String, Comparison, String)
        case not(Term)
    }
    /// Any group may match; every term in a group must.
    let groups: [[Term]]
    public var isEmpty: Bool { groups.allSatisfy(\.isEmpty) }

    public init(_ source: String) {
        var groups: [[Term]] = [[]]
        for token in Self.tokens(source) {
            if token.text == "OR", !token.quoted { groups.append([]); continue }
            if token.text == "AND", !token.quoted { continue }
            groups[groups.count - 1].append(Self.term(token.text))
        }
        self.groups = groups.filter { !$0.isEmpty }
    }

    private static func tokens(_ source: String) -> [(text: String, quoted: Bool)] {
        var tokens: [(String, Bool)] = []
        var current = "", inQuotes = false, quoted = false
        for character in source {
            if "\"“”".contains(character) { inQuotes.toggle(); quoted = true }
            else if character.isWhitespace && !inQuotes {
                if !current.isEmpty { tokens.append((current, quoted)) }
                current = ""; quoted = false
            } else { current.append(character) }
        }
        if !current.isEmpty { tokens.append((current, quoted)) }
        return tokens
    }

    private static func term(_ text: String) -> Term {
        if text.hasPrefix("-"), text.count > 1 { return .not(term(String(text.dropFirst()))) }
        guard let start = text.firstIndex(where: { ":=<>".contains($0) }), start != text.startIndex else { return .text(text) }
        let name = String(text[..<start])
        guard name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { return .text(text) }
        var sign = String(text[start])
        var rest = text[text.index(after: start)...]
        if "<>".contains(sign), rest.first == "=" { sign += "="; rest = rest.dropFirst() }
        return .field(name, Comparison(rawValue: sign) ?? .contains, String(rest))
    }

    public func matches(_ item: AudioItem) -> Bool {
        groups.isEmpty || groups.contains { group in group.allSatisfy { Self.matches($0, item) } }
    }

    static func contains(_ text: String, _ part: String) -> Bool {
        // Most text is plain ASCII, where comparing bytes finds the same and is many times faster.
        if part.utf8.allSatisfy({ $0 < 0x80 }), let found = asciiContains(text, part) { return found }
        return text.range(of: part, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    /// Nil when the text has other characters than ASCII.
    private static func asciiContains(_ text: String, _ part: String) -> Bool? {
        func lower(_ byte: UInt8) -> UInt8 { byte >= 65 && byte <= 90 ? byte | 32 : byte }
        var text = text, part = part
        return text.withUTF8 { text in
            guard text.allSatisfy({ $0 < 0x80 }) else { return nil }
            return part.withUTF8 { part in
                guard let first = part.first.map(lower), part.count <= text.count else { return false }
                return (0...(text.count - part.count)).contains { start in
                    lower(text[start]) == first && (1..<part.count).allSatisfy { lower(text[start + $0]) == lower(part[$0]) }
                }
            }
        }
    }

    private static func matches(_ term: Term, _ item: AudioItem) -> Bool {
        switch term {
        case .not(let inner): return !matches(inner, item)
        case .text(let text):
            return contains(item.fileName, text)
                || item.edits.fields.contains { field, values in
                    field != .lyrics && field.group != .identifiers && values.contains { contains($0, text) }
                }
        case .field(let name, let comparison, let value):
            switch name.lowercased() {
            case "missing", "no": return isMissing(value, item)
            case "has": return !isMissing(value, item)
            case "is": return state(value, item)
            case "path": return contains(item.currentURL.path, value)
            default: break
            }
            let actual = item.patternValue(name.lowercased() == "rating" ? "stars" : name) ?? ""
            switch comparison {
            case .contains: return value.isEmpty ? !actual.isEmpty : contains(actual, value)
            case .equals: return actual.compare(value, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            case .greater, .less, .atLeast, .atMost:
                guard let a = number(actual), let b = number(value) else { return false }
                switch comparison {
                case .greater: return a > b
                case .less: return a < b
                case .atLeast: return a >= b
                default: return a <= b
                }
            }
        }
    }

    /// Accepts "192", "3:45" and "1994-05-02" (the year).
    private static func number(_ text: String) -> Double? {
        if text.contains(":") {
            let parts = text.split(separator: ":").map { Double($0) }
            return parts.contains(nil) ? nil : parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
        }
        return Double(text) ?? Double(text.prefix { $0.isNumber || $0 == "." })
    }

    private static func isMissing(_ what: String, _ item: AudioItem) -> Bool {
        switch what.lowercased() {
        case "artwork", "art", "cover": item.artworkSummary.count == 0
        case "rating": item.stars == 0
        default: item[.named(what)].isEmpty
        }
    }

    private static func state(_ what: String, _ item: AudioItem) -> Bool {
        switch what.lowercased() {
        case "edited", "changed", "unsaved": item.isDirty
        case "renamed": item.isRenamed
        case "lossless": item.info.isLossless
        case "lossy": !item.info.isLossless
        case "compilation": ["1", "true", "yes"].contains(item.text(.compilation).lowercased())
        default: false
        }
    }
}
