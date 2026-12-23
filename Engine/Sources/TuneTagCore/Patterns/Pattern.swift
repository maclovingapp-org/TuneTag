import Foundation

/// A format string: text with %fields%, $functions(…) and [optional parts].
///
///     $num(%track%,2) - %title%[ (%remixer%)]
///
/// A part in square brackets only appears when a field inside it has a value. Write %%, $$, [[ and ]] for the
/// characters themselves.
public struct Pattern: Sendable, Equatable {
    public let source: String
    let nodes: [Node]

    indirect enum Node: Sendable, Equatable {
        case text(String)
        case field(String)
        case function(String, [[Node]])
        case optional([Node])
    }

    public init(_ source: String) throws {
        self.source = source
        var parser = Parser(source)
        nodes = try parser.parse()
    }

    /// The fields used directly or inside functions.
    public var fieldNames: [String] {
        func names(_ nodes: [Node]) -> [String] {
            nodes.flatMap { node -> [String] in
                switch node {
                case .text: []
                case .field(let name): [name]
                case .function(_, let arguments): arguments.flatMap(names)
                case .optional(let inner): names(inner)
                }
            }
        }
        return names(nodes)
    }

    // MARK: Parsing

    private struct Parser {
        let characters: [Character]
        var index = 0
        init(_ source: String) { characters = Array(source) }

        mutating func parse() throws -> [Node] {
            let nodes = try sequence(until: [])
            guard index == characters.count else { throw TuneTagError("There’s an extra “\(characters[index])”.") }
            return nodes
        }

        mutating func sequence(until stops: Set<Character>) throws -> [Node] {
            var nodes: [Node] = []
            var text = ""
            func flushed(_ nodes: [Node], _ text: String) -> [Node] { text.isEmpty ? nodes : nodes + [.text(text)] }
            while index < characters.count {
                let c = characters[index]
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                if "%$[]".contains(c), next == c {
                    text.append(c)
                    index += 2
                    continue
                }
                if stops.contains(c) { break }
                switch c {
                case "%":
                    guard let end = characters[(index + 1)...].firstIndex(of: "%") else {
                        throw TuneTagError("A % is missing at the end of “\(String(characters[index...].prefix(12)))”.")
                    }
                    nodes = flushed(nodes, text); text = ""
                    nodes.append(.field(String(characters[(index + 1)..<end])))
                    index = end + 1
                case "$":
                    nodes = flushed(nodes, text); text = ""
                    nodes.append(try function())
                case "[":
                    nodes = flushed(nodes, text); text = ""
                    index += 1
                    let inner = try sequence(until: ["]"])
                    guard index < characters.count else { throw TuneTagError("A ] is missing.") }
                    index += 1
                    nodes.append(.optional(inner))
                case "]":
                    throw TuneTagError("There’s a ] without a [.")
                default:
                    text.append(c)
                    index += 1
                }
            }
            return flushed(nodes, text)
        }

        mutating func function() throws -> Node {
            index += 1
            var name = ""
            while index < characters.count, characters[index].isLetter || characters[index].isNumber {
                name.append(characters[index])
                index += 1
            }
            guard index < characters.count, characters[index] == "(" else {
                throw TuneTagError("“$\(name)” needs parentheses.")
            }
            guard PatternFunctions.names.contains(name.lowercased()) else { throw TuneTagError("There’s no function “$\(name)”.") }
            index += 1
            var arguments: [[Node]] = []
            while true {
                arguments.append(try sequence(until: [",", ")"]))
                guard index < characters.count else { throw TuneTagError("A ) is missing after “$\(name)”.") }
                let stop = characters[index]
                index += 1
                if stop == ")" { break }
            }
            return .function(name.lowercased(), arguments)
        }
    }

    // MARK: Evaluating

    /// Fills in the pattern. `value` returns a field's text, or nil when it's empty.
    public func evaluate(_ value: (String) -> String?) -> String {
        Self.evaluate(nodes, value).text
    }

    private static func evaluate(_ nodes: [Node], _ value: (String) -> String?) -> (text: String, found: Bool) {
        var output = ""
        var found = false
        for node in nodes {
            switch node {
            case .text(let text): output += text
            case .field(let name):
                if let text = value(name), !text.isEmpty { output += text; found = true }
            case .optional(let inner):
                let part = evaluate(inner, value)
                if part.found { output += part.text; found = true }
            case .function(let name, let arguments):
                let parts = arguments.map { evaluate($0, value) }
                output += PatternFunctions.call(name, parts.map(\.text))
                if parts.contains(where: \.found) { found = true }
            }
        }
        return (output, found)
    }
}

public enum PatternFunctions {
    public struct Info: Sendable, Identifiable {
        public let name: String
        public let usage: String
        public let summary: String
        public var id: String { name }
    }

    public static let all: [Info] = [
        Info(name: "num", usage: "$num(%track%,2)", summary: "Pads a number with zeros: 7 becomes 07."),
        Info(name: "upper", usage: "$upper(%title%)", summary: "ALL CAPITALS."),
        Info(name: "lower", usage: "$lower(%title%)", summary: "all lowercase."),
        Info(name: "caps", usage: "$caps(%title%)", summary: "Capitalizes Every Word."),
        Info(name: "title", usage: "$title(%title%)", summary: "Title case that keeps small words lowercase."),
        Info(name: "left", usage: "$left(%artist%,1)", summary: "The first characters."),
        Info(name: "right", usage: "$right(%date%,2)", summary: "The last characters."),
        Info(name: "mid", usage: "$mid(%date%,6,2)", summary: "Characters from a position, counted from 1."),
        Info(name: "cutleft", usage: "$cutleft(%title%,3)", summary: "Removes the first characters."),
        Info(name: "cutright", usage: "$cutright(%title%,3)", summary: "Removes the last characters."),
        Info(name: "len", usage: "$len(%title%)", summary: "The number of characters."),
        Info(name: "trim", usage: "$trim(%title%)", summary: "Removes spaces at both ends."),
        Info(name: "replace", usage: "$replace(%title%,_, )", summary: "Replaces text with other text."),
        Info(name: "regexp", usage: "$regexp(%title%,\\s+, )", summary: "Replaces a regular expression. Use $1 as $$1."),
        Info(name: "repeat", usage: "$repeat(-,10)", summary: "Repeats text."),
        Info(name: "reverse", usage: "$reverse(%title%)", summary: "Reverses the characters."),
        Info(name: "first", usage: "$first(%artist%)", summary: "The first of several values."),
        Info(name: "sortname", usage: "$sortname(%artist%)", summary: "Moves a leading article to the end: Beatles, The."),
        Info(name: "ascii", usage: "$ascii(%title%)", summary: "Replaces accents and other scripts with plain letters."),
        Info(name: "if", usage: "$if(%genre%,%genre%,Unknown)", summary: "The second part when the first isn’t empty or 0, else the third."),
        Info(name: "if2", usage: "$if2(%albumartist%,%artist%)", summary: "The first part that isn’t empty."),
        Info(name: "eql", usage: "$eql(%disc%,1)", summary: "1 when both parts are equal."),
        Info(name: "neql", usage: "$neql(%artist%,%albumartist%)", summary: "1 when the parts differ."),
        Info(name: "greater", usage: "$greater(%totaldiscs%,1)", summary: "1 when the first number is larger."),
        Info(name: "less", usage: "$less(%bitrate%,192)", summary: "1 when the first number is smaller."),
        Info(name: "and", usage: "$and(a,b)", summary: "1 when every part is true."),
        Info(name: "or", usage: "$or(a,b)", summary: "1 when any part is true."),
        Info(name: "not", usage: "$not(a)", summary: "1 when the part is empty or 0."),
        Info(name: "contains", usage: "$contains(%title%,live)", summary: "1 when the text contains the second part, ignoring case."),
        Info(name: "add", usage: "$add(%track%,10)", summary: "Adds whole numbers."),
        Info(name: "sub", usage: "$sub(%track%,1)", summary: "Subtracts whole numbers."),
        Info(name: "mul", usage: "$mul(%disc%,100)", summary: "Multiplies whole numbers."),
        Info(name: "div", usage: "$div(%bpm%,2)", summary: "Divides whole numbers."),
        Info(name: "mod", usage: "$mod(%track%,2)", summary: "The remainder of a division."),
    ]
    static let names = Set(all.map(\.name))

    static func truth(_ text: String) -> Bool { !text.isEmpty && text != "0" }

    static func call(_ name: String, _ a: [String]) -> String {
        func arg(_ i: Int) -> String { i < a.count ? a[i] : "" }
        func int(_ i: Int) -> Int { Int(arg(i).trimmingCharacters(in: .whitespaces)) ?? 0 }
        // Lengths come from what someone typed, so keep them in a sane range.
        func count(_ i: Int) -> Int { min(max(0, int(i)), 1000) }
        func math(_ operation: (Int, Int) -> (partialValue: Int, overflow: Bool)) -> String {
            guard var total = Int(arg(0).trimmingCharacters(in: .whitespaces)) else { return arg(0) }
            for i in 1..<max(1, a.count) {
                let result = operation(total, int(i))
                if result.overflow { return arg(0) }
                total = result.partialValue
            }
            return String(total)
        }
        switch name {
        case "num":
            let digits = arg(0).prefix { $0 != "/" }.trimmingCharacters(in: .whitespaces)
            guard let number = Int(digits) else { return arg(0) }
            let text = String(abs(number))
            return (number < 0 ? "-" : "") + String(repeating: "0", count: max(0, count(1) - text.count)) + text
        case "upper": return arg(0).uppercased()
        case "lower": return arg(0).lowercased()
        case "caps": return TextCase.words.apply(to: arg(0))
        case "title": return TextCase.title.apply(to: arg(0))
        case "left": return String(arg(0).prefix(count(1)))
        case "right": return String(arg(0).suffix(count(1)))
        case "mid": return String(arg(0).dropFirst(max(0, count(1) - 1)).prefix(a.count > 2 ? count(2) : .max))
        case "cutleft": return String(arg(0).dropFirst(count(1)))
        case "cutright": return String(arg(0).dropLast(count(1)))
        case "len": return String(arg(0).count)
        case "trim": return arg(0).trimmingCharacters(in: .whitespacesAndNewlines)
        case "replace":
            var text = arg(0)
            for i in stride(from: 1, to: a.count, by: 2) where !a[i].isEmpty { text = text.replacingOccurrences(of: a[i], with: arg(i + 1)) }
            return text
        case "regexp":
            guard let regex = try? NSRegularExpression(pattern: arg(1)) else { return arg(0) }
            return regex.stringByReplacingMatches(in: arg(0), range: NSRange(arg(0).startIndex..., in: arg(0)), withTemplate: arg(2))
        case "repeat": return String(repeating: arg(0), count: count(1))
        case "reverse": return String(arg(0).reversed())
        case "first": return arg(0).components(separatedBy: AudioItem.separator).first ?? ""
        case "sortname": return TextTools.sortName(arg(0))
        case "ascii": return TextTools.ascii(arg(0))
        case "if": return truth(arg(0)) ? arg(1) : arg(2)
        case "if2": return a.first { !$0.isEmpty } ?? ""
        case "eql": return arg(0) == arg(1) || (Int(arg(0)) != nil && Int(arg(0)) == Int(arg(1))) ? "1" : "0"
        case "neql": return arg(0) != arg(1) ? "1" : "0"
        case "greater": return int(0) > int(1) ? "1" : "0"
        case "less": return int(0) < int(1) ? "1" : "0"
        case "and": return a.allSatisfy(truth) ? "1" : "0"
        case "or": return a.contains(where: truth) ? "1" : "0"
        case "not": return truth(arg(0)) ? "0" : "1"
        case "contains": return arg(0).localizedCaseInsensitiveContains(arg(1)) ? "1" : "0"
        case "add": return math { $0.addingReportingOverflow($1) }
        case "sub": return math { $0.subtractingReportingOverflow($1) }
        case "mul": return math { $0.multipliedReportingOverflow(by: $1) }
        case "div": return math { $1 == 0 ? ($0, true) : $0.dividedReportingOverflow(by: $1) }
        case "mod": return math { $1 == 0 ? ($0, true) : $0.remainderReportingOverflow(dividingBy: $1) }
        default: return ""
        }
    }
}

extension AudioItem {
    /// The value of a %name% in a pattern: a tag field, or something about the file or its audio.
    public func patternValue(_ name: String) -> String? {
        switch name.lowercased() {
        case "filename": return baseName
        case "ext", "extension": return url.pathExtension.lowercased()
        case "folder": return folder.lastPathComponent
        case "parentfolder": return folder.deletingLastPathComponent().lastPathComponent
        case "path": return currentURL.path
        case "duration", "length": return info.duration > 0 ? TextTools.duration(info.duration) : nil
        case "seconds": return String(Int(info.duration.rounded()))
        case "bitrate": return info.bitrate > 0 ? String(info.bitrate) : nil
        case "samplerate": return info.sampleRate > 0 ? String(info.sampleRate) : nil
        case "bits", "bitdepth": return info.bitsPerSample > 0 ? String(info.bitsPerSample) : nil
        case "channels": return info.channels > 0 ? String(info.channels) : nil
        case "codec", "format": return info.codec
        case "year": return year.isEmpty ? nil : year
        case "stars": return stars > 0 ? String(stars) : nil
        default:
            let text = text(.named(name))
            return text.isEmpty ? nil : text
        }
    }

    /// Names that describe the file rather than its tags, for the Insert menu.
    public static let filePatternNames: [(name: String, title: String)] = [
        ("filename", "File Name"), ("folder", "Folder"), ("parentfolder", "Parent Folder"), ("ext", "Extension"),
        ("codec", "Format"), ("bitrate", "Bit Rate"), ("samplerate", "Sample Rate"), ("bits", "Bit Depth"),
        ("duration", "Duration"),
    ]
}
