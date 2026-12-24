import AppKit
import TuneTagCore

extension AppModel {
    // MARK: Opening

    /// Adds files now, or as soon as the current work is done.
    func open(_ urls: [URL]) {
        openQueue += urls
        guard openQueue.count == urls.count else { return }
        Task {
            while !openQueue.isEmpty {
                // Finder may send a large selection in several parts.
                while isBusy { try? await Task.sleep(for: .milliseconds(100)) }
                let batch = openQueue
                await add(batch)
                openQueue.removeFirst(batch.count)
            }
        }
    }

    func add(_ urls: [URL]) async {
        guard !isBusy else { return }
        progress = WorkProgress(label: "Finding files", total: 0)
        defer { progress = nil }
        let deep = settings.includeSubfolders
        let found = await Task.detached { SupportedFormats.files(in: urls, includeSubfolders: deep) }.value
        let new = found.filter { !contains($0) }
        guard !new.isEmpty else {
            if found.isEmpty { show("No audio files TuneTag can read were found there.", symbol: "exclamationmark.triangle.fill") }
            else {
                // Already open: select them instead of doing nothing.
                let wanted = Set(found.map(\.path))
                sidebar = .all
                selection = Set(items.filter { wanted.contains($0.url.path) }.map(\.id))
            }
            return
        }
        progress = WorkProgress(label: "Reading", total: new.count)
        var problems: [Problem] = []
        var batch: [AudioItem] = []
        await Self.inOrder(new, { url in Result { try TagStore.read(url) } }) { url, result in
            switch result {
            case .success(let item): batch.append(item)
            case .failure(let error): problems.append(Problem(file: url.lastPathComponent, message: error.localizedDescription))
            }
            self.progress?.done += 1
            // Show files as they arrive without redrawing for each one.
            if batch.count >= Self.batchSize(shown: self.items.count) { self.append(batch); batch = [] }
        }
        if sidebar == .history { sidebar = .all }
        append(batch)
        NSDocumentController.shared.noteNewRecentDocumentURL(urls[0])
        report(problems.count == 1 ? "1 file couldn’t be read" : "\(problems.count) files couldn’t be read", problems)
    }

    /// Every batch recounts the whole list, so batches grow with it.
    static func batchSize(shown: Int) -> Int { max(250, shown / 2) }

    /// Reads files again from disk. Files with unsaved changes keep them.
    func reload(_ targets: [AudioItem]) async {
        guard !isBusy, !targets.isEmpty else { return }
        progress = WorkProgress(label: "Reading", total: targets.count)
        defer { progress = nil }
        var updated: [AudioItem] = [], gone = Set<UUID>()
        await Self.inOrder(targets.filter { !$0.isDirty }, { item in (try? TagStore.read(item.url)) }) { old, new in
            self.progress?.done += 1
            guard let new else { gone.insert(old.id); return }
            updated.append(AudioItem(id: old.id, url: new.url, fields: new.savedFields, artwork: new.savedArtwork, info: new.info,
                                     fileSize: new.fileSize, modified: new.modified))
        }
        replace(updated)
        if !gone.isEmpty { remove(gone) }
    }

    // MARK: Saving

    /// Writes pending changes. Returns whether every file was saved.
    @discardableResult
    func save(_ targets: [AudioItem]) async -> Bool {
        let targets = targets.filter(\.isDirty)
        guard !isBusy, !targets.isEmpty else { return targets.isEmpty }
        progress = WorkProgress(label: "Saving", total: targets.count)
        defer { progress = nil }
        player.stop()

        var problems: [Problem] = []
        var records: [UUID: HistoryStore.Record] = [:]
        var saved: [UUID: AudioItem] = [:]
        var lost: [TagField: Int] = [:]
        let settings = settings.writing, history = history
        // The old tags are stored first, so even a save that's cut short can be put back.
        await Self.inOrder(targets, { item in Result { try history.record(for: item, newURL: item.currentURL) } }) { item, result in
            switch result {
            case .success(let record): records[item.id] = record
            case .failure(let error): problems.append(Problem(file: item.url.lastPathComponent, message: error.localizedDescription))
            }
        }
        var entry = HistoryStore.Entry(records: targets.compactMap { records[$0.id] })
        do { try history.save(entry) } catch {
            report("Nothing was saved", [Problem(file: "History", message: "The old tags couldn’t be stored, so no file was changed. \(error.localizedDescription)")])
            return false
        }

        await Self.inOrder(targets.filter { records[$0.id] != nil }, { item in Result { try TagStore.save(item, settings: settings) } }) { item, result in
            self.progress?.done += 1
            switch result {
            case .success(let outcome):
                saved[item.id] = outcome.item
                for field in outcome.notStored { lost[field, default: 0] += 1 }
            case .failure(let error):
                records[item.id] = nil
                problems.append(Problem(file: item.url.lastPathComponent, message: error.localizedDescription))
            }
        }

        // Names last, all together, so files can trade names.
        let moves = targets.compactMap { item in
            saved[item.id] != nil && item.isRenamed ? FileNaming.Move(id: item.id, from: item.url, to: item.edits.destination!) : nil
        }
        let results = await Task.detached { FileNaming.perform(moves) }.value
        for move in moves {
            guard var item = saved[move.id] else { continue }
            switch results[move.id] {
            case .success(let url):
                item.url = url
                item.edits.destination = nil
                records[move.id]?.path = url.path
            case .failure(let error):
                problems.append(Problem(file: move.from.lastPathComponent, message: error.message))
                records[move.id]?.path = move.from.path
                if targets.first(where: { $0.id == move.id })?.tagsChanged != true { records[move.id] = nil }
            case nil: break
            }
            saved[move.id] = item
        }

        // Keep only what really changed.
        entry.records = targets.compactMap { records[$0.id] }
        if entry.records.isEmpty { history.delete(entry.id) } else { try? history.save(entry) }
        // Saved values are the new baseline, so older undo steps no longer apply. History covers going back.
        undo.removeAllActions()
        replace(Array(saved.values))
        remember(entry)

        for (field, count) in lost.sorted(by: { $0.key < $1.key }) {
            problems.append(Problem(file: field == TagField("ARTWORK") ? "Artwork" : field.title,
                                    message: count == 1 ? "1 file’s format can’t store this field." : "\(count) files’ formats can’t store this field."))
        }
        if !saved.isEmpty { show(saved.count == 1 ? "Saved 1 file" : "Saved \(saved.count) files", historyEntry: entry.records.isEmpty ? nil : entry.id) }
        report("Some changes weren’t saved", problems)
        return problems.isEmpty
    }

    // MARK: History

    func reloadHistory() {
        historyChanges += 1
        historyEntries = history.entries()
    }

    /// Reads the history in the background; there can be thousands of files in it.
    func loadHistory() async {
        let history = history, before = historyChanges
        let entries = await Task.detached { history.entries() }.value
        // Something was saved or deleted meanwhile, so what was read is already old.
        if historyChanges == before { historyEntries = entries } else { reloadHistory() }
    }

    /// Shows a save that was just stored without reading all the others again.
    private func remember(_ entry: HistoryStore.Entry) {
        historyChanges += 1
        historyEntries.removeAll { $0.id == entry.id }
        if !entry.records.isEmpty { historyEntries.insert(entry, at: 0) }
    }

    func restore(_ entry: HistoryStore.Entry) async {
        guard !isBusy else { return }
        let paths = Set(entry.records.map(\.path))
        guard !items.contains(where: { paths.contains($0.url.path) && $0.isDirty }) else {
            return show("Save or revert the unsaved changes to these files first.", symbol: "exclamationmark.triangle.fill")
        }
        progress = WorkProgress(label: "Restoring", total: 0)
        player.stop()
        let history = history, settings = settings.writing
        let problems = await Task.detached { history.restore(entry, settings: settings).map { ($0.path, $0.message) } }.value
        progress = nil

        // Follow files back to their old names.
        var moved: [AudioItem] = []
        let open = Dictionary(items.map { ($0.url.path, $0) }, uniquingKeysWith: { first, _ in first })
        for record in entry.records {
            guard var item = open[record.path] else { continue }
            if !FileManager.default.fileExists(atPath: record.path) { item.url = URL(fileURLWithPath: record.oldPath) }
            moved.append(item)
        }
        undo.removeAllActions()
        replace(moved)
        await reload(moved)
        await loadHistory()
        let restored = entry.records.count - problems.count
        if restored > 0 { show(restored == 1 ? "Restored 1 file" : "Restored \(restored) files", symbol: "arrow.uturn.backward.circle.fill") }
        report("Some files couldn’t be restored", problems.map { Problem(file: URL(fileURLWithPath: $0.0).lastPathComponent, message: $0.1) })
    }

    func deleteHistory() {
        guard !isBusy else { return NSSound.beep() }
        history.prune(olderThan: 0)
        reloadHistory()
    }

    // MARK: Finder

    func reveal(_ targets: [AudioItem]) {
        if !targets.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(targets.map(\.url)) }
    }

    // MARK: Parallel work

    /// Runs file work a few at a time off the main thread and hands results back in order.
    static func inOrder<Input: Sendable, Output: Sendable>(
        _ inputs: [Input], _ work: @escaping @Sendable (Input) -> Output, _ receive: (Input, Output) -> Void
    ) async {
        let width = max(2, min(6, ProcessInfo.processInfo.activeProcessorCount - 2))
        await withTaskGroup(of: (Int, Output).self) { group in
            var next = 0, expected = 0
            var waiting: [Int: Output] = [:]
            func start() {
                guard next < inputs.count else { return }
                let index = next, input = inputs[index]
                next += 1
                group.addTask { (index, autoreleasepool { work(input) }) }
            }
            for _ in 0..<width { start() }
            while let (index, output) = await group.next() {
                waiting[index] = output
                while let ready = waiting.removeValue(forKey: expected) {
                    receive(inputs[expected], ready)
                    expected += 1
                }
                start()
            }
        }
    }
}
