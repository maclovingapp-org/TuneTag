import Foundation
import ImageIO
import Testing
@testable import TuneTagCore

/// Writes and reads back every format TuneTag claims to support.
@Suite struct FormatTests {
    static let full = [
        "xing.mp3", "empty1s.aac", "no-tags.m4a", "has-tags.m4a", "empty_alac.m4a", "flac.m4a", "no-tags.3g2", "blank_video.m4v",
        "silence-44-s.flac", "no-tags.flac", "empty.ogg", "empty_flac.oga", "correctness_gain_silent_output.opus", "empty.spx",
        "empty.wav", "rf64.wav", "empty.aiff", "noise.aif", "alaw.aifc", "empty10ms.dsf", "empty10ms.dff", "mac-399.ape", "click.wv",
        "empty.tta", "click.mpc", "sv8_header.mpc", "silence-1.wma", "no-tags.mka", "no-tags.webm", "tags-before-cues.mkv",
        "ape.mp3", "rare_frames.mp3",
    ]
    static let trackers = ["test.mod", "test.s3m", "test.it", "test.xm"]

    /// The bytes ffmpeg-independent check: everything about the audio stream stays the same.
    func expectSameAudio(_ a: AudioInfo, _ b: AudioInfo) {
        #expect(abs(a.duration - b.duration) < 0.05)
        #expect(a.sampleRate == b.sampleRate)
        #expect(a.channels == b.channels)
        #expect(a.codec == b.codec)
    }

    @Test(arguments: full) func roundTrip(_ name: String) throws {
        let url = try Fixture.copy(name)
        var item = try TagStore.read(url)
        let info = item.info
        let values: [TagField: String] = [
            .title: "Tïtle – 東京 🎧", .artist: "Artist বাংলা", .album: "Album", .albumArtist: "Album Artist", .genre: "Rock",
            .date: "1999", .track: "3", .trackTotal: "12", .disc: "1", .discTotal: "2", .comment: "Line one\nLine two",
            .composer: "Composer", .producer: "Producer", .lyrics: "La la\nla", .bpm: "128", .label: "Label", .isrc: "USRC17607839",
            .musicBrainzAlbum: "b84ee12a-09ef-421b-82de-0441a926375b", .rating: "80", .compilation: "1",
            TagField("ENGINEER"): "Engineer", TagField("MY OWN FIELD"): "Custom",
        ]
        for (field, value) in values { item.set(field, value) }
        let result = try TagStore.save(item, settings: WriteSettings())
        let again = try TagStore.read(url)
        expectSameAudio(info, again.info)
        var wrong: [String] = []
        for (field, value) in values {
            let ok = field == .rating ? again.stars == 4 : again.text(field) == value
            if !ok { wrong.append("\(field.key)=\(again.text(field))") }
        }
        #expect(wrong.isEmpty, "\(name): \(wrong.sorted())")
        #expect(result.notStored.isEmpty)
        #expect(!result.item.isDirty)

        // Clearing works too, and nothing else goes with it.
        var cleared = again
        cleared.set(.producer, "")
        cleared.set(.trackTotal, "")
        _ = try TagStore.save(cleared, settings: WriteSettings())
        let last = try TagStore.read(url)
        #expect(last.text(.producer).isEmpty)
        #expect(last.text(.trackTotal).isEmpty)
        #expect(last.text(.track) == "3")
        #expect(last.text(.composer) == "Composer")
    }

    @Test(arguments: full) func artwork(_ name: String) throws {
        let url = try Fixture.copy(name)
        var item = try TagStore.read(url)
        try #require(item.info.supportsPictures)
        let front = Artwork(data: Fixture.picture(), caption: "")
        let info = item.info
        item.setArtwork([front])
        let result = try TagStore.save(item, settings: WriteSettings())
        #expect(result.notStored.isEmpty)
        let pictures = try TagStore.readArtwork(url)
        #expect(pictures.count == 1)
        #expect(pictures.first?.data == front.data)
        #expect(pictures.first?.mimeType == "image/jpeg")
        let again = try TagStore.read(url)
        #expect(again.savedArtwork.width == 64)
        expectSameAudio(info, again.info)

        var removed = again
        removed.setArtwork([])
        _ = try TagStore.save(removed, settings: WriteSettings())
        #expect(try TagStore.readArtwork(url).isEmpty)
    }

    @Test(arguments: trackers) func trackerModulesReportWhatTheyCannotStore(_ name: String) throws {
        let url = try Fixture.copy(name)
        var item = try TagStore.read(url)
        #expect(!item.info.supportsAllFields)
        item.set(.title, "Short title")
        item.set(.composer, "Nobody")
        let result = try TagStore.save(item, settings: WriteSettings())
        #expect(try TagStore.read(url).text(.title) == "Short title")
        #expect(result.notStored == [.composer])
    }

    @Test func shortenReadsAndExplainsWhyTagsCantBeSaved() throws {
        let url = try Fixture.copy("2sec-silence.shn")
        let before = try Data(contentsOf: url)
        var item = try TagStore.read(url)
        #expect(item.info.duration > 1.9)
        item.set(.title, "x")
        let error = #expect(throws: (any Error).self) { try TagStore.save(item, settings: WriteSettings()) }
        #expect(error?.localizedDescription.contains("Shorten") == true)
        #expect(try Data(contentsOf: url) == before)
    }

    @Test(arguments: try! FileManager.default.contentsOfDirectory(atPath: Fixture.folder.appendingPathComponent("broken").path))
    func brokenFilesNeverCrash(_ name: String) throws {
        let url = try Fixture.copy("broken/" + name)
        let before = try Data(contentsOf: url)
        guard var item = try? TagStore.read(url) else { return }
        item.set(.title, "x")
        if (try? TagStore.save(item, settings: WriteSettings())) == nil { #expect(try Data(contentsOf: url) == before) }
    }

    @Test func multipleValuesSurvive() throws {
        for name in ["silence-44-s.flac", "xing.mp3", "no-tags.m4a", "mac-399.ape", "empty.ogg"] {
            let url = try Fixture.copy(name)
            var item = try TagStore.read(url)
            item.set(.artist, ["One", "Two"])
            item.set(.genre, ["Rock", "Jazz"])
            _ = try TagStore.save(item, settings: WriteSettings())
            let again = try TagStore.read(url)
            #expect(again[.artist] == ["One", "Two"], "\(name)")
            #expect(again[.genre] == ["Rock", "Jazz"], "\(name)")
        }
    }

    @Test func severalPicturesKeepTheirKinds() throws {
        for name in ["silence-44-s.flac", "xing.mp3", "empty.opus"] {
            let url = try Fixture.copy(name == "empty.opus" ? "correctness_gain_silent_output.opus" : name)
            var item = try TagStore.read(url)
            item.setArtwork([Artwork(data: Fixture.picture(), caption: "Front"), Artwork(data: Fixture.picture(32, type: "public.png"), kind: "Back Cover")])
            _ = try TagStore.save(item, settings: WriteSettings())
            let pictures = try TagStore.readArtwork(url)
            #expect(pictures.map(\.kind) == ["Front Cover", "Back Cover"])
            #expect(pictures.last?.mimeType == "image/png")
            #expect(pictures.first?.caption == "Front")
        }
    }

    @Test func id3VersionsAndLegacyTags() throws {
        let url = try Fixture.copy("xing.mp3")
        var item = try TagStore.read(url)
        var settings = WriteSettings()
        settings.id3Version = .v23
        settings.id3v1 = .write
        item.set(.title, "One")
        item.set(.artist, "A")
        #expect(try TagStore.save(item, settings: settings).item.info.tagKinds.sorted() == ["ID3v1", "ID3v2.3"])
        item = try TagStore.read(url)
        item.set(.title, "Two")
        #expect(try TagStore.save(item, settings: WriteSettings()).item.info.tagKinds.contains("ID3v2.3"), "keeps the version it finds")
        item = try TagStore.read(url)
        item.set(.title, "Three")
        settings.id3Version = .v24
        settings.id3v1 = .remove
        #expect(try TagStore.save(item, settings: settings).item.info.tagKinds == ["ID3v2.4"])
    }

    @Test func framesTuneTagDoesNotShowAreKept() throws {
        let url = try Fixture.copy("rare_frames.mp3")
        let marker = Data("GEOB".utf8), popm = Data("PCNT".utf8)
        let before = try Data(contentsOf: url)
        var item = try TagStore.read(url)
        item.set(.title, "New")
        _ = try TagStore.save(item, settings: WriteSettings())
        let after = try Data(contentsOf: url)
        for frame in [marker, popm] where before.range(of: frame) != nil { #expect(after.range(of: frame) != nil) }
    }

    /// No free samples of these exist, so the headers are built from the format descriptions. The "audio" is filler.
    static func synthetic(_ name: String) throws -> URL {
        var data = Data()
        func little(_ value: UInt64, _ bytes: Int) { for i in 0..<bytes { data.append(UInt8(truncatingIfNeeded: value >> (8 * i))) } }
        switch (name as NSString).pathExtension {
        case "tak":
            // 44,100 Hz, 16 bits, 2 channels, 2 seconds, packed from the lowest bit.
            var bits = [Bool](repeating: false, count: 80)
            func put(_ value: UInt64, at start: Int, _ count: Int) { for i in 0..<count { bits[start + i] = value >> i & 1 == 1 } }
            put(88_200, at: 14, 35); put(44_100 - 6_000, at: 52, 18); put(8, at: 70, 5); put(1, at: 75, 4)
            data += Data("tBaK".utf8) + [1, 13, 0, 0]
            data += Data(stride(from: 0, to: 80, by: 8).map { start in (0..<8).reduce(UInt8(0)) { $0 | (bits[start + $1] ? 1 << $1 : 0) } }) + [0, 0, 0]
            data += Data([0, 0, 0, 0])
        case "ofr":
            data += Data("OFR ".utf8)
            little(15, 4); little(176_400, 6); little(2, 1); little(1, 1); little(44_100, 4); little(0, 3)
        default:
            data += Data("TTA1".utf8)
            little(1, 2); little(2, 2); little(16, 2); little(44_100, 4); little(88_200, 4); little(0, 4)
        }
        data += Data(repeating: 0xA5, count: 20_000)
        let url = try Fixture.temporaryFolder().appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    @Test(arguments: ["a.tak", "a.ofr"]) func trailingAPETags(_ name: String) throws {
        let url = try Self.synthetic(name)
        let audio = try Data(contentsOf: url)
        var item = try TagStore.read(url)
        #expect(item.info.duration == 2)
        #expect(item.info.sampleRate == 44_100)
        #expect(item.info.channels == 2)
        item.set(.title, "Tïtle")
        item.set(.producer, "P")
        item.set(.track, "3")
        item.set(.trackTotal, "9")
        item.setArtwork([Artwork(data: Fixture.picture())])
        #expect(try TagStore.save(item, settings: WriteSettings()).notStored.isEmpty)
        var again = try TagStore.read(url)
        #expect(again.text(.title) == "Tïtle")
        #expect(again.text(.trackTotal) == "9")
        #expect(again.savedArtwork.width == 64)
        #expect(try Data(contentsOf: url).prefix(audio.count) == audio, "audio bytes are untouched")
        for field in again.savedFields.keys { again.set(field, []) }
        again.setArtwork([])
        _ = try TagStore.save(again, settings: WriteSettings())
        #expect(try Data(contentsOf: url) == audio, "removing every tag gives the original file back")
    }

    @Test func trueAudioWithAnAPETag() throws {
        let url = try Self.synthetic("a.tta")
        // Borrow the tag from a TAK file, which stores the same thing.
        let tak = try Self.synthetic("b.tak")
        let bare = try Data(contentsOf: tak).count
        var source = try TagStore.read(tak)
        source.set(.title, "From APE")
        _ = try TagStore.save(source, settings: WriteSettings())
        try (Data(contentsOf: url) + Data(contentsOf: tak).dropFirst(bare)).write(to: url)
        var item = try TagStore.read(url)
        #expect(item.text(.title) == "From APE")
        #expect(item.info.duration == 2)
        #expect(item.info.tagKinds == ["APEv2"])
        item.set(.artist, "A")
        _ = try TagStore.save(item, settings: WriteSettings())
        #expect(try TagStore.read(url).text(.artist) == "A")
    }
}
