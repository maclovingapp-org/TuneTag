import Foundation
import Testing
@testable import TuneTagCore

@Suite struct TextTests {
    let item = Fixture.item("/Music/Old/07 song.flac", [
        .title: "come together", .artist: "AC/DC", .album: "Back in Black", .track: "7", .date: "1980-07-25", .albumArtist: "The Band",
    ])
    func run(_ pattern: String) throws -> String { try Pattern(pattern).evaluate(item.patternValue) }

    @Test(arguments: [
        ("%artist% - %title%", "AC/DC - come together"), ("$num(%track%,2)", "07"), ("%year%", "1980"),
        ("%title%[ (%composer%)]", "come together"), ("%title%[ (%album%)]", "come together (Back in Black)"),
        ("$upper($left(%title%,4))", "COME"), ("$if(%composer%,yes,no)", "no"), ("%filename%", "07 song"),
        ("%folder%", "Old"), ("$replace(%title%,come,get)", "get together"),
    ])
    func patterns(_ source: String, _ expected: String) throws { #expect(try run(source) == expected) }

    @Test(arguments: ["%title", "$num(%track%", "[%title%", "$nosuch(1)"]) func badPatternsExplainThemselves(_ source: String) {
        #expect(throws: TuneTagError.self) { try Pattern(source) }
    }

    @Test func everyDocumentedFunctionExists() throws {
        for function in PatternFunctions.all { #expect(throws: Never.self, "\(function.usage)") { try Pattern(function.usage) } }
    }

    @Test func fileNames() throws {
        let tags = try #require(try NameParser("%artist%/%album%/%track% - %title%").parse(URL(fileURLWithPath: "/M/Björk/Homogenic/01 - Hunter - Live.mp3")))
        #expect(tags[.artist] == "Björk")
        #expect(tags[.album] == "Homogenic")
        #expect(tags[.track] == "1", "numbers lose their padding")
        #expect(tags[.title] == "Hunter - Live")
        #expect(NameParser.bestSuggestion(for: [URL(fileURLWithPath: "/M/01 - A.mp3"), URL(fileURLWithPath: "/M/02 - B.mp3")]).contains("%track% - %title%"))
    }

    @Test func titleCase() {
        #expect(TextCase.title.apply(to: "THE LORD OF THE RINGS") == "The Lord of the Rings")
        #expect(TextCase.title.apply(to: "part ii") == "Part II")
        #expect(TextCase.title.apply(to: "don't stop me now") == "Don't Stop Me Now")
        #expect(TextCase.sentence.apply(to: "HELLO THERE. BYE") == "Hello there. Bye")
    }

    @Test func garbledText() {
        // "Кино" saved as Windows-1251 and read as Latin-1.
        let garbled = String(data: "Кино".data(using: .windowsCP1251)!, encoding: .isoLatin1)!
        #expect(TextRepair.cyrillic.apply(to: garbled) == "Кино")
        #expect(TextRepair.cyrillic.apply(to: "Kino") == "Kino")
        #expect(TextRepair.cyrillic.apply(to: "Кино") == "Кино")
    }

    @Test func names() {
        #expect(FileNaming.sanitize("AC/DC: Live?") == "AC-DC- Live-")
        #expect(FileNaming.sanitize("..Hidden. ") == "Hidden")
        #expect(FileNaming.sanitize(String(repeating: "あ", count: 200)).utf8.count <= 230)
        #expect(TextTools.splitFeaturing("Song (feat. Someone)")?.guest == "Someone")
        #expect(TextTools.splitFeaturing("Defeat") == nil)
    }

    @Test(arguments: [
        ("artist:ac/dc", true), ("year>=1980", true), ("year<1980", false), ("-together", false), ("missing:composer", true),
        ("has:title", true), ("missing:artwork", true), ("zeppelin OR together", true), ("\"come together\"", true), ("title=come", false),
        ("nothing", false), ("", true),
    ])
    func filter(_ query: String, _ expected: Bool) { #expect(FilterQuery(query).matches(item) == expected, "\(query)") }
}

@Suite struct BatchTests {
    func run(_ steps: [BatchStep], _ items: [AudioItem]) -> [AudioItem] { BatchRunner.run(steps, on: items) }

    @Test func renameIntoFoldersAndTwice() {
        let item = Fixture.item("/Music/x.mp3", [.title: "Back/Black", .artist: "AC/DC", .track: "1"])
        let steps: [BatchStep] = [.rename(pattern: "%artist%/$num(%track%,2) %title%")]
        var result = run(steps, [item])[0]
        #expect(result.currentURL.path == "/Music/AC-DC/01 Back-Black.mp3")
        // After saving, the same rename changes nothing.
        result = Fixture.item("/Music/AC-DC/01 Back-Black.mp3", [.title: "Back/Black", .artist: "AC/DC", .track: "1"])
        #expect(!run(steps, [result])[0].isRenamed)
    }

    @Test func duplicateNamesGetNumbers() {
        let items = [Fixture.item("/Music/a.mp3", [.title: "Same"]), Fixture.item("/Music/b.mp3", [.title: "same"])]
        #expect(run([.rename(pattern: "%title%")], items).map(\.fileName) == ["Same.mp3", "same (2).mp3"])
    }

    @Test func emptyNamesAreSkipped() {
        #expect(!run([.rename(pattern: "%title%")], [Fixture.item()])[0].isRenamed)
    }

    @Test func numbering() {
        var options = BatchStep.NumberOptions()
        options.padding = 2
        let items = ["/A/1.mp3", "/A/2.mp3", "/B/1.mp3"].map { Fixture.item($0) }
        let result = run([.number(options)], items)
        #expect(result.map { $0.text(.track) } == ["01", "02", "01"])
        #expect(result.map { $0.text(.trackTotal) } == ["2", "2", "1"])
    }

    @Test func textSteps() {
        let item = Fixture.item("/A/a.mp3", [.title: "  my_song  (feat. Guest) ", .artist: "Main", .genre: "Rock;Pop"])
        var clean = BatchStep.CleanOptions()
        clean.underscoresToSpaces = true
        let result = run([.cleanUp(clean), .featuring(.artist), .changeCase(fields: [.title], style: .title), .splitValues(field: .genre, separator: ";"),
                          .setField(field: .albumArtist, pattern: "$upper(%artist%)", onlyIfEmpty: true),
                          .replace(fields: [.albumArtist], find: "main", with: "$0!", isRegex: false, matchCase: false)], [item])[0]
        #expect(result.text(.title) == "My Song")
        #expect(result.text(.artist) == "Main feat. Guest")
        #expect(result[.genre] == ["Rock", "Pop"])
        #expect(result.text(.albumArtist) == "$0! FEAT. GUEST")
    }

    @Test func copyingAFieldKeepsAllValues() {
        var item = Fixture.item()
        item.set(.artist, ["A", "B"])
        #expect(run([.setField(field: .albumArtist, pattern: "%artist%", onlyIfEmpty: false)], [item])[0][.albumArtist] == ["A", "B"])
    }

    @Test func folderArtwork() throws {
        let url = try Fixture.copy("xing.mp3")
        try Fixture.picture(300).write(to: url.deletingLastPathComponent().appendingPathComponent("Cover.jpg"))
        let result = run([.artworkFromFolder(onlyMissing: true), .resizeArtwork(maxPixels: 100)], [try TagStore.read(url)])[0]
        #expect(result.artworkSummary.width == 100)
    }

    @Test(arguments: BatchStep.Kind.allCases) func stepsSurviveSaving(_ kind: BatchStep.Kind) throws {
        let action = SavedAction(name: "x", steps: [kind.defaultStep])
        #expect(try JSONDecoder().decode(SavedAction.self, from: JSONEncoder().encode(action)) == action)
        #expect(kind.defaultStep.kind == kind)
    }

    @Test func largeBatchIsQuick() {
        let items = (0..<10_000).map { Fixture.item("/A/\($0).mp3", [.title: "song number \($0)", .artist: "someone", .track: "\($0)"]) }
        let start = ContinuousClock.now
        let result = run([.changeCase(fields: [], style: .title), .rename(pattern: "$num(%track%,5) %title%")], items)
        let time = ContinuousClock.now - start
        #expect(result[9999].fileName == "09999 Song Number 9999.mp3")
        #expect(time < .seconds(15), "took \(time)")
        print("10,000-file batch: \(time)")
    }
}

@Suite struct ExportTests {
    @Test func csvRoundTrip() throws {
        let item = Fixture.item("/Music/a.mp3", [.title: "He said \"hi\", ok", .artist: "=1+1"])
        let data = try Exporter.export([item], as: .csv, fields: [.title, .artist, .album])
        let plain = Fixture.item("/Music/a.mp3")
        let back = try Exporter.applyCSV(data, to: [plain])
        #expect(back.first?.text(.title) == "He said \"hi\", ok")
        #expect(back.first?.text(.artist) == "=1+1")
        #expect(try Exporter.applyCSV(data, to: [item]).isEmpty)
    }

    @Test func otherFormats() throws {
        let item = Fixture.item("/Music/Sub/a.mp3", [.title: "<T>", .artist: "A"])
        let list = URL(fileURLWithPath: "/Music/list.m3u8")
        #expect(String(decoding: try Exporter.export([item], as: .m3u, fields: [], to: list), as: UTF8.self) == "#EXTM3U\n#EXTINF:200,A - <T>\nSub/a.mp3\n")
        #expect(String(decoding: try Exporter.export([item], as: .html, fields: [.title]), as: UTF8.self).contains("&lt;T&gt;"))
        #expect(String(decoding: try Exporter.export([item], as: .text, fields: [], pattern: "%artist%"), as: UTF8.self) == "A\n")
        #expect(try JSONSerialization.jsonObject(with: Exporter.export([item], as: .json, fields: [])) is [[String: Any]])
    }

    @Test func semicolonFilesFromOtherApps() throws {
        let csv = "File Name;Title;Year\r\na.mp3;\"New; title\";2001\r\nzzz.mp3;x;1\r\n"
        let back = try Exporter.applyCSV(Data(csv.utf8), to: [Fixture.item("/Music/a.mp3")])
        #expect(back.count == 1)
        #expect(back[0].text(.title) == "New; title")
        #expect(back[0].text(.date) == "2001")
    }
}

@Suite struct LookupTests {
    static let release = Data(#"""
    {"id":"11111111-1111-1111-1111-111111111111","title":"Album","date":"2001-02-03","country":"GB","barcode":"123","status":"Official",
     "artist-credit":[{"name":"A","joinphrase":" & ","artist":{"id":"a1","name":"A","sort-name":"A, The"}},{"name":"B","artist":{"id":"b1","name":"B","sort-name":"B"}}],
     "label-info":[{"catalog-number":"CAT 1","label":{"name":"Label"}}],
     "release-group":{"id":"g1","primary-type":"Album","first-release-date":"1999","genres":[{"name":"trip hop","count":3},{"name":"rock","count":9}]},
     "media":[{"position":1,"format":"CD","track-count":2,"tracks":[
       {"id":"t1","position":1,"title":"First","length":200000,"recording":{"id":"r1","title":"First","isrcs":["ISRC1"],"relations":[
          {"type":"producer","artist":{"name":"Prod"}},{"type":"performance","work":{"id":"w","title":"First","relations":[{"type":"composer","artist":{"name":"Comp"}}]}}]}},
       {"id":"t2","position":2,"title":"Second","length":100000,"recording":{"id":"r2","title":"Second"}}]}]}
    """#.utf8)

    @Test func parsesARelease() throws {
        let release = try MusicBrainz.parseRelease(Self.release)
        #expect(release.summary.artist == "A & B")
        #expect(release.summary.trackCount == 2)
        let first = release.tracks[0].fields
        #expect(first[.producer] == ["Prod"])
        #expect(first[.composer] == ["Comp"])
        #expect(first[.genre] == ["Rock", "Trip Hop"])
        #expect(first[.isrc] == ["ISRC1"])
        #expect(first[.trackTotal] == ["2"])
        #expect(first[.musicBrainzTrack] == ["r1"])
        #expect(release.tracks[1].fields[.producer] == nil)
    }

    @Test func matchesShuffledFilesByTitleAndLength() throws {
        let tracks = try MusicBrainz.parseRelease(Self.release).tracks
        let items = [Fixture.item("/x/02 second.mp3", duration: 101), Fixture.item("/x/01 - A - First.mp3", duration: 199), Fixture.item("/x/unrelated thing.mp3", duration: 900)]
        let matches = TrackMatcher.match(items, to: tracks)
        #expect(matches[items[0].id] == "t2")
        #expect(matches[items[1].id] == "t1")
        #expect(matches[items[2].id] == nil)
    }

    @Test func searchTextIsEscapedAndLinksAreRecognised() {
        #expect(MusicBrainz.escape("AC/DC (live)") == #"AC\/DC \(live\)"#)
        #expect(MusicBrainz.releaseID(in: "https://musicbrainz.org/release/11111111-1111-1111-1111-11111111111A") == "11111111-1111-1111-1111-11111111111a")
    }

    @Test func lyricsPreferTheMatchingLength() {
        let data = Data(#"[{"plainLyrics":"long","duration":400},{"syncedLyrics":"[00:01.00] short","plainLyrics":null,"duration":200},{"plainLyrics":null}]"#.utf8)
        #expect(LyricsService.best(data, duration: 201)?.plain == "short")
        #expect(LyricsService.best(Data("[]".utf8), duration: 1) == nil)
    }
}

@Suite struct FastSearchTests {
    /// The shortcut for plain text has to agree with Foundation's search.
    @Test func agreesWithFoundation() {
        let texts = ["", "a", "Teardrop", "AC/DC", "Beyoncé", "[live] @home", "`{x}~", "aab", "Mezzanine\0x", "Straße", "K\u{212A}"]
        let parts = ["", "a", "TEAR", "drop", "ac/d", "beyonce", "[LIVE", "{X", "@HOME", "ab", "aabb", "é", "strasse", "k", "\0"]
        for text in texts {
            for part in parts {
                let expected = text.range(of: part, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                #expect(FilterQuery.contains(text, part) == expected, "\(text) / \(part)")
            }
        }
    }
}
