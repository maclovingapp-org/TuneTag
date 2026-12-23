import Foundation

public enum ExportFormat: String, CaseIterable, Sendable, Identifiable {
    case csv, json, html, m3u, text
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .csv: "Spreadsheet (CSV)"
        case .json: "JSON"
        case .html: "Web Page (HTML)"
        case .m3u: "Playlist (M3U8)"
        case .text: "Text from a Pattern"
        }
    }
    public var fileExtension: String { self == .m3u ? "m3u8" : self == .text ? "txt" : rawValue }
}

public enum Exporter {
    static let pathColumn = "Path"

    public static func export(_ items: [AudioItem], as format: ExportFormat, fields: [TagField], pattern: String = "", to file: URL? = nil) throws -> Data {
        switch format {
        case .csv:
            let header = [pathColumn] + fields.map(\.title)
            let rows = items.map { item in [item.currentURL.path] + fields.map { item.text($0) } }
            // The byte order mark makes Excel and Numbers read accents correctly.
            return Data(("\u{FEFF}" + ([header] + rows).map { $0.map(csvCell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n").utf8)
        case .json:
            let list = items.map { item -> [String: Any] in
                var tags: [String: Any] = [:]
                for (field, values) in item.edits.fields { tags[field.key] = values.count == 1 ? values[0] : values }
                return ["path": item.currentURL.path, "tags": tags, "duration": item.info.duration, "bitrate": item.info.bitrate,
                        "sampleRate": item.info.sampleRate, "format": item.info.codec]
            }
            return try JSONSerialization.data(withJSONObject: list, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        case .m3u:
            let folder = file?.deletingLastPathComponent().standardizedFileURL.path
            let lines = items.map { item -> String in
                let name = [item.text(.artist), item.text(.title)].filter { !$0.isEmpty }.joined(separator: " - ")
                var path = item.currentURL.standardizedFileURL.path
                // Relative paths keep the playlist working when the folder moves.
                if let folder, path.hasPrefix(folder + "/") { path = String(path.dropFirst(folder.count + 1)) }
                return "#EXTINF:\(Int(item.info.duration.rounded())),\((name.isEmpty ? item.baseName : name).replacingOccurrences(of: "\n", with: " "))\n\(path)"
            }
            return Data((["#EXTM3U"] + lines).joined(separator: "\n").appending("\n").utf8)
        case .text:
            let compiled = try Pattern(pattern)
            return Data(items.map { compiled.evaluate($0.patternValue) }.joined(separator: "\n").appending("\n").utf8)
        case .html: return Data(html(items, fields).utf8)
        }
    }

    private static func csvCell(_ text: String) -> String {
        // A leading = + - @ would run as a formula in a spreadsheet; an apostrophe keeps it text.
        let safe = text.first.map { "=+@\t".contains($0) || ($0 == "-" && Double(text) == nil) } == true ? "'" + text : text
        return safe.contains(where: { ",\"\n\r".contains($0) }) ? "\"\(safe.replacingOccurrences(of: "\"", with: "\"\""))\"" : safe
    }

    private static func html(_ items: [AudioItem], _ fields: [TagField]) -> String {
        func escape(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        let head = (fields.map(\.title) + ["Length"]).map { "<th>\(escape($0))</th>" }.joined()
        let body = items.map { item in
            "<tr>" + (fields.map { item.text($0) } + [TextTools.duration(item.info.duration)]).map { "<td>\(escape($0))</td>" }.joined() + "</tr>"
        }.joined(separator: "\n")
        return """
        <!DOCTYPE html>
        <html lang="en"><head><meta charset="utf-8"><title>Music List</title>
        <style>
        :root { color-scheme: light dark; }
        body { font: 13px -apple-system, system-ui, sans-serif; margin: 32px; }
        table { border-collapse: collapse; width: 100%; }
        th, td { text-align: left; padding: 6px 12px 6px 0; border-bottom: 1px solid color-mix(in srgb, currentColor 15%, transparent); vertical-align: top; }
        th { font-weight: 600; }
        </style></head><body>
        <h1>\(items.count) \(items.count == 1 ? "track" : "tracks")</h1>
        <table><thead><tr>\(head)</tr></thead><tbody>
        \(body)
        </tbody></table></body></html>
        """
    }

    // MARK: Import

    /// Reads a CSV made by TuneTag (or any with a Path or file name column) and applies it to matching items.
    /// Returns the changed items; empty cells clear a field only when `clearsEmpty` is set.
    public static func applyCSV(_ data: Data, to items: [AudioItem], clearsEmpty: Bool = false) throws -> [AudioItem] {
        guard var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else {
            throw TuneTagError("The file isn’t a text file.")
        }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let rows = parseCSV(text)
        guard let header = rows.first, rows.count > 1 else { throw TuneTagError("The file has no rows.") }
        guard let key = header.firstIndex(where: { ["path", "file", "filename", "file name"].contains($0.lowercased().trimmingCharacters(in: .whitespaces)) }) else {
            throw TuneTagError("The file needs a column called Path or File Name.")
        }
        var byPath: [String: Int] = [:], byName: [String: [Int]] = [:]
        for (index, item) in items.enumerated() {
            byPath[FileNaming.key(item.url)] = index
            byPath[FileNaming.key(item.currentURL)] = index
            byName[item.url.lastPathComponent.lowercased(), default: []].append(index)
        }
        var changed = items
        var touched = Set<Int>()
        for row in rows.dropFirst() where key < row.count {
            let name = row[key]
            let index = byPath[FileNaming.key(URL(fileURLWithPath: name))]
                ?? byName[(name as NSString).lastPathComponent.lowercased()].flatMap { $0.count == 1 ? $0[0] : nil }
            guard let index else { continue }
            for (column, title) in header.enumerated() where column != key && column < row.count && !title.isEmpty {
                var value = row[column]
                if value.hasPrefix("'"), value.dropFirst().first.map({ "=+-@".contains($0) }) == true { value.removeFirst() }
                if value.isEmpty && !clearsEmpty { continue }
                let field = TagField.named(title)
                if value == changed[index].text(field) { continue }
                changed[index].set(field, value.components(separatedBy: AudioItem.separator))
                touched.insert(index)
            }
        }
        return touched.sorted().map { changed[$0] }
    }

    static func parseCSV(_ text: String) -> [[String]] {
        let firstLine = text.prefix { !$0.isNewline }
        let separator: Character = [",", ";", "\t"].max { a, b in firstLine.filter { $0 == a }.count < firstLine.filter { $0 == b }.count }!
        var rows: [[String]] = [], row: [String] = [], cell = "", quoted = false
        var characters = text.makeIterator()
        var pending = characters.next()
        while let c = pending {
            pending = characters.next()
            if quoted {
                if c == "\"" { if pending == "\"" { cell.append("\""); pending = characters.next() } else { quoted = false } }
                else { cell.append(c) }
            } else if c == "\"" { quoted = true }
            else if c == separator { row.append(cell); cell = "" }
            else if c.isNewline { row.append(cell); rows.append(row); row = []; cell = "" }
            else { cell.append(c) }
        }
        if !cell.isEmpty || !row.isEmpty { row.append(cell); rows.append(row) }
        return rows.filter { $0.contains { !$0.isEmpty } }
    }
}
