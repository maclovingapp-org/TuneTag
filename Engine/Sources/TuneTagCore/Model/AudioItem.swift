import Foundation

public typealias FieldValues = [TagField: [String]]

/// Technical facts about the audio. Never changed by TuneTag.
public struct AudioInfo: Hashable, Sendable, Codable {
    public var duration: Double = 0
    public var bitrate = 0
    public var sampleRate = 0
    public var channels = 0
    public var bitsPerSample = 0
    public var codec = ""
    public var isLossless = false
    public var tagKinds: [String] = []
    public var separateTotals = false
    public var supportsPictures = true
    public var supportsAllFields = true
    public init() {}
}

/// What can be edited, and what Undo restores.
public struct ItemEdits: Equatable, Sendable {
    public var fields: FieldValues
    /// New pictures, or nil when the file's own pictures are unchanged.
    public var artwork: [Artwork]?
    /// The new location when the file will be renamed or moved on Save.
    public var destination: URL?

    public init(fields: FieldValues, artwork: [Artwork]? = nil, destination: URL? = nil) {
        self.fields = fields
        self.artwork = artwork
        self.destination = destination
    }
}

/// One audio file in the list: what's on disk, and the edits waiting to be saved.
public struct AudioItem: Identifiable, Sendable {
    public let id: UUID
    public var url: URL
    public var savedFields: FieldValues
    public var savedArtwork: ArtworkSummary
    public var info: AudioInfo
    public var fileSize: Int
    public var modified: Date
    public var edits: ItemEdits
    /// Kept in step with `edits.artwork`.
    public private(set) var artworkSummary: ArtworkSummary

    public init(id: UUID = UUID(), url: URL, fields: FieldValues, artwork: ArtworkSummary, info: AudioInfo,
                fileSize: Int = 0, modified: Date = .distantPast) {
        self.id = id
        self.url = url
        savedFields = fields
        savedArtwork = artwork
        self.info = info
        self.fileSize = fileSize
        self.modified = modified
        edits = ItemEdits(fields: fields)
        artworkSummary = artwork
    }

    // MARK: Reading

    public subscript(field: TagField) -> [String] { edits.fields[field] ?? [] }

    /// All values joined for display, e.g. "Rock; Pop".
    public func text(_ field: TagField) -> String { self[field].joined(separator: AudioItem.separator) }
    public static let separator = "; "

    public var currentURL: URL { edits.destination ?? url }
    public var fileName: String { currentURL.lastPathComponent }
    public var baseName: String { currentURL.deletingPathExtension().lastPathComponent }
    public var folder: URL { currentURL.deletingLastPathComponent() }

    /// The first four digits of the date.
    public var year: String {
        let date = text(.date)
        return date.count >= 4 && date.prefix(4).allSatisfy(\.isNumber) ? String(date.prefix(4)) : date
    }

    /// 0 to 5 stars from the stored rating, which other apps write on several scales.
    public var stars: Int { Self.stars(from: text(.rating)) }

    public static func stars(from text: String) -> Int {
        guard let value = Double(text.trimmingCharacters(in: .whitespaces)), value > 0 else { return 0 }
        switch value {
        case ...5: return Int(value.rounded())
        case ...10: return Int((value / 2).rounded())
        case ...100: return min(5, max(1, Int((value / 20).rounded())))
        default: return min(5, max(1, Int((value / 51).rounded())))
        }
    }

    // MARK: Changing

    public mutating func set(_ field: TagField, _ values: [String]) {
        let cleaned = values.filter { !$0.isEmpty }
        if cleaned.isEmpty { edits.fields[field] = nil } else { edits.fields[field] = cleaned }
    }

    public mutating func set(_ field: TagField, _ value: String) { set(field, [value]) }

    public mutating func setArtwork(_ pictures: [Artwork]?) {
        edits.artwork = pictures
        artworkSummary = pictures.map(ArtworkSummary.init) ?? savedArtwork
        if pictures != nil && artworkSummary.digest == savedArtwork.digest { edits.artwork = nil }
    }

    public mutating func restore(_ edits: ItemEdits) {
        self.edits = edits
        artworkSummary = edits.artwork.map(ArtworkSummary.init) ?? savedArtwork
    }

    public mutating func revert() { restore(ItemEdits(fields: savedFields)) }

    // MARK: Comparing

    /// Fields whose value differs from the file; an empty array means the field will be removed.
    public var changedFields: FieldValues {
        var changes: FieldValues = [:]
        for (field, values) in edits.fields where savedFields[field] != values { changes[field] = values }
        for field in savedFields.keys where edits.fields[field] == nil { changes[field] = [] }
        return changes
    }

    public func isChanged(_ field: TagField) -> Bool { edits.fields[field] != savedFields[field] }
    public var isRenamed: Bool { edits.destination != nil && edits.destination != url }
    public var isArtworkChanged: Bool { edits.artwork != nil }
    public var isDirty: Bool { isRenamed || isArtworkChanged || edits.fields != savedFields }
    public var tagsChanged: Bool { isArtworkChanged || edits.fields != savedFields }
}
