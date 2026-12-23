import AppKit
import TuneTagCore

/// Opens files from Finder (Open With, the Dock icon, the Services menu), tidies old history, and protects
/// unsaved changes when quitting.
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        guard let model = AppDelegate.model else { return }
        let days = model.settings.historyDays, history = model.history
        Task.detached(priority: .background) {
            if days > 0 { history.prune(olderThan: days) }
            await MainActor.run { model.reloadHistory() }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) { AppDelegate.model?.open(urls.filter(\.isFileURL)) }

    /// With unsaved changes the app stays open, so closing the window loses nothing.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        guard let model = AppDelegate.model else { return true }
        return model.changedCount == 0 && !model.isBusy
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Commands.endEditing()
        guard let model = AppDelegate.model else { return .terminateNow }
        if let progress = model.progress, progress.label == "Saving" || progress.label == "Restoring" {
            // Finish writing first, then ask again about anything still unsaved.
            Task {
                while model.isBusy { try? await Task.sleep(for: .milliseconds(100)) }
                sender.terminate(nil)
            }
            return .terminateCancel
        }
        let changed = model.changedItems
        guard !changed.isEmpty else { return .terminateNow }
        switch Self.askToSave(changed.count, verb: "quit") {
        case .alertFirstButtonReturn:
            Task {
                // Stay open when something couldn't be written, so the reason can be read.
                sender.reply(toApplicationShouldTerminate: await model.save(changed))
            }
            return .terminateLater
        case .alertThirdButtonReturn: return .terminateNow
        default: return .terminateCancel
        }
    }

    private static func askToSave(_ count: Int, verb: String) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = count == 1 ? "Save the changes to 1 file before you \(verb)?" : "Save the changes to \(count.formatted()) files before you \(verb)?"
        alert.informativeText = "If you don’t save, the changes are lost."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don’t Save").hasDestructiveAction = true
        return alert.runModal()
    }

    /// Removes the selected files, or all of them, from the list. The files themselves aren't touched.
    static func removeFromList(_ model: AppModel, all: Bool = false) {
        guard !model.isBusy else { return NSSound.beep() }
        Commands.endEditing()
        let targets = all ? model.items : model.selectedItems
        let ids = Set(targets.map(\.id)), changed = targets.filter(\.isDirty)
        guard !changed.isEmpty else { return model.remove(ids) }
        switch askToSave(changed.count, verb: changed.count == 1 ? "remove it from the list" : "remove them from the list") {
        case .alertFirstButtonReturn: Task { if await model.save(changed) { model.remove(ids) } }
        case .alertThirdButtonReturn: model.remove(ids)
        default: break
        }
    }

    /// NSServices entry "Edit Tags in TuneTag" (NSMessage `openFiles`).
    @objc func openFiles(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else {
            error.pointee = "No files were selected." as NSString
            return
        }
        NSApp.activate()
        AppDelegate.model?.open(urls)
    }
}
