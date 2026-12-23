import Foundation

/// A tag field, identified by the uppercase name TagLib maps to each format's own frame or atom.
public struct TagField: Hashable, Sendable, Codable, Identifiable, Comparable {
    public let key: String

    public init(_ key: String) { self.key = key.uppercased() }

    public init(from decoder: Decoder) throws { self.init(try decoder.singleValueContainer().decode(String.self)) }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(key)
    }

    public var id: String { key }
    public static func < (a: TagField, b: TagField) -> Bool { a.title.localizedStandardCompare(b.title) == .orderedAscending }

    public enum Kind: Sendable { case text, number, date, long, flag, rating }

    public enum Group: String, CaseIterable, Sendable, Identifiable {
        case main = "Main"
        case people = "People"
        case release = "Release"
        case details = "Details"
        case sorting = "Sorting"
        case classical = "Work and Movement"
        case podcast = "Podcast"
        case identifiers = "Identifiers"
        case replayGain = "ReplayGain"
        case other = "Other"
        public var id: String { rawValue }
    }
}

extension TagField {
    public static let title = TagField("TITLE")
    public static let artist = TagField("ARTIST")
    public static let album = TagField("ALBUM")
    public static let albumArtist = TagField("ALBUMARTIST")
    public static let genre = TagField("GENRE")
    public static let date = TagField("DATE")
    public static let track = TagField("TRACKNUMBER")
    public static let trackTotal = TagField("TRACKTOTAL")
    public static let disc = TagField("DISCNUMBER")
    public static let discTotal = TagField("DISCTOTAL")
    public static let comment = TagField("COMMENT")
    public static let composer = TagField("COMPOSER")
    public static let producer = TagField("PRODUCER")
    public static let lyrics = TagField("LYRICS")
    public static let compilation = TagField("COMPILATION")
    public static let rating = TagField("RATING")
    public static let bpm = TagField("BPM")
    public static let label = TagField("LABEL")
    public static let isrc = TagField("ISRC")
    public static let catalogNumber = TagField("CATALOGNUMBER")
    public static let barcode = TagField("BARCODE")
    public static let originalDate = TagField("ORIGINALDATE")
    public static let musicBrainzTrack = TagField("MUSICBRAINZ_TRACKID")
    public static let musicBrainzAlbum = TagField("MUSICBRAINZ_ALBUMID")
    public static let musicBrainzArtist = TagField("MUSICBRAINZ_ARTISTID")
    public static let musicBrainzAlbumArtist = TagField("MUSICBRAINZ_ALBUMARTISTID")
    public static let musicBrainzReleaseGroup = TagField("MUSICBRAINZ_RELEASEGROUPID")

    struct Definition: Sendable {
        let title: String
        let group: Group
        let kind: Kind
    }

    /// Known fields in the order they're shown.
    public static let known: [TagField] = table.map { TagField($0.0) }

    private static let definitions: [String: Definition] = Dictionary(uniqueKeysWithValues: table.map {
        ($0.0, Definition(title: $0.1, group: $0.2, kind: $0.3))
    })

    private static let table: [(String, String, Group, Kind)] = [
        ("TITLE", "Title", .main, .text),
        ("ARTIST", "Artist", .main, .text),
        ("ALBUM", "Album", .main, .text),
        ("ALBUMARTIST", "Album Artist", .main, .text),
        ("GENRE", "Genre", .main, .text),
        ("DATE", "Year", .main, .date),
        ("TRACKNUMBER", "Track", .main, .number),
        ("TRACKTOTAL", "Total Tracks", .main, .number),
        ("DISCNUMBER", "Disc", .main, .number),
        ("DISCTOTAL", "Total Discs", .main, .number),
        ("COMMENT", "Comment", .main, .long),
        ("COMPILATION", "Compilation", .main, .flag),
        ("RATING", "Rating", .main, .rating),

        ("COMPOSER", "Composer", .people, .text),
        ("PRODUCER", "Producer", .people, .text),
        ("LYRICIST", "Lyricist", .people, .text),
        ("CONDUCTOR", "Conductor", .people, .text),
        ("REMIXER", "Remixer", .people, .text),
        ("ARRANGER", "Arranger", .people, .text),
        ("ENGINEER", "Engineer", .people, .text),
        ("MIXER", "Mix Engineer", .people, .text),
        ("DJMIXER", "DJ Mixer", .people, .text),
        ("PERFORMER", "Performer", .people, .text),
        ("ENSEMBLE", "Ensemble", .people, .text),
        ("ORIGINALARTIST", "Original Artist", .people, .text),
        ("ORIGINALLYRICIST", "Original Lyricist", .people, .text),

        ("LABEL", "Label", .release, .text),
        ("CATALOGNUMBER", "Catalog Number", .release, .text),
        ("BARCODE", "Barcode", .release, .text),
        ("COPYRIGHT", "Copyright", .release, .text),
        ("ORIGINALDATE", "Original Date", .release, .date),
        ("RELEASEDATE", "Release Date", .release, .date),
        ("ORIGINALALBUM", "Original Album", .release, .text),
        ("RELEASECOUNTRY", "Release Country", .release, .text),
        ("RELEASESTATUS", "Release Status", .release, .text),
        ("RELEASETYPE", "Release Type", .release, .text),
        ("MEDIA", "Media", .release, .text),
        ("DISCSUBTITLE", "Disc Subtitle", .release, .text),
        ("SUBTITLE", "Subtitle", .release, .text),

        ("BPM", "BPM", .details, .number),
        ("INITIALKEY", "Key", .details, .text),
        ("MOOD", "Mood", .details, .text),
        ("LANGUAGE", "Language", .details, .text),
        ("GROUPING", "Grouping", .details, .text),
        ("SCRIPT", "Script", .details, .text),
        ("DESCRIPTION", "Description", .details, .long),
        ("ENCODEDBY", "Encoded By", .details, .text),
        ("ENCODING", "Encoder Settings", .details, .text),
        ("ENCODER", "Encoder", .details, .text),
        ("LYRICS", "Lyrics", .details, .long),

        ("TITLESORT", "Title Sort", .sorting, .text),
        ("ARTISTSORT", "Artist Sort", .sorting, .text),
        ("ALBUMSORT", "Album Sort", .sorting, .text),
        ("ALBUMARTISTSORT", "Album Artist Sort", .sorting, .text),
        ("COMPOSERSORT", "Composer Sort", .sorting, .text),

        ("WORK", "Work", .classical, .text),
        ("MOVEMENTNAME", "Movement", .classical, .text),
        ("MOVEMENTNUMBER", "Movement Number", .classical, .number),
        ("MOVEMENTCOUNT", "Movement Count", .classical, .number),

        ("PODCAST", "Podcast", .podcast, .flag),
        ("PODCASTCATEGORY", "Podcast Category", .podcast, .text),
        ("PODCASTDESC", "Podcast Description", .podcast, .long),
        ("PODCASTID", "Podcast ID", .podcast, .text),
        ("PODCASTURL", "Podcast Feed", .podcast, .text),

        ("ISRC", "ISRC", .identifiers, .text),
        ("ASIN", "ASIN", .identifiers, .text),
        ("ACOUSTID_ID", "AcoustID", .identifiers, .text),
        ("ACOUSTID_FINGERPRINT", "AcoustID Fingerprint", .identifiers, .text),
        ("MUSICBRAINZ_TRACKID", "MusicBrainz Recording ID", .identifiers, .text),
        ("MUSICBRAINZ_RELEASETRACKID", "MusicBrainz Track ID", .identifiers, .text),
        ("MUSICBRAINZ_ALBUMID", "MusicBrainz Release ID", .identifiers, .text),
        ("MUSICBRAINZ_RELEASEGROUPID", "MusicBrainz Release Group ID", .identifiers, .text),
        ("MUSICBRAINZ_ARTISTID", "MusicBrainz Artist ID", .identifiers, .text),
        ("MUSICBRAINZ_ALBUMARTISTID", "MusicBrainz Album Artist ID", .identifiers, .text),
        ("MUSICBRAINZ_WORKID", "MusicBrainz Work ID", .identifiers, .text),

        ("REPLAYGAIN_TRACK_GAIN", "Track Gain", .replayGain, .text),
        ("REPLAYGAIN_TRACK_PEAK", "Track Peak", .replayGain, .text),
        ("REPLAYGAIN_ALBUM_GAIN", "Album Gain", .replayGain, .text),
        ("REPLAYGAIN_ALBUM_PEAK", "Album Peak", .replayGain, .text),
    ]

    /// The name shown to people. Unknown fields show their stored name.
    public var title: String { Self.definitions[key]?.title ?? key }
    public var group: Group { Self.definitions[key]?.group ?? .other }
    public var kind: Kind { Self.definitions[key]?.kind ?? .text }
    public var isKnown: Bool { Self.definitions[key] != nil }

    /// Names people type in patterns and filters: %track%, %year%, %albumartist%.
    static let aliases: [String: TagField] = [
        "TRACK": .track, "TRACKNO": .track, "TRACKNUM": .track, "TOTALTRACKS": .trackTotal, "TRACKS": .trackTotal,
        "DISC": .disc, "DISK": .disc, "TOTALDISCS": .discTotal, "DISCS": .discTotal,
        "YEAR": .date, "BAND": .albumArtist, "ALBUM ARTIST": .albumArtist, "PUBLISHER": .label,
        "KEY": TagField("INITIALKEY"), "UNSYNCEDLYRICS": .lyrics, "ORIGYEAR": .originalDate,
        "MIXARTIST": TagField("REMIXER"), "TOTAL TRACKS": .trackTotal, "TOTAL DISCS": .discTotal,
    ]

    /// Resolves what someone typed ("Album Artist", "year", "albumartist") to a field.
    public static func named(_ name: String) -> TagField {
        let upper = name.trimmingCharacters(in: .whitespaces).uppercased()
        if let alias = aliases[upper] { return alias }
        if definitions[upper] != nil { return TagField(upper) }
        if let match = table.first(where: { $0.1.uppercased() == upper }) { return TagField(match.0) }
        return TagField(upper)
    }

    /// The short name used when TuneTag writes a pattern: %track%, %year%.
    public var patternName: String {
        switch self {
        case .track: "track"
        case .trackTotal: "totaltracks"
        case .disc: "disc"
        case .discTotal: "totaldiscs"
        case .date: "year"
        default: key.lowercased()
        }
    }
}
