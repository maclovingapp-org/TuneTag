import Foundation

/// An album found online, before its tracks are loaded.
public struct ReleaseSummary: Identifiable, Sendable, Hashable {
    public let id: String
    public let title: String
    public let artist: String
    public let date: String
    public let country: String
    public let label: String
    public let format: String
    public let trackCount: Int
    public let note: String

    public var year: String { String(date.prefix(4)) }
}

public struct ReleaseTrack: Identifiable, Sendable, Hashable {
    public let id: String
    public var disc: Int
    public var number: Int
    public var duration: Double
    /// Everything known about this track, ready to be written.
    public var fields: FieldValues
    public var title: String { fields[.title]?.first ?? "" }
    public var artist: String { fields[.artist]?.first ?? "" }
}

public struct Release: Sendable, Identifiable {
    public let summary: ReleaseSummary
    public let tracks: [ReleaseTrack]
    public var id: String { summary.id }
}

/// MusicBrainz for tags and the Cover Art Archive for covers. Both are free and need no account.
public struct MusicBrainz: Sendable {
    let client: WebClient
    public init(client: WebClient) { self.client = client }

    // MARK: Search

    public func search(artist: String, album: String, tracks: Int? = nil) async throws -> [ReleaseSummary] {
        var parts: [String] = []
        if !album.trimmingCharacters(in: .whitespaces).isEmpty { parts.append("release:(\(Self.escape(album)))") }
        if !artist.trimmingCharacters(in: .whitespaces).isEmpty { parts.append("artist:(\(Self.escape(artist)))") }
        guard !parts.isEmpty else { return [] }
        return try await search(query: parts.joined(separator: " AND "), tracks: tracks)
    }

    /// Finds a release from its MusicBrainz link or ID, or a barcode.
    public func search(text: String) async throws -> [ReleaseSummary] {
        let text = text.trimmingCharacters(in: .whitespaces)
        if let id = Self.releaseID(in: text) { return [try await release(id).summary] }
        if text.count >= 8, text.allSatisfy(\.isNumber) { return try await search(query: "barcode:\(text)", tracks: nil) }
        return try await search(query: Self.escape(text), tracks: nil)
    }

    public static func releaseID(in text: String) -> String? {
        guard let range = text.range(of: "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", options: [.regularExpression, .caseInsensitive]) else { return nil }
        return String(text[range]).lowercased()
    }

    private func search(query: String, tracks: Int?) async throws -> [ReleaseSummary] {
        var url = URLComponents(string: "https://musicbrainz.org/ws/2/release/")!
        url.queryItems = [.init(name: "query", value: query), .init(name: "fmt", value: "json"), .init(name: "limit", value: "25")]
        let results = try Self.parseSearch(try await client.data(from: url.url!))
        guard let tracks else { return results }
        // The service's order is by text match; among equals, the release with the right number of tracks fits best.
        return results.enumerated().sorted { a, b in
            let (x, y) = (a.element.trackCount == tracks, b.element.trackCount == tracks)
            return x == y ? a.offset < b.offset : x
        }.map(\.element)
    }

    static func escape(_ text: String) -> String {
        var output = ""
        for character in text {
            if #"+-&|!(){}[]^"~*?:\/"#.contains(character) { output += "\\" }
            output.append(character)
        }
        return output
    }

    // MARK: Details

    public func release(_ id: String) async throws -> Release {
        var url = URLComponents(string: "https://musicbrainz.org/ws/2/release/\(id)")!
        url.queryItems = [
            .init(name: "inc", value: "recordings+artist-credits+labels+release-groups+genres+isrcs+media+artist-rels+recording-level-rels+work-rels+work-level-rels"),
            .init(name: "fmt", value: "json"),
        ]
        do { return try Self.parseRelease(try await client.data(from: url.url!)) }
        catch LookupError.notFound { throw TuneTagError("MusicBrainz has no release with this ID.") }
    }

    public enum CoverSize: Int, Sendable, CaseIterable, Identifiable, Codable {
        case small = 500, large = 1200, original = 0
        public var id: Int { rawValue }
    }

    /// The front cover, or nil when the archive has none.
    public func cover(for id: String, size: CoverSize) async throws -> Artwork? {
        let suffix = size == .original ? "" : "-\(size.rawValue)"
        do {
            let data = try await client.data(from: URL(string: "https://coverartarchive.org/release/\(id)/front\(suffix)")!)
            return ArtworkTools.isImage(data) ? Artwork(data: data) : nil
        } catch LookupError.notFound { return nil }
    }

    public func thumbnail(for id: String) async throws -> Data? {
        do { return try await client.data(from: URL(string: "https://coverartarchive.org/release/\(id)/front-250")!) }
        catch LookupError.notFound { return nil }
    }

    // MARK: JSON

    private struct Credit: Decodable {
        struct Artist: Decodable { let id: String; let name: String; let sortName: String? }
        let name: String
        let joinphrase: String?
        let artist: Artist
    }
    private struct LabelInfo: Decodable {
        struct Label: Decodable { let name: String? }
        let catalogNumber: String?
        let label: Label?
    }
    private struct Genre: Decodable { let name: String; let count: Int? }
    private struct Group: Decodable {
        let id: String
        let primaryType: String?
        let firstReleaseDate: String?
        let genres: [Genre]?
    }
    private struct Relation: Decodable {
        struct Artist: Decodable { let name: String }
        struct Work: Decodable { let id: String?; let title: String?; let relations: [Relation]? }
        let type: String
        let artist: Artist?
        let work: Work?
        let attributes: [String]?
    }
    private struct Recording: Decodable {
        let id: String
        let title: String
        let length: Double?
        let isrcs: [String]?
        let genres: [Genre]?
        let relations: [Relation]?
    }
    private struct Track: Decodable {
        let id: String
        let position: Int?
        let title: String
        let length: Double?
        let artistCredit: [Credit]?
        let recording: Recording?
    }
    private struct Medium: Decodable {
        let position: Int?
        let format: String?
        let title: String?
        let trackCount: Int?
        let tracks: [Track]?
    }
    private struct ReleaseJSON: Decodable {
        let id: String
        let title: String
        let disambiguation: String?
        let date: String?
        let country: String?
        let barcode: String?
        let status: String?
        let asin: String?
        let trackCount: Int?
        let artistCredit: [Credit]?
        let labelInfo: [LabelInfo]?
        let releaseGroup: Group?
        let media: [Medium]?
        let genres: [Genre]?
        let relations: [Relation]?
    }
    private struct SearchJSON: Decodable { let releases: [ReleaseJSON] }

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        // "artist-credit" becomes artistCredit.
        decoder.keyDecodingStrategy = .custom { path in
            let parts = path.last!.stringValue.split(separator: "-")
            return Key(stringValue: (parts.first.map(String.init) ?? "") + parts.dropFirst().map(\.capitalized).joined())
        }
        return decoder
    }

    private static func credit(_ credits: [Credit]?) -> String {
        (credits ?? []).map { $0.name + ($0.joinphrase ?? "") }.joined()
    }

    private static func summary(_ json: ReleaseJSON) -> ReleaseSummary {
        let formats = (json.media ?? []).compactMap(\.format)
        let counted = Dictionary(formats.map { ($0, 1) }, uniquingKeysWith: +).sorted { $0.key < $1.key }
        return ReleaseSummary(
            id: json.id, title: json.title, artist: credit(json.artistCredit), date: json.date ?? "", country: json.country ?? "",
            label: json.labelInfo?.compactMap { $0.label?.name }.first ?? "",
            format: counted.map { $0.value > 1 ? "\($0.value) × \($0.key)" : $0.key }.joined(separator: ", "),
            trackCount: json.trackCount ?? (json.media ?? []).reduce(0) { $0 + ($1.trackCount ?? $1.tracks?.count ?? 0) },
            note: json.disambiguation ?? ""
        )
    }

    static func parseSearch(_ data: Data) throws -> [ReleaseSummary] {
        try decoder.decode(SearchJSON.self, from: data).releases.map(summary)
    }

    static func parseRelease(_ data: Data) throws -> Release {
        let json = try decoder.decode(ReleaseJSON.self, from: data)
        var album: FieldValues = [:]
        func put(_ field: TagField, _ value: String?, into fields: inout FieldValues) {
            if let value, !value.isEmpty { fields[field] = [value] }
        }
        func genres(_ list: [Genre]?) -> [String] {
            (list ?? []).sorted { ($0.count ?? 0) > ($1.count ?? 0) }.prefix(3).map { TextCase.title.apply(to: $0.name) }
        }
        put(.album, json.title, into: &album)
        put(.albumArtist, credit(json.artistCredit), into: &album)
        put(TagField("ALBUMARTISTSORT"), json.artistCredit?.first?.artist.sortName, into: &album)
        put(.date, json.date, into: &album)
        put(.originalDate, json.releaseGroup?.firstReleaseDate, into: &album)
        put(.label, json.labelInfo?.compactMap { $0.label?.name }.first, into: &album)
        put(.catalogNumber, json.labelInfo?.compactMap(\.catalogNumber).first, into: &album)
        put(.barcode, json.barcode, into: &album)
        put(TagField("RELEASECOUNTRY"), json.country, into: &album)
        put(TagField("RELEASESTATUS"), json.status?.lowercased(), into: &album)
        put(TagField("RELEASETYPE"), json.releaseGroup?.primaryType?.lowercased(), into: &album)
        put(TagField("ASIN"), json.asin, into: &album)
        put(.musicBrainzAlbum, json.id, into: &album)
        put(.musicBrainzReleaseGroup, json.releaseGroup?.id, into: &album)
        if let ids = json.artistCredit?.map(\.artist.id), !ids.isEmpty { album[.musicBrainzAlbumArtist] = ids }
        // "Various Artists" has a fixed ID.
        if json.artistCredit?.first?.artist.id == "89ad4ac3-39f7-470e-963a-56509c546377" { album[.compilation] = ["1"] }
        let albumGenres = genres(json.genres).isEmpty ? genres(json.releaseGroup?.genres) : genres(json.genres)

        let media = json.media ?? []
        var tracks: [ReleaseTrack] = []
        for (index, medium) in media.enumerated() {
            let disc = medium.position ?? index + 1
            for (trackIndex, track) in (medium.tracks ?? []).enumerated() {
                let number = track.position ?? trackIndex + 1
                var fields = album
                put(.title, track.title, into: &fields)
                let artist = credit(track.artistCredit ?? json.artistCredit)
                put(.artist, artist, into: &fields)
                put(TagField("ARTISTSORT"), (track.artistCredit ?? json.artistCredit)?.first?.artist.sortName, into: &fields)
                fields[.track] = [String(number)]
                fields[.trackTotal] = [String(medium.trackCount ?? medium.tracks?.count ?? 0)]
                fields[.disc] = [String(disc)]
                fields[.discTotal] = [String(media.count)]
                put(TagField("MEDIA"), medium.format, into: &fields)
                put(TagField("DISCSUBTITLE"), medium.title, into: &fields)
                put(TagField("MUSICBRAINZ_RELEASETRACKID"), track.id, into: &fields)
                if let ids = (track.artistCredit ?? json.artistCredit)?.map(\.artist.id), !ids.isEmpty { fields[.musicBrainzArtist] = ids }
                let recording = track.recording
                put(.musicBrainzTrack, recording?.id, into: &fields)
                if let isrcs = recording?.isrcs, let first = isrcs.first { fields[.isrc] = [first] }
                let own = genres(recording?.genres)
                if !(own.isEmpty && albumGenres.isEmpty) { fields[.genre] = own.isEmpty ? albumGenres : own }
                addPeople(json.relations, to: &fields)
                addPeople(recording?.relations, to: &fields)
                tracks.append(ReleaseTrack(id: track.id, disc: disc, number: number, duration: (track.length ?? recording?.length ?? 0) / 1000, fields: fields))
            }
        }
        return Release(summary: summary(json), tracks: tracks)
    }

    /// Producers, engineers, composers and so on come from MusicBrainz relationships.
    private static func addPeople(_ relations: [Relation]?, to fields: inout FieldValues) {
        let roles: [String: TagField] = [
            "producer": .producer, "composer": .composer, "writer": .composer, "lyricist": TagField("LYRICIST"),
            "conductor": TagField("CONDUCTOR"), "remixer": TagField("REMIXER"), "arranger": TagField("ARRANGER"),
            "engineer": TagField("ENGINEER"), "recording": TagField("ENGINEER"), "mix": TagField("MIXER"), "mix-DJ": TagField("DJMIXER"),
        ]
        for relation in relations ?? [] {
            if let work = relation.work {
                if relation.type == "performance" { addPeople(work.relations, to: &fields) }
                continue
            }
            guard let field = roles[relation.type], let name = relation.artist?.name else { continue }
            if relation.type == "producer", relation.attributes?.contains("executive") == true { continue }
            if fields[field]?.contains(name) != true { fields[field, default: []].append(name) }
        }
    }
}
