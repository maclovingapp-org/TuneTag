import AppKit
import TuneTagCore
import UniformTypeIdentifiers

/// Commands that need a panel or the current window, used by both the menu bar and the window.
enum Commands {
    static func addFiles(_ model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.message = "Choose audio files or folders"
        panel.prompt = "Add"
        if panel.runModal() == .OK { model.open(panel.urls) }
    }

    static func addFolder(_ model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = model.settings.includeSubfolders ? "Choose folders. Subfolders are included." : "Choose folders"
        panel.prompt = "Add"
        if panel.runModal() == .OK { model.open(panel.urls) }
    }

    /// Finishes typing in a field, so its value counts.
    static func endEditing() { NSApp.keyWindow?.makeFirstResponder(nil) }

    static func save(_ model: AppModel, onlySelected: Bool = false) {
        endEditing()
        let targets = onlySelected ? model.selectedItems : model.changedItems
        Task { await model.save(targets) }
    }

    static func batch(_ kind: BatchStep.Kind, _ model: AppModel) {
        endEditing()
        guard !model.targets.isEmpty else { return }
        var step = kind.defaultStep
        switch kind {
        case .rename: if let recent = model.settings.recentNamePatterns.first { step = .rename(pattern: recent) }
        case .fromFileName: step = .fromFileName(pattern: NameParser.bestSuggestion(for: model.targets.map(\.currentURL)))
        default: break
        }
        model.sheet = .batch([step], name: nil)
    }

    static func choosePicture() -> Data? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose a picture"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return try? Data(contentsOf: url)
    }

    static func saveArtwork(of item: AudioItem, _ model: AppModel) {
        guard let cover = model.pictures(of: item).first else { return }
        let panel = NSSavePanel()
        panel.directoryURL = item.url.deletingLastPathComponent()
        panel.nameFieldStringValue = "cover.\(ArtworkTools.fileExtension(for: cover.mimeType))"
        if panel.runModal() == .OK, let url = panel.url { model.saveArtwork(of: item, to: url) }
    }

    static func importCSV(_ model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText]
        panel.message = "Choose a table with a Path or File Name column. Its other columns become tags."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let changed = try Exporter.applyCSV(Data(contentsOf: url), to: model.items)
            model.commit(changed, name: "Import Tags")
            model.show(changed.isEmpty ? "Nothing in the table differs from these files."
                : "Changed \(changed.count) \(changed.count == 1 ? "file" : "files"). Save to keep the changes.", symbol: "tablecells")
        } catch { model.show(error.localizedDescription, symbol: "exclamationmark.triangle.fill") }
    }

    /// Text fields keep their own undo; everything else uses the model's.
    static func undo(_ model: AppModel, redo: Bool = false) {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView, let manager = text.undoManager, redo ? manager.canRedo : manager.canUndo {
            if redo { manager.redo() } else { manager.undo() }
        } else if redo ? model.undo.canRedo : model.undo.canUndo {
            if redo { model.undo.redo() } else { model.undo.undo() }
        } else { NSSound.beep() }
    }

    static func play(_ model: AppModel) {
        guard let item = model.selectedItems.first ?? model.player.item else { return }
        if !model.player.toggle(item) {
            model.show("macOS can’t play \(item.info.codec.isEmpty ? "this format" : item.info.codec) files.", symbol: "speaker.slash.fill")
        }
    }
}
