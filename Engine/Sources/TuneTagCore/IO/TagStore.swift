import Foundation
import TagBridge

public struct WriteSettings: Sendable, Equatable, Codable {
    public enum ID3Version: String, Sendable, Codable, CaseIterable, Identifiable {
        case keep, v23, v24
        public var id: String { rawValue }
    }
    public enum LegacyTag: String, Sendable, Codable, CaseIterable, Identifiable {
        case keep, write, remove
        public var id: String { rawValue }
    }
    public var id3Version = ID3Version.keep
    public var id3v1 = LegacyTag.keep
    public var removeAPEFromMP3 = false
    /// Leaves the file's modification date as it was.
    public var preserveModificationDate = false
    public init() {}
}

public struct TuneTagError: LocalizedError, Sendable, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// Reads and writes tags. All functions are safe to call from any thread.
public enum TagStore {
    public static func read(_ url: URL) throws -> AudioItem {
        let result = try autoreleasepool { try TTTagFile.readPath(url.path, withPictures: true) }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return AudioItem(
            url: url,
            fields: TotalsCodec.decode(fields(from: result)),
            artwork: ArtworkSummary(pictures(from: result)),
            info: info(from: result),
            fileSize: values.fileSize ?? 0,
            modified: values.contentModificationDate ?? .distantPast
        )
    }

    public static func readArtwork(_ url: URL) throws -> [Artwork] {
        pictures(from: try autoreleasepool { try TTTagFile.readPath(url.path, withPictures: true) })
    }

    public struct SaveResult: Sendable {
        public var item: AudioItem
        /// Fields the format can't hold. The file keeps everything else.
        public var notStored: [TagField]
    }

    /// Writes an item's pending tags. The work happens on a copy next to the file, which is read back and only
    /// then swapped in, so a crash or a full disk never leaves a half-written file. Renaming is separate.
    public static func save(_ item: AudioItem, settings: WriteSettings) throws -> SaveResult {
        let changes = item.changedFields
        guard !changes.isEmpty || item.isArtworkChanged else { return SaveResult(item: item, notStored: []) }
        let raw = TotalsCodec.encode(changes: changes, all: item.edits.fields, separateTotals: item.info.separateTotals)
        let target = item.url.resolvingSymlinksInPath()
        let written = try replaceSafely(target, settings: settings) { copy in
            let options = TTWriteOptions()
            options.id3Version = switch settings.id3Version { case .keep: .keep; case .v23: .V23; case .v24: .V24 }
            options.id3v1 = switch settings.id3v1 { case .keep: .keep; case .write: .write; case .remove: .remove }
            options.removeAPEFromMP3 = settings.removeAPEFromMP3
            try TTTagFile.writePath(
                copy.path,
                changes: Dictionary(uniqueKeysWithValues: raw.map { ($0.key.key, $0.value) }),
                pictures: item.edits.artwork?.map(bridge),
                options: options
            )
            let check = try read(copy)
            // Same audio before and after, within the rounding of files whose length is estimated.
            guard abs(check.info.duration - item.info.duration) <= max(1, item.info.duration * 0.01),
                  check.info.sampleRate == item.info.sampleRate, check.info.channels == item.info.channels else {
                throw TuneTagError("The new file didn’t match the original audio, so the original was kept.")
            }
            return check
        }

        var saved = AudioItem(id: item.id, url: item.url, fields: written.savedFields, artwork: written.savedArtwork,
                              info: written.info, fileSize: written.fileSize, modified: written.modified)
        if let values = try? target.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) {
            saved.fileSize = values.fileSize ?? saved.fileSize
            saved.modified = values.contentModificationDate ?? saved.modified
        }
        saved.edits.destination = item.edits.destination
        var notStored = changes.filter { field, values in !matches(field, values, saved.savedFields[field] ?? []) }.map(\.key)
        if let artwork = item.edits.artwork, artwork.count != saved.savedArtwork.count { notStored.append(TagField("ARTWORK")) }
        return SaveResult(item: saved, notStored: notStored.sorted())
    }

    /// Whether a value read back is the one asked for, allowing for formats that store numbers and joined lists.
    private static func matches(_ field: TagField, _ wanted: [String], _ got: [String]) -> Bool {
        if wanted == got { return true }
        if field == .rating { return AudioItem.stars(from: wanted.first ?? "") == AudioItem.stars(from: got.first ?? "") }
        if let a = wanted.first.flatMap(Int.init), let b = got.first.flatMap(Int.init), a == b { return true }
        func flat(_ values: [String]) -> String {
            values.joined(separator: "/").replacingOccurrences(of: #"\s*[;,/]\s*"#, with: "/", options: .regularExpression)
                .replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if flat(wanted) == flat(got) { return true }
        // A date can come back shorter (ID3v2.3 stores the year) or as a bare number.
        return field.kind == .date && !got.isEmpty && (wanted.first ?? "").hasPrefix(got[0])
    }

    private static func replaceSafely<T>(_ target: URL, settings: WriteSettings, edit: (URL) throws -> T) throws -> T {
        let files = FileManager.default
        guard files.fileExists(atPath: target.path) else { throw TuneTagError("The file is no longer there.") }
        guard files.isWritableFile(atPath: target.path) else { throw TuneTagError("The file is locked or read-only.") }
        let folder = target.deletingLastPathComponent()
        guard files.isWritableFile(atPath: folder.path) else { throw TuneTagError("The folder is read-only.") }
        let before = try target.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        var copy = folder.appendingPathComponent(".tunetag-\(UUID().uuidString)").appendingPathExtension(target.pathExtension)
        // An instant clone on APFS, a full copy elsewhere. Finder tags, comments and permissions come along.
        guard copyfile(target.path, copy.path, nil, copyfile_flags_t(COPYFILE_ALL | COPYFILE_CLONE)) == 0 else {
            throw TuneTagError(errno == ENOSPC ? "There isn’t enough free space on the disk." : "The file couldn’t be copied for editing.")
        }
        do {
            let value = try edit(copy)
            var dates = URLResourceValues()
            dates.creationDate = before.creationDate
            if settings.preserveModificationDate { dates.contentModificationDate = before.contentModificationDate }
            try? copy.setResourceValues(dates)
            guard rename(copy.path, target.path) == 0 else { throw TuneTagError("The file couldn’t be replaced.") }
            return value
        } catch {
            try? files.removeItem(at: copy)
            throw error
        }
    }

    // MARK: Bridging

    private static func fields(from result: TTReadResult) -> FieldValues {
        var fields: FieldValues = [:]
        for (key, values) in result.fields {
            let kept = values.filter { !$0.isEmpty }
            if !kept.isEmpty { fields[TagField(key)] = kept }
        }
        return fields
    }

    private static func pictures(from result: TTReadResult) -> [Artwork] {
        result.pictures.map { Artwork(data: $0.data, mimeType: $0.mimeType.isEmpty ? nil : $0.mimeType, kind: $0.kind, caption: $0.caption) }
    }

    private static func bridge(_ artwork: Artwork) -> TTPicture {
        let picture = TTPicture()
        picture.data = artwork.data
        picture.mimeType = artwork.mimeType
        picture.kind = artwork.kind
        picture.caption = artwork.caption
        return picture
    }

    private static func info(from result: TTReadResult) -> AudioInfo {
        var info = AudioInfo()
        info.duration = Double(result.durationMilliseconds) / 1000
        info.bitrate = result.bitrate
        info.sampleRate = result.sampleRate
        info.channels = result.channels
        info.bitsPerSample = result.bitsPerSample
        info.codec = result.codec
        info.isLossless = result.lossless
        info.tagKinds = result.tagKinds
        info.separateTotals = result.separateTotals
        info.supportsPictures = result.supportsPictures
        info.supportsAllFields = result.supportsAllFields
        return info
    }

    public static let pictureKinds: [String] = TTTagFile.pictureKinds()
}
