import Foundation
import TuneTagCore

enum LibraryCheck: String, CaseIterable, Identifiable {
    case details, artwork, smallArtwork, trackNumber, duplicates
    var id: String { rawValue }

    var title: String {
        switch self {
        case .details: "Missing Details"
        case .artwork: "Missing Artwork"
        case .smallArtwork: "Small Artwork"
        case .trackNumber: "No Track Number"
        case .duplicates: "Duplicates"
        }
    }
    var symbol: String {
        switch self {
        case .details: "questionmark.text.page"
        case .artwork: "photo.badge.exclamationmark"
        case .smallArtwork: "photo"
        case .trackNumber: "number"
        case .duplicates: "square.on.square"
        }
    }
    var help: String {
        switch self {
        case .details: "No title, artist or album"
        case .artwork: "No embedded picture"
        case .smallArtwork: "Artwork under 500 pixels wide"
        case .trackNumber: "No track number"
        case .duplicates: "Same title, artist and length"
        }
    }
}

enum BrowseMode: String, CaseIterable, Identifiable {
    case folders, albums, artists, genres, formats
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .folders: "folder"
        case .albums: "square.stack"
        case .artists: "music.microphone"
        case .genres: "guitars"
        case .formats: "waveform"
        }
    }

    /// The groups an item belongs to. An empty name collects items without a value.
    func names(_ item: AudioItem) -> [String] {
        switch self {
        case .folders:
            // Asked for every file each time the list changes, so without the cost of making a new URL.
            let path = item.url.path
            guard let slash = path.utf8.lastIndex(of: UInt8(ascii: "/")), slash != path.startIndex else { return ["/"] }
            return [String(path[..<slash])]
        case .albums: return [item.text(.album)]
        case .artists:
            let artists = item[.albumArtist].isEmpty ? item[.artist] : item[.albumArtist]
            return artists.isEmpty ? [""] : artists
        case .genres: return item[.genre].isEmpty ? [""] : item[.genre]
        case .formats: return [item.info.codec]
        }
    }

    func label(_ name: String) -> String {
        if self == .folders { return URL(fileURLWithPath: name).lastPathComponent }
        if !name.isEmpty { return name }
        return switch self {
        case .albums: "No Album"
        case .artists: "No Artist"
        case .genres: "No Genre"
        default: "Unknown"
        }
    }
}

enum SidebarItem: Hashable {
    case all, changed, history
    case check(LibraryCheck)
    case group(BrowseMode, String)
}

struct BrowseGroup: Identifiable, Equatable {
    let name: String
    let label: String
    let count: Int
    var id: String { name }
}
