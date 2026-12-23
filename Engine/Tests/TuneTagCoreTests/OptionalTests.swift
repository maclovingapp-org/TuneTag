import Foundation
import Testing
@testable import TuneTagCore

/// Slower checks that need something from outside, switched on with environment variables (see Scripts/verify-audio.sh).
@Suite struct OptionalTests {
    static let samples = ProcessInfo.processInfo.environment["TUNETAG_SAMPLES"].map { URL(fileURLWithPath: $0) }
    static let live = ProcessInfo.processInfo.environment["TUNETAG_LIVE"] != nil

    /// Tags every file in the folder; the script then compares the decoded audio before and after.
    @Test(.enabled(if: samples != nil)) func tagRealFiles() throws {
        for url in SupportedFormats.files(in: [Self.samples!]) {
            var item = try TagStore.read(url)
            item.set(.title, "Ünïcode title")
            item.set(.artist, "Artist")
            item.set(.album, "Album")
            item.set(.track, "4")
            item.set(.trackTotal, "9")
            item.set(.producer, "Producer")
            item.setArtwork([Artwork(data: Fixture.picture(500))])
            #expect(try TagStore.save(item, settings: WriteSettings()).notStored.isEmpty, "\(url.lastPathComponent)")
        }
    }

    @Test(.enabled(if: live)) func realServices() async throws {
        let client = WebClient()
        let service = MusicBrainz(client: client)
        let results = try await service.search(artist: "Massive Attack", album: "Mezzanine", tracks: 11)
        let best = try #require(results.first)
        #expect(best.trackCount == 11)
        let release = try await service.release(best.id)
        #expect(release.tracks.count == 11)
        print("LIVE", best, release.tracks[2].fields.map { "\($0.key.key)=\($0.value.joined(separator: "|"))" }.sorted())
        let cover = try await service.cover(for: best.id, size: .small)
        print("LIVE cover", cover.map { "\($0.data.count) \($0.mimeType)" } ?? "none")
        let item = Fixture.item("/a.mp3", [.title: "Teardrop", .artist: "Massive Attack"], duration: 330)
        let lyrics = try await LyricsService(client: client).lyrics(for: item)
        #expect(lyrics?.plain.isEmpty == false)
    }
}
