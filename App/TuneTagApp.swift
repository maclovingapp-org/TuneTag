import MaclovingKit
import MaclovingOnboarding
import SwiftUI
import TuneTagCore

@main
struct TuneTagApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel
    @StateObject private var macloving = Macloving(appSlug: "tunetag")

    init() {
        // Lets a build be checked without showing a window: loads every framework, prints the version and quits.
        if CommandLine.arguments.contains("--self-check") {
            print("TuneTag \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") starts")
            exit(0)
        }
        let model = AppModel()
        _model = State(initialValue: model)
        AppDelegate.model = model
    }

    var body: some Scene {
        Window("TuneTag", id: "main") {
            MainWindow(model: model)
                .onAppear { MaclovingOnboarding.showIfNeeded { OnboardingContent.pages() } }
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1240, height: 760)
        .commands {
            MaclovingCommands(macloving: macloving)
            MaclovingOnboardingCommand { OnboardingContent.pages() }
            CommandGroup(replacing: .sidebar) {}
            CommandGroup(after: .help) {
                Button("Acknowledgements") {
                    if let url = Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "txt", subdirectory: "Licenses") { NSWorkspace.shared.open(url) }
                }
            }
            fileCommands
            editCommands
            viewCommands
            tagCommands
        }

        Settings { SettingsView(model: model) }
    }

    private var hasSelection: Bool { !model.selection.isEmpty }
    private var isIdle: Bool { !model.isBusy }

    @CommandsBuilder private var fileCommands: some SwiftUI.Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add Files…") { Commands.addFiles(model) }.keyboardShortcut("o").disabled(!isIdle)
            Button("Add Folder…") { Commands.addFolder(model) }.keyboardShortcut("o", modifiers: [.command, .shift]).disabled(!isIdle)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save All Changes") { Commands.save(model) }.keyboardShortcut("s").disabled(model.items.isEmpty || !isIdle)
            Button("Save Selected Files") { Commands.save(model, onlySelected: true) }
                .keyboardShortcut("s", modifiers: [.command, .option]).disabled(!hasSelection || !isIdle)
            Button("Revert Selected Files") { model.revert(model.selectedItems) }.disabled(!hasSelection || !isIdle)
            Divider()
            Button("Reload from Disk") { Task { await model.reload(model.items) } }.keyboardShortcut("r").disabled(model.items.isEmpty || !isIdle)
            Button("Show in Finder") { model.reveal(model.selectedItems) }.keyboardShortcut("r", modifiers: [.command, .shift]).disabled(!hasSelection)
            Divider()
            Button("Export…") { model.sheet = .export }.keyboardShortcut("e", modifiers: [.command, .shift]).disabled(model.visible.isEmpty)
            Button("Import Tags from CSV…") { Commands.importCSV(model) }.disabled(model.items.isEmpty || !isIdle)
            Divider()
            Button("Remove from List") { AppDelegate.removeFromList(model) }.disabled(!hasSelection || !isIdle)
            Button("Clear List") { AppDelegate.removeFromList(model, all: true) }.disabled(model.items.isEmpty || !isIdle)
        }
    }

    @CommandsBuilder private var editCommands: some SwiftUI.Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { Commands.undo(model) }.keyboardShortcut("z")
            Button("Redo") { Commands.undo(model, redo: true) }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Copy Tags") { model.copyTags() }.keyboardShortcut("c", modifiers: [.command, .option]).disabled(!hasSelection)
            Button("Paste Tags") { model.pasteTags() }.keyboardShortcut("v", modifiers: [.command, .option]).disabled(!hasSelection || !isIdle)
        }
        CommandGroup(after: .textEditing) {
            Button("Find") { NotificationCenter.default.post(name: .focusSearch, object: nil) }.keyboardShortcut("f").disabled(model.items.isEmpty)
        }
    }

    @CommandsBuilder private var viewCommands: some SwiftUI.Commands {
        CommandGroup(after: .toolbar) {
            Button("All Files") { model.sidebar = .all }.keyboardShortcut("1")
            Button("Unsaved Changes") { model.sidebar = .changed }.keyboardShortcut("2")
            Button("History") { model.sidebar = .history }.keyboardShortcut("3")
            Divider()
            Picker("Browse By", selection: $model.browse) { ForEach(BrowseMode.allCases) { Text($0.title).tag($0) } }
            Menu("Columns") {
                ForEach([TagField.Group.main, .people, .release, .details, .sorting, .classical, .identifiers]) { group in
                    Menu(group.rawValue) {
                        ForEach(TagField.known.filter { $0.group == group && $0.kind != .long }) { columnToggle(TableColumn($0)) }
                    }
                }
                Menu("File") { ForEach(TableColumn.facts) { columnToggle($0) } }
            }
            Divider()
            Button(model.inspectorVisible ? "Hide Inspector" : "Show Inspector") { model.inspectorVisible.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
            Menu("Inspector") {
                ForEach(Array(InspectorTab.allCases.enumerated()), id: \.element) { index, tab in
                    Button(tab.title) { model.inspectorVisible = true; model.inspectorTab = tab }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option])
                }
            }
            Divider()
        }
    }

    private var tagCommands: some SwiftUI.Commands {
        CommandMenu("Tags") {
            Button("Look Up Album…") { Commands.endEditing(); model.sheet = .lookup }.keyboardShortcut("l").disabled(model.visible.isEmpty || !isIdle)
            Button("Rename Files…") { Commands.batch(.rename, model) }.keyboardShortcut("r", modifiers: [.command, .option]).disabled(model.visible.isEmpty || !isIdle)
            Button("Number Tracks…") { Commands.batch(.number, model) }.disabled(model.visible.isEmpty || !isIdle)
            Divider()
            Group { ActionMenu(model: model) }.disabled(model.visible.isEmpty || !isIdle)
            Divider()
            Menu("Rating") {
                ForEach(0...5, id: \.self) { stars in
                    Button(stars == 0 ? "None" : String(repeating: "★", count: stars)) { model.setRating(stars, on: model.selectedItems) }
                        .keyboardShortcut(KeyEquivalent(Character("\(stars)")), modifiers: [.control])
                }
            }
            .disabled(!hasSelection || !isIdle)
            Button(model.player.isPlaying ? "Pause" : "Play") { Commands.play(model) }.disabled(!hasSelection && model.player.item == nil)
        }
    }

    private func columnToggle(_ column: TableColumn) -> some View {
        Toggle(column.title, isOn: Binding(get: { model.settings.columns.contains(column) }, set: { _ in model.settings.toggle(column) }))
    }
}
