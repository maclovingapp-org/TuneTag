import AppKit
import Testing
@testable import TuneTagCore


/// A model on temporary copies of the engine's sample files, with its own settings and history.
@MainActor
final class Sandbox {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TuneTagTests-\(UUID().uuidString)", isDirectory: true)
    let suite = "TuneTagTests-\(UUID().uuidString)"
    let model: AppModel

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        model = AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), history: HistoryStore(folder: folder.appendingPathComponent("History")))
    }
    isolated deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    static func fixture(_ name: String) -> URL { Bundle(for: Sandbox.self).resourceURL!.appendingPathComponent("Fixtures/\(name)") }

    @discardableResult
    func copy(_ sample: String, as name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.fixture(sample), to: url)
        return url
    }

    /// Adds `count` files titled Song 1, Song 2 and so on.
    func songs(_ count: Int) async throws -> [AudioItem] {
        var urls: [URL] = []
        for index in 1...count { urls.append(try copy(index.isMultiple(of: 2) ? "xing.mp3" : "silence-44-s.flac", as: "file \(index).\(index.isMultiple(of: 2) ? "mp3" : "flac")")) }
        await model.add(urls)
        model.edit(model.items, name: "Setup") { item in
            for field in item.edits.fields.keys { item.set(field, []) }
            item.setArtwork([])
            item.set(.title, "Song \(item.baseName.dropFirst(5))")
            item.set(.artist, "Artist")
        }
        await model.save(model.changedItems)
        return model.items
    }
}

@Suite @MainActor struct ModelTests {
    @Test func editsWaitForSaveAndUndoInSteps() async throws {
        let box = try Sandbox(), model = box.model
        let song = try await box.songs(1)[0]
        #expect(model.changedCount == 0)
        model.set(.title, "One", on: [song])
        model.set(.album, "Two", on: [song])   // `song` is an old copy; the first edit must survive
        #expect(model.items[0].text(.title) == "One" && model.items[0].text(.album) == "Two")
        #expect(try TagStore.read(song.url).text(.title) == "Song 1")
        #expect(model.changedCount == 1)
        model.undo.undo()
        #expect(model.items[0].text(.album) == "" && model.items[0].text(.title) == "One")
        model.undo.undo()
        #expect(model.items[0].text(.title) == "Song 1" && model.changedCount == 0)
        model.undo.redo()
        #expect(model.items[0].text(.title) == "One")
    }

    @Test func shortenFilesCanBeRenamed() async throws {
        let box = try Sandbox(), model = box.model
        let url = try box.copy("2sec-silence.shn", as: "old.shn")
        await model.add([url])
        model.setFileName("new.shn", on: model.items[0])
        #expect(await model.save(model.changedItems))
        #expect(model.items[0].url.lastPathComponent == "new.shn" && FileManager.default.fileExists(atPath: model.items[0].url.path))
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func saveWritesRenamesAndHistoryPutsItBack() async throws {
        let box = try Sandbox(), model = box.model
        let songs = try await box.songs(3)
        model.set(.genre, "Jazz", on: songs)
        // Two files trade names.
        let first = songs[0].url, third = songs[2].url
        model.edit([songs[0]], name: "Rename") { $0.edits.destination = third }
        model.edit([songs[2]], name: "Rename") { $0.edits.destination = first }
        #expect(await model.save(model.changedItems))
        #expect(model.changedCount == 0 && !model.undo.canUndo)
        #expect(try TagStore.read(first).text(.title) == "Song 3")
        #expect(try TagStore.read(third).text(.title) == "Song 1")
        #expect(try TagStore.read(first).text(.genre) == "Jazz")
        let entry = try #require(model.historyEntries.first)
        #expect(entry.fileCount == 3 && model.notice?.historyEntry == entry.id)

        await model.restore(entry)
        #expect(try TagStore.read(first).text(.title) == "Song 1")
        #expect(try TagStore.read(third).text(.title) == "Song 3")
        #expect(try TagStore.read(first).text(.genre) == "")
        #expect(model.items.map { $0.text(.title) }.sorted() == ["Song 1", "Song 2", "Song 3"])
        #expect(model.items.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) })
        for item in model.items { #expect(try TagStore.read(item.url).text(.title) == item.text(.title)) }
        #expect(model.historyEntries.first { $0.id == entry.id }?.restored == true)
    }

    @Test func aFileThatCantBeSavedKeepsItsChanges() async throws {
        let box = try Sandbox(), model = box.model
        let songs = try await box.songs(2)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: songs[0].url.path)
        model.set(.album, "New", on: songs)
        #expect(await model.save(model.changedItems) == false)
        #expect(model.item(songs[0].id)!.isDirty && !model.item(songs[1].id)!.isDirty)
        guard case .problems(let report) = model.sheet else { Issue.record("no problem list"); return }
        #expect(report.problems.count == 1)
        #expect(model.historyEntries.first?.fileCount == 1)
    }

    @Test func nothingIsWrittenWhenHistoryCantBeStored() async throws {
        let box = try Sandbox()
        let url = try box.copy("xing.mp3", as: "a.mp3")
        let blocker = box.folder.appendingPathComponent("blocked")
        try Data().write(to: blocker)
        let model = AppModel(settings: box.model.settings, history: HistoryStore(folder: blocker))
        await model.add([url])
        let before = try Data(contentsOf: url)
        model.set(.title, "X", on: model.items)
        #expect(await model.save(model.changedItems) == false)
        #expect(try Data(contentsOf: url) == before)
        #expect(model.changedCount == 1)
    }

    @Test func sidebarSearchAndSorting() async throws {
        let box = try Sandbox(), model = box.model
        let songs = try await box.songs(11)
        model.sort = [SortKey(column: TableColumn(TagField.title))]
        #expect(model.visibleItems.map { $0.text(.title) } == (1...11).map { "Song \($0)" })
        model.toggleSort(TableColumn(TagField.title), adding: false)
        #expect(model.visibleItems.first?.text(.title) == "Song 11")
        model.toggleSort(TableColumn(TagField.title), adding: false)
        #expect(model.sort.isEmpty)
        model.search = "title:\"song 1\""
        #expect(model.visible.count == 3)
        model.search = ""
        model.sidebar = .check(.artwork)
        #expect(model.visible.count == 11)
        model.sidebar = .changed
        #expect(model.visible.isEmpty)
        model.set(.album, "A", on: [songs[4]])
        #expect(model.visible == [songs[4].id])
        model.sidebar = .all
        model.browse = .formats
        #expect(model.groups.map(\.count).reduce(0, +) == 11 && model.groups.count == 2)
        model.set(.title, "Song 1", on: songs.filter { $0.url.pathExtension == "flac" })
        #expect(model.checkCounts[.duplicates] == 6)
        // Values that are empty stay last in both directions.
        model.sort = [SortKey(column: TableColumn(TagField.album), ascending: false)]
        #expect(model.visible.first == songs[4].id)
        model.sort = [SortKey(column: TableColumn(TagField.album))]
        #expect(model.visible.first == songs[4].id)
    }

    @Test func artworkPasteAndRating() async throws {
        let box = try Sandbox(), model = box.model
        let songs = try await box.songs(2)
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 900, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                     isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        model.settings.artworkLimit = 500
        model.setCover(image.representation(using: .png, properties: [:])!, on: songs)
        #expect(model.items.allSatisfy { $0.artworkSummary.width == 500 })
        model.setCover(Data("not a picture".utf8), on: songs)
        #expect(model.items.allSatisfy { $0.artworkSummary.width == 500 })
        model.setRating(4, on: songs)
        #expect(await model.save(model.changedItems))
        for song in songs { #expect(try TagStore.read(song.url).stars == 4) }
        #expect(try TagStore.readArtwork(songs[0].url).count == 1)
        await model.restore(model.historyEntries[0])
        #expect(try TagStore.readArtwork(songs[0].url).isEmpty)
    }

    @Test func fileNamesAreCleanedAndNeverCollide() async throws {
        let box = try Sandbox(), model = box.model
        let songs = try await box.songs(3)   // 1 and 3 are FLAC
        model.setFileName("AC/DC: Live.flac", on: songs[0])
        #expect(model.items[0].fileName == "AC-DC- Live.flac")
        model.setFileName("file 1", on: songs[2])
        #expect(model.items[2].isRenamed)
        #expect(await model.save(model.changedItems))
        #expect(Set(model.items.map(\.url.path)).count == 3)
        #expect(model.items.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) })
    }

    @Test func addingTwiceSelectsAndBrokenFilesAreReported() async throws {
        let box = try Sandbox(), model = box.model
        let songs = try await box.songs(2)
        await model.add([songs[1].url])
        #expect(model.items.count == 2 && model.selection == [songs[1].id])
        let bad = box.folder.appendingPathComponent("bad.flac")
        try Data("hello".utf8).write(to: bad)
        await model.add([bad])
        #expect(model.items.count == 2)
        guard case .problems = model.sheet else { Issue.record("no problem list"); return }
    }

    @Test func reloadKeepsUnsavedChangesAndDropsMissingFiles() async throws {
        let box = try Sandbox(), model = box.model
        let songs = try await box.songs(3)
        model.set(.title, "Mine", on: [songs[0]])
        try FileManager.default.removeItem(at: songs[1].url)
        await model.reload(model.items)
        #expect(model.items.count == 2)
        #expect(model.item(songs[0].id)?.text(.title) == "Mine")
    }

    @Test func settingsAreRemembered() throws {
        let suite = "TuneTagTests-settings-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        settings.writing.id3Version = .v24
        settings.actions.append(SavedAction(name: "Mine", steps: [.removeArtwork]))
        settings.toggle(TableColumn(TagField.composer))
        settings.historyDays = 0
        settings.coverSize = .original
        let again = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        #expect(again.writing.id3Version == .v24 && again.actions.last?.name == "Mine")
        #expect(again.columns.last?.field == .composer && again.historyDays == 0 && again.coverSize == .original)
    }

    @Test func tenThousandFilesStayQuick() throws {
        let box = try Sandbox(), model = box.model
        let sample = try TagStore.read(Sandbox.fixture("xing.mp3"))
        model.append((0..<10_000).map { index in
            var item = AudioItem(id: UUID(), url: URL(fileURLWithPath: "/m/\(index % 700)/\(index).mp3"), fields: [:], artwork: sample.savedArtwork, info: sample.info,
                                 fileSize: 1, modified: .now)
            item.set(.title, "Song \(index)")
            item.set(.artist, "Artist \(index % 300)")
            return item
        })
        model.sort = [SortKey(column: TableColumn(TagField.title))]
        let time = ContinuousClock().measure { model.set(.album, "X", on: [model.items[5]]) }
        print("one edit among 10,000 files:", time)
        #expect(time < .seconds(1.5))
    }
}

/// Large libraries. The printed times are for comparing before and after a change.
@Suite @MainActor struct LargeLibraryTests {
    /// Time this thread worked, which other apps on the Mac don't change much.
    private func report(_ name: String, _ work: () -> Void) {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        work()
        print("PERF \(name): \((clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1_000_000) ms")
    }

    @Test func twentyThousandFiles() throws {
        let box = try Sandbox(), model = box.model
        var items: [AudioItem] = []
        for index in 0..<20_000 {
            var info = AudioInfo()
            info.duration = Double(120 + index % 400)
            items.append(AudioItem(url: URL(fileURLWithPath: "/Music/Artist \(index % 300)/Album \(index % 1500)/\(index).flac"), fields: [
                .title: ["Song \(index)"], .artist: ["Artist \(index % 300)"], .album: ["Album \(index % 1500)"], .track: ["\(index % 12 + 1)"],
                .genre: ["Rock", "Pop"], .date: ["2001-02-03"], .albumArtist: ["Artist \(index % 300)"],
            ], artwork: ArtworkSummary(), info: info))
        }
        // The app adds files as they are read, in batches.
        report("add") {
            var rest = items[...]
            while !rest.isEmpty {
                let count = AppModel.batchSize(shown: model.items.count)
                model.append(Array(rest.prefix(count)))
                rest = rest.dropFirst(count)
            }
        }
        #expect(model.items.count == 20_000)
        report("search") { model.search = "artist 12" }
        #expect(!model.visible.isEmpty && model.visible.count < 20_000)
        report("sort") { model.search = ""; model.toggleSort(TableColumn(TagField.title), adding: false) }
        report("one edit") { model.set(.title, "New", on: [items[5]]) }
        #expect(model.changedCount == 1)
    }

    @Test func historyOfLargeSaves() throws {
        let box = try Sandbox()
        for _ in 0..<10 {
            let records = (0..<5_000).map { HistoryStore.Record(path: "/Music/\($0).flac", oldPath: "/Music/\($0).flac", fields: ["TITLE": ["Old \($0)"]], newFields: ["TITLE": ["New \($0)"]]) }
            try box.model.history.save(.init(records: records))
        }
        report("history") { box.model.reloadHistory() }
        #expect(box.model.historyEntries.count == 10)
    }

    @Test func historyShowsASaveWithoutReadingEverythingAgain() async throws {
        let box = try Sandbox(), model = box.model
        let song = try await box.songs(1)[0]
        model.set(.title, "One", on: [song])
        await model.save(model.changedItems)
        let shown = model.historyEntries.map(\.id)
        #expect(shown.count == 2)
        await model.loadHistory()
        #expect(model.historyEntries.map(\.id) == shown)
        #expect(model.historyEntries.first?.records.first?.newFields["TITLE"] == ["One"])
    }
}
