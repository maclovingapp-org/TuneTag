import Foundation

/// Reads tags out of file and folder names: "%artist%/%album%/%track% - %title%".
public struct NameParser: Sendable {
    private let regex: NSRegularExpression
    private let fields: [TagField?]
    private let levels: Int

    public init(_ source: String) throws {
        let pattern = try Pattern(source)
        guard !pattern.fieldNames.isEmpty else { throw TuneTagError("Add at least one field, such as %title%.") }
        var expression = "^"
        var fields: [TagField?] = []
        let fieldCount = pattern.fieldNames.count

        func append(_ nodes: [Pattern.Node]) throws {
            for (index, node) in nodes.enumerated() {
                switch node {
                case .text(let text):
                    // Any run of spaces or underscores in the name matches a space in the pattern.
                    let escaped = NSRegularExpression.escapedPattern(for: text.trimmingCharacters(in: CharacterSet(charactersIn: " ")))
                        .replacingOccurrences(of: " ", with: #"[\s_]+"#)
                    let lead = text.hasPrefix(" ") ? #"[\s_]*"# : ""
                    let trail = text.hasSuffix(" ") && text.contains(where: { $0 != " " }) ? #"[\s_]*"# : ""
                    expression += text.allSatisfy({ $0 == " " }) ? #"[\s_]+"# : lead + escaped + trail
                case .field(let name):
                    let lower = name.lowercased()
                    let field: TagField? = ["skip", "dummy", "ignore", ""].contains(lower) ? nil : TagField.named(name)
                    if index > 0, case .field = nodes[index - 1] {
                        throw TuneTagError("Put some text between %\(nodes[index - 1].fieldName)% and %\(name)%.")
                    }
                    fields.append(field)
                    if let field, field.kind == .number { expression += #"(\d+)"# }
                    else if field == .date { expression += #"(\d{4}(?:-\d{2}(?:-\d{2})?)?)"# }
                    else { expression += fields.count == fieldCount ? #"([^/]+)"# : #"([^/]+?)"# }
                case .optional(let inner):
                    expression += "(?:"
                    try append(inner)
                    expression += ")?"
                case .function(let name, _):
                    throw TuneTagError("$\(name) can’t be used to read names.")
                }
            }
        }
        try append(pattern.nodes)
        regex = try NSRegularExpression(pattern: expression + #"\s*$"#)
        self.fields = fields
        levels = source.filter { $0 == "/" }.count + 1
    }

    /// The fields found in a file's name (without extension) and, when the pattern has slashes, its folders.
    public func parse(_ url: URL) -> [TagField: String]? {
        let parts = url.deletingPathExtension().pathComponents.filter { $0 != "/" }
        guard parts.count >= levels else { return nil }
        let name = parts.suffix(levels).joined(separator: "/")
        guard let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) else { return nil }
        var result: [TagField: String] = [:]
        for (index, field) in fields.enumerated() {
            guard let field, let range = Range(match.range(at: index + 1), in: name) else { continue }
            var value = String(name[range])
            if !value.contains(" ") { value = value.replacingOccurrences(of: "_", with: " ") }
            value = value.trimmingCharacters(in: .whitespaces)
            if field.kind == .number, let number = Int(value) { value = String(number) }
            if !value.isEmpty { result[field] = value }
        }
        return result
    }

    /// Patterns worth offering, most common first.
    public static let suggestions = [
        "%track% - %title%",
        "%track%. %title%",
        "%track% %title%",
        "%artist% - %title%",
        "%track% - %artist% - %title%",
        "%artist% - %album% - %track% - %title%",
        "%artist%/%album%/%track% - %title%",
        "%artist%/%album%/%track% %title%",
        "%artist%/%year% - %album%/%track% - %title%",
        "%disc%-%track% - %title%",
        "%title%",
    ]

    /// The suggestion that fits the most of these files, for a sensible starting point.
    public static func bestSuggestion(for urls: [URL]) -> String {
        let sample = Array(urls.prefix(60))
        let scored = suggestions.dropLast().map { source -> (String, Int) in
            guard let parser = try? NameParser(source) else { return (source, 0) }
            return (source, sample.filter { parser.parse($0) != nil }.count)
        }
        // Folder patterns are only a guess, so they aren't picked automatically. Among patterns that fit equally
        // well, the one with the most fields wins, then the most common one.
        let flat = scored.filter { !$0.0.contains("/") }
        guard let top = flat.map(\.1).max(), top > 0, top * 2 >= sample.count else { return "%title%" }
        let fitting = flat.filter { $0.1 == top }.map(\.0)
        func fields(_ source: String) -> Int { source.filter { $0 == "%" }.count }
        let most = fitting.map(fields).max()
        return fitting.first { fields($0) == most } ?? "%title%"
    }
}

extension Pattern.Node {
    var fieldName: String { if case .field(let name) = self { name } else { "" } }
}
