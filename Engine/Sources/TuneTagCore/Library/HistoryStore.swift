import CryptoKit
import Foundation

/// Remembers what files looked like before each save, so a batch can be put back even after quitting.
/// Tags are stored as JSON, artwork once per distinct image.
public final class HistoryStore: Sendable {
    public struct Record: Codable, Sendable {
        /// Where the file is after the save, and where it was before.
        public var path: String
        public var oldPath: String
        /// Previous values of the changed fields; an empty array means the field didn't exist.
        public var fields: [String: [String]]
        public var newFields: [String: [String]]
        public var artwork: [Picture]?
    }
    public struct Picture: Codable, Sendable { public var hash: String; public var mimeType: String; public var kind: String; public var caption: String }
    public struct Entry: Codable, Sendable, Identifiable {
        public var id = UUID()
        public var date = Date()
        public var records: [Record]
        public var restored = false
        public init(records: [Record]) { self.records = records }
        public var fileCount: Int { records.count }
    }

    public let folder: URL
    private var artworkFolder: URL { folder.appendingPathComponent("Artwork", isDirectory: true) }
    public init(folder: URL) { self.folder = folder }

    private var encoder: JSONEncoder {
        // Dates keep fractions of a second, so two quick saves stay in order.
        JSONEncoder()
    }

    /// Call before saving: captures the current state of a file that's about to change.
    public func record(for item: AudioItem, newURL: URL) throws -> Record {
        let changes = item.changedFields
        var old: [String: [String]] = [:], new: [String: [String]] = [:]
        for (field, values) in changes {
            old[field.key] = item.savedFields[field] ?? []
            new[field.key] = values
        }
        let pictures = try item.isArtworkChanged ? store(TagStore.readArtwork(item.url)) : nil
        return Record(path: newURL.path, oldPath: item.url.path, fields: old, newFields: new, artwork: pictures)
    }

    private func store(_ artwork: [Artwork]) throws -> [Picture] {
        try FileManager.default.createDirectory(at: artworkFolder, withIntermediateDirectories: true)
        return try artwork.map { picture in
            let hash = SHA256.hash(data: picture.data).map { String(format: "%02x", $0) }.joined()
            let file = artworkFolder.appendingPathComponent(hash)
            if !FileManager.default.fileExists(atPath: file.path) { try picture.data.write(to: file, options: .atomic) }
            return Picture(hash: hash, mimeType: picture.mimeType, kind: picture.kind, caption: picture.caption)
        }
    }

    public func save(_ entry: Entry) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try encoder.encode(entry).write(to: file(entry.id), options: .atomic)
    }

    private func file(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString).appendingPathExtension("json") }

    public func delete(_ id: UUID) { try? FileManager.default.removeItem(at: file(id)) }

    public func entries() -> [Entry] {
        let decoder = JSONDecoder()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(Entry.self, from: Data(contentsOf: $0)) }
            .sorted { $0.date > $1.date }
    }

    /// Writes the old tags back and returns files to their old names. Returns the files that couldn't be restored.
    public func restore(_ entry: Entry, settings: WriteSettings) -> [(path: String, message: String)] {
        var problems: [(String, String)] = []
        var moves: [FileNaming.Move] = []
        for record in entry.records {
            var url = URL(fileURLWithPath: record.path)
            // A save that was cut short may not have reached the renaming step.
            if !FileManager.default.fileExists(atPath: url.path) { url = URL(fileURLWithPath: record.oldPath) }
            do {
                var item = try TagStore.read(url)
                for (key, values) in record.fields { item.set(TagField(key), values) }
                if let pictures = record.artwork {
                    item.setArtwork(try pictures.map {
                        Artwork(data: try Data(contentsOf: artworkFolder.appendingPathComponent($0.hash)), mimeType: $0.mimeType, kind: $0.kind, caption: $0.caption)
                    })
                }
                _ = try TagStore.save(item, settings: settings)
                if url.path != record.oldPath { moves.append(.init(id: item.id, from: url, to: URL(fileURLWithPath: record.oldPath))) }
            } catch { problems.append((record.path, error.localizedDescription)) }
        }
        for (id, result) in FileNaming.perform(moves) {
            if case .failure(let error) = result, let move = moves.first(where: { $0.id == id }) { problems.append((move.from.path, error.message)) }
        }
        if problems.count < entry.records.count {
            var done = entry
            // Files that failed stay in the entry, so they can be tried again.
            let failed = Set(problems.map(\.0))
            if failed.isEmpty { done.restored = true } else { done.records.removeAll { !failed.contains($0.path) } }
            try? save(done)
        }
        return problems
    }

    /// Deletes entries older than `days` (all when 0) and artwork nothing refers to any more.
    public func prune(olderThan days: Int, now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        for entry in entries() where days == 0 || entry.date < cutoff { try? FileManager.default.removeItem(at: file(entry.id)) }
        let used = Set(entries().flatMap(\.records).flatMap { $0.artwork ?? [] }.map(\.hash))
        for image in (try? FileManager.default.contentsOfDirectory(at: artworkFolder, includingPropertiesForKeys: nil)) ?? []
        where !used.contains(image.lastPathComponent) && (days == 0 || age(image, now) > 3600) { try? FileManager.default.removeItem(at: image) }
    }

    /// Artwork is stored just before the entry that refers to it, so fresh files are left alone.
    private func age(_ file: URL, _ now: Date) -> TimeInterval {
        now.timeIntervalSince((try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast)
    }

    public var byteCount: Int {
        let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        var total = 0
        while let next = walker?.nextObject() as? URL { total += (try? next.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
        return total
    }
}
