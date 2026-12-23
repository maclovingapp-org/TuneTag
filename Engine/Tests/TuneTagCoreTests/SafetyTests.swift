import Foundation
import Testing
@testable import TuneTagCore

@Suite struct SafetyTests {
    @Test func finderMetadataAndDatesSurvive() throws {
        let url = try Fixture.copy("silence-44-s.flac")
        let old = Date(timeIntervalSince1970: 1_000_000_000)
        try FileManager.default.setAttributes([.creationDate: old, .modificationDate: old, .posixPermissions: 0o640], ofItemAtPath: url.path)
        #expect(setxattr(url.path, "com.example.note", "hi", 2, 0, 0) == 0)
        var item = try TagStore.read(url)
        item.set(.title, "x")
        var settings = WriteSettings()
        settings.preserveModificationDate = true
        _ = try TagStore.save(item, settings: settings)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect(attributes[.creationDate] as? Date == old)
        #expect(attributes[.modificationDate] as? Date == old)
        #expect(attributes[.posixPermissions] as? Int == 0o640)
        #expect(getxattr(url.path, "com.example.note", nil, 0, 0, 0) == 2)
    }

    @Test func failedSaveLeavesTheFileAlone() throws {
        let url = try Fixture.copy("silence-44-s.flac")
        let before = try Data(contentsOf: url)
        var item = try TagStore.read(url)
        item.set(.title, "x")
        item.info.duration = 999 // pretend the result won't match
        #expect(throws: TuneTagError.self) { try TagStore.save(item, settings: WriteSettings()) }
        #expect(try Data(contentsOf: url) == before)
        #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path).count == 1, "no leftover copy")
    }

    @Test func readOnlyFilesAreRefused() throws {
        let url = try Fixture.copy("xing.mp3")
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
        var item = try TagStore.read(url)
        item.set(.title, "x")
        #expect(throws: TuneTagError.self) { try TagStore.save(item, settings: WriteSettings()) }
    }

    @Test func swapCaseChangeAndConflicts() throws {
        let folder = try Fixture.temporaryFolder()
        let a = try Fixture.copy("xing.mp3", as: "a.mp3", in: folder), b = try Fixture.copy("empty1s.aac", as: "b.mp3", in: folder)
        let c = try Fixture.copy("xing.mp3", as: "case.mp3", in: folder)
        let dataA = try Data(contentsOf: a), dataB = try Data(contentsOf: b)
        let ids = [UUID(), UUID(), UUID()]
        let results = FileNaming.perform([
            .init(id: ids[0], from: a, to: b), .init(id: ids[1], from: b, to: a),
            .init(id: ids[2], from: c, to: folder.appendingPathComponent("CASE.mp3")),
        ])
        for id in ids { #expect(throws: Never.self) { try results[id]!.get() } }
        #expect(try Data(contentsOf: b) == dataA)
        #expect(try Data(contentsOf: a) == dataB)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["CASE.mp3", "a.mp3", "b.mp3"])

        let blocked = FileNaming.perform([.init(id: ids[0], from: a, to: folder.appendingPathComponent("CASE.mp3"))])
        #expect(throws: TuneTagError.self) { try blocked[ids[0]]!.get() }
        #expect(FileManager.default.fileExists(atPath: a.path))
    }

    @Test func historyPutsTagsArtworkAndNamesBack() throws {
        let store = HistoryStore(folder: try Fixture.temporaryFolder())
        let url = try Fixture.copy("silence-44-s.flac", as: "old.flac")
        var first = try TagStore.read(url)
        first.set(.title, "Before")
        first.setArtwork([Artwork(data: Fixture.picture())])
        _ = try TagStore.save(first, settings: WriteSettings())

        var item = try TagStore.read(url)
        item.set(.title, "After")
        item.set(.composer, "New")
        item.setArtwork([])
        let newURL = url.deletingLastPathComponent().appendingPathComponent("new.flac")
        let record = try store.record(for: item, newURL: newURL)
        _ = try TagStore.save(item, settings: WriteSettings())
        _ = FileNaming.perform([.init(id: item.id, from: url, to: newURL)])
        try store.save(.init(records: [record]))

        let entry = try #require(store.entries().first)
        #expect(store.restore(entry, settings: WriteSettings()).isEmpty)
        let back = try TagStore.read(url)
        #expect(back.text(.title) == "Before")
        #expect(back.text(.composer).isEmpty)
        #expect(back.savedArtwork.width == 64)
        #expect(store.entries().first?.restored == true)
        store.prune(olderThan: 0)
        #expect(store.entries().isEmpty)
        #expect(store.byteCount == 0)
    }
}
