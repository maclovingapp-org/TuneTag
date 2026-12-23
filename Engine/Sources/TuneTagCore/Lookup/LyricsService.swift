import Foundation

/// Lyrics from LRCLIB, a free community database.
public struct LyricsService: Sendable {
    let client: WebClient
    public init(client: WebClient) { self.client = client }

    public struct Lyrics: Sendable, Equatable {
        public let plain: String
        /// Lines with [mm:ss.xx] times, when known.
        public let synced: String
    }

    private struct Reply: Decodable { let plainLyrics: String?; let syncedLyrics: String?; let instrumental: Bool?; let duration: Double? }

    public func lyrics(for item: AudioItem) async throws -> Lyrics? {
        let title = item.text(.title), artist = item[.artist].first ?? ""
        guard !title.isEmpty, !artist.isEmpty else { throw TuneTagError("Add a title and an artist first.") }
        var url = URLComponents(string: "https://lrclib.net/api/search")!
        url.queryItems = [.init(name: "track_name", value: title), .init(name: "artist_name", value: artist)]
        return Self.best(try await client.data(from: url.url!), duration: item.info.duration)
    }

    static func best(_ data: Data, duration: Double) -> Lyrics? {
        let replies = (try? JSONDecoder().decode([Reply].self, from: data)) ?? []
        let usable = replies.filter { !($0.plainLyrics ?? "").isEmpty || !($0.syncedLyrics ?? "").isEmpty }
        // Prefer the version whose length matches the file, so synced lines land in time.
        let best = usable.min { a, b in
            func gap(_ r: Reply) -> Double { duration > 0 ? abs((r.duration ?? 9999) - duration) : 0 }
            return gap(a) < gap(b)
        }
        guard let best else { return nil }
        let synced = best.syncedLyrics ?? ""
        let plain = best.plainLyrics ?? synced.replacingOccurrences(of: #"(?m)^\[[\d:.]+\] ?"#, with: "", options: .regularExpression)
        return Lyrics(plain: plain, synced: synced)
    }
}
