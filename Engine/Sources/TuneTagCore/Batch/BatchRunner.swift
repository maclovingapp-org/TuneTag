import Foundation

public enum BatchRunner {
    public struct Options: Sendable {
        /// Off for previews: artwork steps are skipped so large batches preview instantly.
        public var includesArtwork = true
        public var nameReplacement = "-"
        public init() {}
    }

    /// Applies the steps in order to every item. The list order matters for numbering and duplicate names.
    public static func run(_ steps: [BatchStep], on items: [AudioItem], options: Options = Options()) -> [AudioItem] {
        steps.reduce(items) { items, step in Task.isCancelled ? items : apply(step, to: items, options: options) }
    }

    private static func apply(_ step: BatchStep, to items: [AudioItem], options: Options) -> [AudioItem] {
        guard step.problem == nil else { return items }
        switch step {
        case .rename(let source): return rename(items, source, options)
        case .number(let numbering): return number(items, numbering)
        case .fromFileName(let source):
            guard let parser = try? NameParser(source) else { return items }
            return each(items) { item in
                for (field, value) in parser.parse(item.currentURL) ?? [:] { item.set(field, value) }
            }
        case .setField(let field, let source, let onlyIfEmpty):
            guard let pattern = try? Pattern(source) else { return items }
            return each(items) { item in
                if onlyIfEmpty && !item[field].isEmpty { return }
                // A plain %field% copies every value; anything else makes one value.
                if pattern.nodes.count == 1, case .field(let name) = pattern.nodes[0], name.lowercased() != "year", TagField.named(name).isKnown, !item[.named(name)].isEmpty {
                    item.set(field, item[.named(name)])
                } else {
                    item.set(field, pattern.evaluate(item.patternValue).trimmingCharacters(in: .whitespaces))
                }
            }
        case .replace(let fields, let find, let with, let isRegex, let matchCase):
            let expression = isRegex ? find : NSRegularExpression.escapedPattern(for: find)
            guard let regex = try? NSRegularExpression(pattern: expression, options: matchCase ? [] : .caseInsensitive) else { return items }
            let template = isRegex ? with : NSRegularExpression.escapedTemplate(for: with)
            return eachValue(items, fields) { regex.stringByReplacingMatches(in: $0, range: NSRange($0.startIndex..., in: $0), withTemplate: template) }
        case .changeCase(let fields, let style): return eachValue(items, fields) { style.apply(to: $0) }
        case .cleanUp(let clean): return cleanUp(items, clean)
        case .featuring(let place): return each(items) { moveFeaturing(&$0, to: place) }
        case .splitValues(let field, let separator):
            return each(items) { item in
                item.set(field, item[field].flatMap { $0.components(separatedBy: separator) }.map { $0.trimmingCharacters(in: .whitespaces) })
            }
        case .joinValues(let field, let separator): return each(items) { $0.set(field, $0[field].joined(separator: separator)) }
        case .removeFields(let fields): return each(items) { item in fields.forEach { item.set($0, []) } }
        case .keepFields(let fields):
            return each(items) { item in item.edits.fields = item.edits.fields.filter { fields.contains($0.key) } }
        case .repairText(let fields, let encoding): return eachValue(items, fields) { encoding.apply(to: $0) }
        case .artworkFromFolder(let onlyMissing):
            guard options.includesArtwork else { return items }
            var cache: [URL: Artwork?] = [:]
            return each(items) { item in
                guard item.info.supportsPictures, !(onlyMissing && item.artworkSummary.count > 0) else { return }
                let folder = item.url.deletingLastPathComponent()
                let found = cache[folder] ?? {
                    let image = ArtworkTools.folderImage(in: folder).flatMap { try? Data(contentsOf: $0) }
                    let artwork = image.flatMap { ArtworkTools.isImage($0) ? Artwork(data: $0) : nil }
                    cache[folder] = artwork
                    return artwork
                }()
                if let found { item.setArtwork([found]) }
            }
        case .resizeArtwork(let maxPixels):
            guard options.includesArtwork else { return items }
            return each(items) { item in
                guard item.artworkSummary.count > 0, !Task.isCancelled else { return }
                guard let pictures = item.edits.artwork ?? (try? TagStore.readArtwork(item.url)) else { return }
                let resized = pictures.map { ArtworkTools.resized($0, maxPixels: max(32, maxPixels)) }
                if resized != pictures { item.setArtwork(resized) }
            }
        case .removeArtwork: return each(items) { if $0.artworkSummary.count > 0 { $0.setArtwork([]) } }
        }
    }

    private static func each(_ items: [AudioItem], _ change: (inout AudioItem) -> Void) -> [AudioItem] {
        var items = items
        for index in items.indices { change(&items[index]) }
        return items
    }

    /// Changes text values. An empty field list means every text field; numbers, dates, IDs and flags stay out of it.
    private static func eachValue(_ items: [AudioItem], _ fields: [TagField], _ change: (String) -> String) -> [AudioItem] {
        each(items) { item in
            let targets = fields.isEmpty
                ? item.edits.fields.keys.filter { ($0.kind == .text || $0.kind == .long) && $0.group != .identifiers && $0.group != .replayGain }
                : fields
            for field in targets where !item[field].isEmpty { item.set(field, item[field].map(change)) }
        }
    }

    private static func rename(_ items: [AudioItem], _ source: String, _ options: Options) -> [AudioItem] {
        guard let pattern = try? Pattern(source) else { return items }
        let depth = source.filter { $0 == "/" }.count
        var wanted: [(AudioItem, URL)] = []
        for item in items {
            // Slashes in values ("AC/DC") are part of a name; only slashes in the pattern make folders.
            let path = pattern.evaluate { name in
                item.patternValue(name).map { $0.replacingOccurrences(of: "/", with: options.nameReplacement) }
            }
            let parts = path.components(separatedBy: "/").map { FileNaming.sanitize($0, replacement: options.nameReplacement) }
            guard let name = parts.last, !name.isEmpty else { continue }
            var folder = item.url.deletingLastPathComponent()
            // Folders in the pattern replace the ones the file is in now, so running it twice doesn't nest them.
            let folders = parts.dropLast().filter { !$0.isEmpty }
            if depth > 0 {
                let current = folder.pathComponents.suffix(folders.count).map { $0.lowercased() }
                if current == folders.map({ $0.lowercased() }) { for _ in folders { folder.deleteLastPathComponent() } }
                for part in folders { folder.appendPathComponent(part, isDirectory: true) }
            }
            wanted.append((item, folder.appendingPathComponent(name)))
        }
        let destinations = FileNaming.resolve(wanted.map { (item: $0.0, path: $0.1) })
        return each(items) { item in
            guard let destination = destinations[item.id] else { return }
            item.edits.destination = destination.path == item.url.path ? nil : destination
        }
    }

    private static func number(_ items: [AudioItem], _ options: BatchStep.NumberOptions) -> [AudioItem] {
        func group(_ item: AudioItem) -> String {
            switch options.restart {
            case .never: ""
            case .folder: item.url.deletingLastPathComponent().path
            case .album: [item.text(.albumArtist), item.text(.album), item.text(.disc)].joined(separator: "\u{1}")
            }
        }
        let totals = Dictionary(items.map { (group($0), 1) }, uniquingKeysWith: +)
        var next: [String: Int] = [:]
        return each(items) { item in
            let key = group(item)
            let number = next[key] ?? options.start
            next[key] = number + 1
            let text = String(number)
            item.set(.track, String(repeating: "0", count: max(0, options.padding - text.count)) + text)
            if options.setTotal { item.set(.trackTotal, String((totals[key] ?? 0) + options.start - 1)) }
        }
    }

    private static func cleanUp(_ items: [AudioItem], _ clean: BatchStep.CleanOptions) -> [AudioItem] {
        each(items) { item in
            for (field, values) in item.edits.fields where field.kind == .text || field.kind == .long {
                var values = values.map { value in
                    var text = value
                    if clean.underscoresToSpaces, field.group != .identifiers { text = text.replacingOccurrences(of: "_", with: " ") }
                    if clean.removeURLs {
                        text = text.replacingOccurrences(of: #"\s*[\(\[]?\b(?:https?://|www\.)\S+"#, with: "", options: [.regularExpression, .caseInsensitive])
                    }
                    if clean.straightenQuotes {
                        for (curly, straight) in [("’", "'"), ("‘", "'"), ("“", "\""), ("”", "\"")] { text = text.replacingOccurrences(of: curly, with: straight) }
                    }
                    if clean.trimSpaces {
                        // Line breaks matter in lyrics and comments, so only spaces inside lines are merged there.
                        text = text.replacingOccurrences(of: field.kind == .long ? #"[ \t]+"# : #"\s+"#, with: " ", options: .regularExpression)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    return text
                }
                if clean.removeDuplicateValues {
                    var seen = Set<String>()
                    values = values.filter { seen.insert($0.lowercased()).inserted }
                }
                item.set(field, values)
            }
        }
    }

    private static func moveFeaturing(_ item: inout AudioItem, to place: BatchStep.FeaturingPlace) {
        let (source, target): (TagField, TagField) = place == .artist ? (.title, .artist) : (.artist, .title)
        guard let value = item[source].first, let split = TextTools.splitFeaturing(value) else { return }
        item.set(source, [split.rest] + item[source].dropFirst())
        let current = item[target].first ?? ""
        guard !current.localizedCaseInsensitiveContains(split.guest) else { return }
        let added = place == .artist ? "\(current) feat. \(split.guest)" : "\(current) (feat. \(split.guest))"
        item.set(target, [added.trimmingCharacters(in: .whitespaces)] + item[target].dropFirst())
    }
}
