import SwiftUI
import TuneTagCore

/// Translucent frame with the sidebar, and one opaque rounded container for each screen's bar and content.
struct MainWindow: View {
    @Bindable var model: AppModel
    @State private var isDropTarget = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.containerRadius, style: .continuous)
        HStack(spacing: 0) {
            SidebarView(model: model)
                .frame(width: Metrics.sidebarWidth)
            Group {
                if model.sidebar == .history { HistoryScreen(model: model) } else { FilesScreen(model: model) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.container, in: shape)
            .clipShape(shape)
            .overlay {
                if isDropTarget { shape.strokeBorder(Palette.accent, lineWidth: 2).allowsHitTesting(false) }
            }
            .shadow(color: .black.opacity(0.02), radius: 5, y: 1)
            .padding([.top, .trailing, .bottom], Metrics.containerMargin)
        }
        .ignoresSafeArea()
        .containerBackground(for: .window) { WindowMaterial() }
        .frame(minWidth: Metrics.windowMinWidth, minHeight: Metrics.windowMinHeight)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            model.open(files)
            return !files.isEmpty
        } isTargeted: { isDropTarget = $0 }
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .batch(let steps, let name): BatchSheet(model: model, steps: steps, name: name)
            case .lookup: LookupSheet(model: model)
            case .export: ExportSheet(model: model)
            case .problems(let report): ProblemsSheet(report: report)
            }
        }
    }
}

struct FilesScreen: View {
    @Bindable var model: AppModel
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if model.items.isEmpty {
                EmptyLibrary(model: model)
            } else {
                bar
                HStack(spacing: Metrics.gutter) {
                    content
                        .frame(minWidth: Metrics.tableMinWidth, maxWidth: .infinity, maxHeight: .infinity)
                    if model.inspectorVisible {
                        InspectorPanel(model: model)
                            .padding(.trailing, Metrics.gutter)
                            .padding(.bottom, Metrics.gutter)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: model.inspectorVisible)
            }
        }
        .overlay(alignment: .bottom) { FloatingStatus(model: model) }
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in searchFocused = true }
    }

    private var bar: some View {
        TopBar {
            BarTitle(title: title, subtitle: subtitle)
            Spacer(minLength: 8)
            if model.changedCount > 0 {
                Button("Save \(model.changedCount)") { Commands.save(model) }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .fixedSize()
                    .disabled(model.isBusy)
                    .help("Write the changes to \(model.changedCount) \(model.changedCount == 1 ? "file" : "files") (⌘S)")
                    .accessibilityLabel("Save \(model.changedCount) changed \(model.changedCount == 1 ? "file" : "files")")
            }
            BarGroup {
                BarIconButton(title: "Look Up Album…", symbol: "sparkle.magnifyingglass") { model.sheet = .lookup }
                BarIconButton(title: "Rename Files…", symbol: "pencil.line") { Commands.batch(.rename, model) }
                Menu { ActionMenu(model: model) } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "wand.and.sparkles")
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                    }
                }
                .menuStyle(.button)
                .buttonStyle(BarButtonStyle())
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Change many files at once")
                .accessibilityLabel("Actions")
            }
            .disabled(model.visible.isEmpty || model.isBusy)
            BarGroup {
                BarIconButton(title: model.inspectorVisible ? "Hide Inspector" : "Show Inspector", symbol: "sidebar.right") {
                    model.inspectorVisible.toggle()
                }
            }
            BarSearchField(text: $model.search, prompt: "Search", focus: $searchFocused)
                .help("Try artist:beatles, year>=1990, missing:artwork, is:lossless or -live")
        }
    }

    @ViewBuilder private var content: some View {
        if model.visible.isEmpty {
            NothingShown(model: model)
        } else {
            FileTable(model: model, settings: model.settings, revision: model.revision, selection: model.selection)
        }
    }

    private var title: String {
        switch model.sidebar {
        case .all, .history: "All Files"
        case .changed: "Unsaved Changes"
        case .check(let check): check.title
        case .group(let mode, let name): mode.label(name)
        }
    }

    private var subtitle: String {
        let shown = model.visible.count
        if !model.selection.isEmpty { return "\(model.selection.count.formatted()) of \(shown.formatted()) selected" }
        if shown == 0 { return "No files" }
        let seconds = model.visibleItems.reduce(0) { $0 + $1.info.duration }
        let length = Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes], width: .narrow, maximumUnitCount: 2))
        return "\(shown.formatted()) \(shown == 1 ? "file" : "files"), \(length)"
    }
}

/// First screen: what to do, and nothing else.
private struct EmptyLibrary: View {
    var model: AppModel

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "music.note.list")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
                .padding(.bottom, 6)
            Text("Drop music here").font(.title3.weight(.semibold))
            Text("Add files or whole folders. Nothing in them changes until you save.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button("Add Files…") { Commands.addFiles(model) }
                Button("Add Folder…") { Commands.addFolder(model) }
                    .buttonStyle(.glassProminent)
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .disabled(model.isBusy)
            .padding(.top, 10)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct NothingShown: View {
    var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: isGood ? "checkmark.circle" : "magnifyingglass")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(text).font(.headline)
            if !model.search.isEmpty {
                Text("You can also search by field, such as artist:beatles or year>=1990.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Clear Search") { model.search = "" }.padding(.top, 4)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var isGood: Bool { model.search.isEmpty }
    private var text: String {
        if !model.search.isEmpty { return "No files match “\(model.search)”" }
        return switch model.sidebar {
        case .changed: "Everything is saved"
        case .check: "Nothing to fix here"
        default: "No files"
        }
    }
}

/// Progress, messages and the player, floating over the bottom of the list.
private struct FloatingStatus: View {
    @Bindable var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            if let notice = model.notice {
                HStack(spacing: 8) {
                    Image(systemName: notice.symbol).foregroundStyle(.secondary)
                    Text(notice.text).lineLimit(2)
                    if let id = notice.historyEntry, let entry = model.historyEntries.first(where: { $0.id == id }) {
                        Button("Put Back") {
                            model.notice = nil
                            Task { await model.restore(entry) }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.accent)
                        .help("Write the previous tags and names back")
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: Metrics.barControlHeight)
                .glassEffect(.regular, in: .capsule)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .task(id: notice.id) {
                    AccessibilityNotification.Announcement(notice.text).post()
                    try? await Task.sleep(for: .seconds(notice.historyEntry == nil ? 3 : 7))
                    if !Task.isCancelled { model.notice = nil }
                }
            }
            if let progress = model.progress {
                HStack(spacing: 10) {
                    if progress.total > 0 {
                        ProgressView(value: progress.fraction).frame(width: 120)
                        Text("\(progress.label) \(progress.done.formatted()) of \(progress.total.formatted())").monospacedDigit()
                    } else {
                        ProgressView().controlSize(.small)
                        Text(progress.label)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: Metrics.barControlHeight)
                .glassEffect(.regular, in: .capsule)
                .accessibilityElement(children: .combine)
            }
            if model.player.item != nil { PlayerBar(player: model.player) }
        }
        .padding(.bottom, 16)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: model.notice)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: model.progress == nil)
    }
}

private struct PlayerBar: View {
    @Bindable var player: AudioPlayer

    var body: some View {
        if let item = player.item {
            HStack(spacing: 10) {
                Button { _ = player.toggle(item) } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").frame(width: 16)
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                Text(item.text(.title).isEmpty ? item.baseName : item.text(.title))
                    .lineLimit(1)
                    .frame(maxWidth: 160)
                Slider(value: Binding(get: { player.position }, set: { player.seek(to: $0) }), in: 0...max(player.duration, 1))
                    .controlSize(.mini)
                    .frame(width: 140)
                    .accessibilityLabel("Position")
                Text(TextTools.duration(player.position))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button { player.stop() } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("Close player")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .frame(height: Metrics.barControlHeight)
            .glassEffect(.regular, in: .capsule)
        }
    }
}

/// The batch steps and saved actions, shared by the bar, the menu bar and the context menu.
struct ActionMenu: View {
    var model: AppModel

    var body: some View {
        Section("Text") {
            ForEach([BatchStep.Kind.cleanUp, .changeCase, .replace, .featuring, .repairText]) { button($0) }
        }
        Section("Fields") {
            ForEach([BatchStep.Kind.fromFileName, .setField, .number, .splitValues, .joinValues, .removeFields, .keepFields]) { button($0) }
        }
        Section("Artwork") {
            ForEach([BatchStep.Kind.artworkFromFolder, .resizeArtwork, .removeArtwork]) { button($0) }
        }
        if !model.settings.actions.isEmpty {
            Section("Saved Actions") {
                ForEach(model.settings.actions) { action in
                    Button(action.name) { model.sheet = .batch(action.steps, name: action.name) }
                }
            }
        }
    }

    private func button(_ kind: BatchStep.Kind) -> some View {
        Button("\(kind.title)…", systemImage: kind.symbol) { Commands.batch(kind, model) }
    }
}

extension Notification.Name {
    static let focusSearch = Notification.Name("focusSearch")
}
