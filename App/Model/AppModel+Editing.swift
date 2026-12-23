import AppKit
import TuneTagCore

extension AppModel {
    /// Every edit goes through here: it changes the pending values and can be undone. Nothing is written to disk.
    func edit(_ targets: [AudioItem], name: String, _ change: (inout AudioItem) -> Void) {
        // Views may hold an older copy of a file, so the change is made to the current one.
        commit(targets.compactMap { target in
            guard var item = item(target.id) else { return nil }
            change(&item)
            return item
        }, name: name)
    }

    func commit(_ updated: [AudioItem], name: String) {
        // Files being read or saved right now would overwrite the edit.
        guard !isBusy else { return NSSound.beep() }
        var before: [UUID: ItemEdits] = [:]
        var changed: [AudioItem] = []
        for item in updated {
            guard let current = self.item(item.id), current.edits != item.edits else { continue }
            before[item.id] = current.edits
            changed.append(item)
        }
        guard !changed.isEmpty else { return }
        replace(changed)
        registerUndo(before, name: name)
    }

    private func registerUndo(_ edits: [UUID: ItemEdits], name: String) {
        undo.beginUndoGrouping()
        defer { undo.endUndoGrouping() }
        undo.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                let updated = edits.compactMap { id, old -> AudioItem? in
                    guard var item = model.item(id) else { return nil }
                    item.restore(old)
                    return item
                }
                model.commit(updated, name: name)
            }
        }
        undo.setActionName(name)
    }

    func set(_ field: TagField, _ text: String, on targets: [AudioItem]) {
        let values = field.kind == .long ? [text] : text.components(separatedBy: AudioItem.separator)
        edit(targets, name: "Change \(field.title)") { $0.set(field, values) }
    }

    /// Renames on Save. Typing the extension is optional, and it never changes.
    func setFileName(_ name: String, on item: AudioItem) {
        var base = name
        let ext = "." + item.url.pathExtension
        if base.lowercased().hasSuffix(ext.lowercased()) { base.removeLast(ext.count) }
        base = FileNaming.sanitize(base, replacement: settings.nameReplacement)
        guard !base.isEmpty, base != item.baseName else { return }
        let destination = FileNaming.resolve([(item: item, path: item.folder.appendingPathComponent(base))])[item.id]
        edit([item], name: "Rename") { $0.edits.destination = destination?.path == item.url.path ? nil : destination }
    }

    func setRating(_ stars: Int, on targets: [AudioItem]) {
        edit(targets, name: "Change Rating") { $0.set(.rating, stars == 0 ? "" : String(stars * 20)) }
    }

    func revert(_ targets: [AudioItem]) { edit(targets, name: "Revert Changes") { $0.revert() } }

    // MARK: Artwork

    func setArtwork(_ pictures: [Artwork], on targets: [AudioItem], name: String = "Change Artwork") {
        let limit = settings.artworkLimit
        let ready = limit > 0 ? pictures.map { ArtworkTools.resized($0, maxPixels: limit) } : pictures
        edit(targets.filter(\.info.supportsPictures), name: name) { $0.setArtwork(ready) }
    }

    /// Replaces the front cover and keeps other pictures.
    func setCover(_ data: Data, on targets: [AudioItem]) {
        guard ArtworkTools.isImage(data) else { return show("That file isn’t a picture.", symbol: "exclamationmark.triangle.fill") }
        var cover = Artwork(data: data)
        // Players expect JPEG or PNG, so anything else (HEIC, WebP, TIFF) is converted.
        cover = ArtworkTools.resized(cover, maxPixels: settings.artworkLimit > 0 ? settings.artworkLimit : 100_000)
        edit(targets.filter(\.info.supportsPictures), name: "Change Artwork") { item in
            let others = item.artworkSummary.count > 1 ? self.pictures(of: item).filter { $0.kind != Artwork.frontCover } : []
            item.setArtwork([cover] + others)
        }
    }

    func pictures(of item: AudioItem) -> [Artwork] {
        item.edits.artwork ?? (item.artworkSummary.count > 0 ? (try? TagStore.readArtwork(item.url)) ?? [] : [])
    }

    func saveArtwork(of item: AudioItem, to url: URL) {
        guard let cover = pictures(of: item).first else { return }
        do { try cover.data.write(to: url, options: .atomic) }
        catch { show(error.localizedDescription, symbol: "exclamationmark.triangle.fill") }
    }

    // MARK: Copy and paste tags

    static let tagsType = NSPasteboard.PasteboardType("com.macloving.tunetag.tags")

    func copyTags() {
        let list = selectedItems.map { Dictionary(uniqueKeysWithValues: $0.edits.fields.map { ($0.key.key, $0.value) }) }
        guard !list.isEmpty, let data = try? JSONEncoder().encode(list) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: Self.tagsType)
        show(list.count == 1 ? "Tags copied" : "Tags of \(list.count) files copied", symbol: "doc.on.doc")
    }

    /// One set of tags goes to every selected file; several are paired in list order.
    func pasteTags() {
        guard let data = NSPasteboard.general.data(forType: Self.tagsType),
              let list = try? JSONDecoder().decode([[String: [String]]].self, from: data), !list.isEmpty else { return }
        let targets = selectedItems
        guard list.count == 1 || list.count == targets.count else {
            return show("You copied \(list.count) files, but \(targets.count) are selected.", symbol: "exclamationmark.triangle.fill")
        }
        commit(targets.enumerated().map { index, item in
            var item = item
            for (key, values) in list[list.count == 1 ? 0 : index] { item.set(TagField(key), values) }
            return item
        }, name: "Paste Tags")
    }

    // MARK: Messages

    func show(_ text: String, symbol: String = "checkmark.circle.fill", historyEntry: UUID? = nil) {
        notice = Notice(text: text, symbol: symbol, historyEntry: historyEntry)
    }

    func report(_ title: String, _ problems: [Problem]) {
        if !problems.isEmpty { sheet = .problems(ProblemReport(title: title, problems: problems)) }
    }
}
