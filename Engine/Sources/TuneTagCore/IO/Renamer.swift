import Foundation

public enum FileNaming {
    /// Makes one path component safe for macOS and for the drives and devices music gets copied to.
    public static func sanitize(_ component: String, replacement: String = "-") -> String {
        var name = ""
        for character in component {
            if #"/\:*?"<>|"#.contains(character) || character.unicodeScalars.contains(where: { $0.value < 32 }) { name += replacement }
            else { name.append(character) }
        }
        name = name.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        while name.hasSuffix(".") || name.hasSuffix(" ") { name.removeLast() }
        while name.hasPrefix(".") { name.removeFirst() }
        // APFS and exFAT allow 255 bytes or units; leave room for an extension and a number.
        while name.utf8.count > 230 { name.removeLast() }
        return name
    }

    /// Gives every item a destination nothing else uses: neither another item nor a file already on disk.
    /// `wanted` holds paths without the extension.
    public static func resolve(_ wanted: [(item: AudioItem, path: URL)]) -> [UUID: URL] {
        // Files in this batch free their current name, so A→B, B→A is allowed.
        let leaving = Set(wanted.map { key($0.item.url) })
        var taken = Set<String>()
        var result: [UUID: URL] = [:]
        for (item, path) in wanted {
            let ext = item.url.pathExtension
            let base = path.lastPathComponent
            var candidate = path.appendingPathExtension(ext)
            var number = 2
            while taken.contains(key(candidate))
                || (FileManager.default.fileExists(atPath: candidate.path) && !leaving.contains(key(candidate))) {
                candidate = path.deletingLastPathComponent().appendingPathComponent("\(base) (\(number))").appendingPathExtension(ext)
                number += 1
            }
            taken.insert(key(candidate))
            result[item.id] = candidate
        }
        return result
    }

    static func key(_ url: URL) -> String { url.standardizedFileURL.path.precomposedStringWithCanonicalMapping.lowercased() }

    public struct Move: Sendable {
        public let id: UUID
        public let from: URL
        public let to: URL
        public init(id: UUID, from: URL, to: URL) { self.id = id; self.from = from; self.to = to }
    }

    /// Renames files in two passes so swaps and case-only changes work. Never overwrites: a file that can't get
    /// its new name goes back to the old one and is reported.
    public static func perform(_ moves: [Move]) -> [UUID: Result<URL, TuneTagError>] {
        let files = FileManager.default
        var results: [UUID: Result<URL, TuneTagError>] = [:]
        let sources = Set(moves.map { key($0.from) })
        // Only files whose target is another file's current name need the detour through a temporary name.
        var ready: [(Move, URL)] = []
        for move in moves where move.from.path != move.to.path {
            guard sources.contains(key(move.to)) else { ready.append((move, move.from)); continue }
            let parked = move.from.deletingLastPathComponent().appendingPathComponent(".tunetag-\(UUID().uuidString)").appendingPathExtension(move.from.pathExtension)
            do {
                try files.moveItem(at: move.from, to: parked)
                ready.append((move, parked))
            } catch { results[move.id] = .failure(TuneTagError("The file couldn’t be renamed. \(error.localizedDescription)")) }
        }
        for (move, current) in ready {
            do {
                try files.createDirectory(at: move.to.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard !files.fileExists(atPath: move.to.path) else {
                    throw TuneTagError("“\(move.to.lastPathComponent)” already exists.")
                }
                try files.moveItem(at: current, to: move.to)
                results[move.id] = .success(move.to)
            } catch {
                if current != move.from {
                    // Put the parked file back; if its old name was taken meanwhile, use a free one next to it.
                    var home = move.from
                    var number = 2
                    while files.fileExists(atPath: home.path) {
                        home = move.from.deletingLastPathComponent()
                            .appendingPathComponent("\(move.from.deletingPathExtension().lastPathComponent) (\(number))")
                            .appendingPathExtension(move.from.pathExtension)
                        number += 1
                    }
                    if (try? files.moveItem(at: current, to: home)) != nil, home != move.from {
                        results[move.id] = .success(home)
                        continue
                    }
                }
                results[move.id] = .failure(error as? TuneTagError ?? TuneTagError("The file couldn’t be renamed. \(error.localizedDescription)"))
            }
        }
        return results
    }
}
