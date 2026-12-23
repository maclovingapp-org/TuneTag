import Foundation

public enum TextTools {
    public static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "The Beatles" becomes "Beatles, The".
    public static func sortName(_ name: String) -> String {
        for article in ["The ", "A ", "An "] where name.lowercased().hasPrefix(article.lowercased()) && name.count > article.count {
            return "\(name.dropFirst(article.count)), \(name.prefix(article.count - 1))"
        }
        return name
    }

    public static func ascii(_ text: String) -> String {
        let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
        let folded = latin.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "Æ", with: "AE").replacingOccurrences(of: "æ", with: "ae")
            .replacingOccurrences(of: "Ø", with: "O").replacingOccurrences(of: "ø", with: "o")
            .replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "“", with: "\"").replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-").replacingOccurrences(of: "…", with: "...")
        return String(folded.unicodeScalars.filter(\.isASCII).map(Character.init))
    }

    static let featuring = try! NSRegularExpression(
        pattern: #"\s*(?:[\(\[]\s*(?:feat\.?|ft\.?|featuring)\s+([^\)\]]+)[\)\]]|\s(?:feat\.?|ft\.?|featuring)\s+(.+?)(?=\s*[\(\[]|$))"#,
        options: .caseInsensitive)

    /// Splits "Song (feat. X) [Live]" into "Song [Live]" and "X".
    public static func splitFeaturing(_ text: String) -> (rest: String, guest: String)? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = featuring.firstMatch(in: text, range: range), let whole = Range(match.range, in: text) else { return nil }
        guard let guestRange = [1, 2].lazy.compactMap({ Range(match.range(at: $0), in: text) }).first else { return nil }
        var rest = text
        let guest = String(text[guestRange]).trimmingCharacters(in: .whitespaces)
        rest.removeSubrange(whole)
        rest = rest.trimmingCharacters(in: .whitespaces)
        return rest.isEmpty || guest.isEmpty ? nil : (rest, guest)
    }

    /// 0 (different) to 1 (same), ignoring case, accents and punctuation.
    public static func similarity(_ a: String, _ b: String) -> Double {
        func words(_ text: String) -> [Character] {
            Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber })
        }
        let (x, y) = (words(a), words(b))
        if x.isEmpty || y.isEmpty { return x.count == y.count && !a.isEmpty ? 1 : 0 }
        if x == y { return 1 }
        var row = Array(0...y.count)
        for i in 1...x.count {
            var previous = row[0]
            row[0] = i
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? previous : 1 + min(previous, row[j], row[j - 1])
                previous = row[j]
                row[j] = cost
            }
        }
        return 1 - Double(row[y.count]) / Double(max(x.count, y.count))
    }
}

public enum TextCase: String, CaseIterable, Sendable, Codable, Identifiable {
    case title, words, sentence, upper, lower
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .title: "Title Case"
        case .words: "Capitalize Every Word"
        case .sentence: "Sentence case"
        case .upper: "UPPERCASE"
        case .lower: "lowercase"
        }
    }

    private static let small: Set<String> = [
        "a", "an", "and", "as", "at", "but", "by", "en", "for", "from", "if", "in", "nor", "of", "on", "or", "per", "the", "to",
        "v", "vs", "via", "with", "feat", "ft",
    ]
    private static func isRoman(_ word: String) -> Bool {
        word.range(of: #"^(?=[IVX]+$)X{0,3}(IX|IV|V?I{0,3})$"#, options: .regularExpression) != nil
    }

    public func apply(to text: String) -> String {
        switch self {
        case .upper: return text.uppercased()
        case .lower: return text.lowercased()
        case .sentence:
            var output = "", atStart = true
            for character in text.lowercased() {
                if atStart, character.isLetter || character.isNumber { output += character.uppercased(); atStart = false }
                else { output.append(character) }
                if ".!?\n".contains(character) { atStart = true }
            }
            return output
        case .words: return Self.mapWords(text) { word, _, _, _ in Self.capitalized(word) }
        case .title:
            let shouting = text == text.uppercased() && text.contains(where: \.isLowercase) == false
            return Self.mapWords(text) { word, isFirst, isLast, afterBreak in
                // Keep names people style on purpose, like "McCartney", "iPhone" and "AC/DC".
                let letters = word.filter(\.isLetter)
                let mixed = letters.dropFirst().contains(where: \.isUppercase)
                if mixed && !shouting { return word }
                if word.count > 1, Self.isRoman(word.uppercased()) { return word.uppercased() }
                if Self.small.contains(word.lowercased()) && !isFirst && !isLast && !afterBreak { return word.lowercased() }
                return Self.capitalized(word)
            }
        }
    }

    private static func capitalized(_ word: String) -> String {
        let lower = word.lowercased()
        guard let first = lower.firstIndex(where: { $0.isLetter || $0.isNumber }) else { return lower }
        return lower[..<first] + lower[first].uppercased() + lower[lower.index(after: first)...]
    }

    /// Words are runs of letters, digits and apostrophes, so "don't" stays one word and "(live)" keeps its brackets.
    private static func mapWords(_ text: String, _ change: (String, Bool, Bool, Bool) -> String) -> String {
        var pieces: [(String, Bool)] = []
        for character in text {
            let isWord = character.isLetter || character.isNumber || "'’".contains(character)
            if let last = pieces.last, last.1 == isWord { pieces[pieces.count - 1].0.append(character) }
            else { pieces.append((String(character), isWord)) }
        }
        let wordIndexes = pieces.indices.filter { pieces[$0].1 }
        var output = ""
        for index in pieces.indices {
            guard pieces[index].1 else { output += pieces[index].0; continue }
            let before = index > 0 ? pieces[index - 1].0 : ""
            let afterBreak = before.contains { "([:.!?–—/\"“".contains($0) } || before.contains(" - ")
            output += change(pieces[index].0, index == wordIndexes.first, index == wordIndexes.last, afterBreak)
        }
        return output
    }
}

/// Text that was saved in one alphabet and read as another, e.g. "Ðèííà" for "Динна".
public enum TextRepair: String, CaseIterable, Sendable, Codable, Identifiable {
    case utf8, cyrillic, japanese, simplifiedChinese, traditionalChinese, korean, centralEuropean, greek, turkish, hebrew, arabic, thai
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .utf8: "Unicode (UTF-8)"
        case .cyrillic: "Cyrillic (Windows-1251)"
        case .japanese: "Japanese (Shift JIS)"
        case .simplifiedChinese: "Simplified Chinese (GB 18030)"
        case .traditionalChinese: "Traditional Chinese (Big5)"
        case .korean: "Korean (EUC-KR)"
        case .centralEuropean: "Central European (Windows-1250)"
        case .greek: "Greek (Windows-1253)"
        case .turkish: "Turkish (Windows-1254)"
        case .hebrew: "Hebrew (Windows-1255)"
        case .arabic: "Arabic (Windows-1256)"
        case .thai: "Thai (Windows-874)"
        }
    }

    private var encoding: String.Encoding {
        let cf: CFStringEncodings
        switch self {
        case .utf8: return .utf8
        case .cyrillic: return .windowsCP1251
        case .japanese: return .shiftJIS
        case .centralEuropean: return .windowsCP1250
        case .greek: return .windowsCP1253
        case .turkish: return .windowsCP1254
        case .simplifiedChinese: cf = .GB_18030_2000
        case .traditionalChinese: cf = .big5
        case .korean: cf = .EUC_KR
        case .hebrew: cf = .windowsHebrew
        case .arabic: cf = .windowsArabic
        case .thai: cf = .dosThai
        }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(cf.rawValue)))
    }

    /// Returns the text unchanged when it can't have come from this encoding.
    public func apply(to text: String) -> String {
        guard !text.allSatisfy(\.isASCII) else { return text }
        guard let bytes = text.data(using: .isoLatin1) ?? text.data(using: .windowsCP1252) else { return text }
        return String(data: bytes, encoding: encoding) ?? text
    }
}
