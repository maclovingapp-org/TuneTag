import SwiftUI
import TuneTagCore

enum SettingsCategory: String, CaseIterable, Identifiable {
    case files, writing, artwork, history, actions

    static let storageKey = "settingsCategory"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .files: "Files and Names"
        case .writing: "Writing Tags"
        case .artwork: "Artwork"
        case .history: "History"
        case .actions: "Saved Actions"
        }
    }

    var symbol: String {
        switch self {
        case .files: "folder"
        case .writing: "tag"
        case .artwork: "photo"
        case .history: "clock.arrow.circlepath"
        case .actions: "wand.and.sparkles"
        }
    }

    /// Words that find this page in Settings search: its settings' names and what people may call them.
    var keywords: [String] {
        switch self {
        case .files: ["subfolders", "folders", "rename", "characters", "slash", "colon", "formats", "supported", "mp3", "flac"]
        case .writing: ["id3", "id3v1", "id3v2", "version", "2.3", "2.4", "ape", "modification date", "mp3"]
        case .artwork: ["cover", "picture", "image", "size", "pixels", "download", "resize", "musicbrainz"]
        case .history: ["undo", "backup", "days", "delete", "storage", "space", "keep"]
        case .actions: ["preset", "batch", "steps", "rename action"]
        }
    }

    func matches(_ query: String) -> Bool {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        return q.isEmpty || title.lowercased().contains(q) || keywords.contains { $0.contains(q) }
    }
}

/// Settings: persistent category list with search on the left, the page on the right.
struct SettingsView: View {
    @Bindable var model: AppModel
    @AppStorage(SettingsCategory.storageKey) private var selectedRaw = SettingsCategory.files.rawValue
    @State private var search = ""
    @FocusState private var searchFocused: Bool

    private var selected: SettingsCategory { SettingsCategory(rawValue: selectedRaw) ?? .files }
    private var matches: [SettingsCategory] { SettingsCategory.allCases.filter { $0.matches(search) } }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Search", text: $search)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .accessibilityLabel("Search settings")
                        .onSubmit { if let first = matches.first { selectedRaw = first.rawValue } }
                        .onExitCommand { search = "" }
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(Palette.hover.opacity(0.7), in: RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous))

                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(matches) { category in
                            SidebarRow(title: category.title, symbol: category.symbol, count: nil,
                                       isSelected: selected == category) { selectedRaw = category.rawValue }
                        }
                        if matches.isEmpty {
                            Text("No settings match “\(search)”.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(8)
                        }
                    }
                }
            }
            .padding(.horizontal, Metrics.sidebarInset)
            .padding(.top, 40)
            .padding(.bottom, Metrics.sidebarInset)
            .frame(width: 200)
            .onChange(of: search) { _, query in
                if !selected.matches(query), let first = matches.first { selectedRaw = first.rawValue }
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(selected.title)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    page
                }
                .frame(maxWidth: 520, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 40)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Palette.container)
        }
        .frame(width: 760)
        .frame(minHeight: 520, maxHeight: .infinity)
        .ignoresSafeArea()
        .containerBackground(for: .window) { WindowMaterial() }
        .background(FindShortcut { searchFocused = true })
    }

    @ViewBuilder
    private var page: some View {
        switch selected {
        case .files: FileSettings(settings: model.settings)
        case .writing: WritingSettings(settings: model.settings)
        case .artwork: ArtworkSettings(settings: model.settings)
        case .history: HistorySettings(model: model)
        case .actions: ActionSettings(settings: model.settings)
        }
    }
}

/// ⌘F in Settings focuses its search field.
private struct FindShortcut: View {
    var action: () -> Void
    var body: some View {
        Button("Find", action: action)
            .keyboardShortcut("f", modifiers: .command)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }
}

// MARK: - Shared form pieces

/// A grouped card sized to its content.
struct SettingsGroup<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 12)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.vertical, 4)
                .background(Palette.hover.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            if let footer {
                Text(footer)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
            }
        }
    }
}

/// One row: label (and optional help) leading, control trailing.
struct SettingsRow<Control: View>: View {
    var label: String
    var help: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                if let help {
                    Text(help)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 36)
    }
}

struct SettingsDivider: View {
    var body: some View { Divider().padding(.leading, 12) }
}

// MARK: - Pages

private struct FileSettings: View {
    @Bindable var settings: AppSettings

    var body: some View {
        SettingsGroup(title: "Adding Folders") {
            SettingsRow(label: "Include subfolders") {
                Toggle("Include subfolders", isOn: $settings.includeSubfolders).labelsHidden().toggleStyle(.switch)
            }
        }
        SettingsGroup(title: "Renaming") {
            SettingsRow(label: "Replace / and : with", help: "File names can’t contain them. AC/DC becomes \(FileNaming.sanitize("AC/DC", replacement: settings.nameReplacement)).") {
                Picker("Replacement", selection: $settings.nameReplacement) {
                    Text("Hyphen").tag("-"); Text("Underscore").tag("_"); Text("Space").tag(" "); Text("Nothing").tag("")
                }
                .labelsHidden()
                .fixedSize()
            }
        }
        SettingsGroup(title: "Supported Formats") {
            ForEach(SupportedFormats.groups.indices, id: \.self) { index in
                let group = SupportedFormats.groups[index]
                if index > 0 { SettingsDivider() }
                SettingsRow(label: group.0) {
                    Text(group.1.joined(separator: ", ")).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                }
            }
        }
    }
}

private struct WritingSettings: View {
    @Bindable var settings: AppSettings

    var body: some View {
        SettingsGroup(title: "MP3", footer: "Version 2.3 works in the most players. 2.4 is the newer standard.") {
            SettingsRow(label: "ID3v2 version") {
                Picker("ID3v2 version", selection: $settings.writing.id3Version) {
                    Text("Keep").tag(WriteSettings.ID3Version.keep); Text("2.3").tag(WriteSettings.ID3Version.v23); Text("2.4").tag(WriteSettings.ID3Version.v24)
                }
                .labelsHidden()
                .fixedSize()
            }
            SettingsDivider()
            SettingsRow(label: "ID3v1 tag", help: "A short tag for very old players.") {
                Picker("ID3v1 tag", selection: $settings.writing.id3v1) {
                    Text("Update if present").tag(WriteSettings.LegacyTag.keep); Text("Always write").tag(WriteSettings.LegacyTag.write)
                    Text("Remove").tag(WriteSettings.LegacyTag.remove)
                }
                .labelsHidden()
                .fixedSize()
            }
            SettingsDivider()
            SettingsRow(label: "Remove APE tags from MP3 files", help: "Some players show an old APE tag instead of the ID3 tag.") {
                Toggle("Remove APE tags", isOn: $settings.writing.removeAPEFromMP3).labelsHidden().toggleStyle(.switch)
            }
        }
        SettingsGroup(title: "All Formats") {
            SettingsRow(label: "Keep the modification date", help: "Backup apps may then miss the change.") {
                Toggle("Keep the modification date", isOn: $settings.writing.preserveModificationDate).labelsHidden().toggleStyle(.switch)
            }
        }
    }
}

private struct ArtworkSettings: View {
    @Bindable var settings: AppSettings

    var body: some View {
        SettingsGroup {
            SettingsRow(label: "Scale down new artwork", help: "Applies to pictures you add. Existing artwork isn’t touched.") {
                Picker("Scale down new artwork", selection: $settings.artworkLimit) {
                    Text("Never").tag(0)
                    ForEach([500, 800, 1000, 1200, 1500, 2000], id: \.self) { Text("To \($0) pixels").tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            SettingsDivider()
            SettingsRow(label: "Artwork downloaded by Look Up Album", help: "From the Cover Art Archive.") {
                Picker("Download size", selection: $settings.coverSize) {
                    Text("500 pixels").tag(MusicBrainz.CoverSize.small); Text("1200 pixels").tag(MusicBrainz.CoverSize.large)
                    Text("Original").tag(MusicBrainz.CoverSize.original)
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }
}

private struct HistorySettings: View {
    var model: AppModel
    @State private var size = 0
    @State private var isConfirming = false

    var body: some View {
        @Bindable var settings = model.settings
        SettingsGroup(footer: "Each save keeps the previous tags, artwork and names so you can put them back.") {
            SettingsRow(label: "Keep history for") {
                Picker("Keep history for", selection: $settings.historyDays) {
                    Text("7 days").tag(7); Text("30 days").tag(30); Text("90 days").tag(90); Text("1 year").tag(365); Text("Until I delete it").tag(0)
                }
                .labelsHidden()
                .fixedSize()
            }
            SettingsDivider()
            SettingsRow(label: "Storage used") {
                HStack(spacing: 10) {
                    Text(Int64(size).formatted(.byteCount(style: .file))).foregroundStyle(.secondary).monospacedDigit()
                    Button("Delete History…") { isConfirming = true }.disabled(size == 0 || model.isBusy)
                }
            }
        }
        .task { size = model.history.byteCount }
        .confirmationDialog("Delete all history?", isPresented: $isConfirming) {
            Button("Delete History", role: .destructive) { model.deleteHistory(); size = model.history.byteCount }
        } message: { Text("You won’t be able to put back earlier tags. Your audio files aren’t affected.") }
    }
}

private struct ActionSettings: View {
    @Bindable var settings: AppSettings

    var body: some View {
        if settings.actions.isEmpty {
            Text("Save a list of steps as an action from any batch window, and it appears here and in the Actions menu.")
                .foregroundStyle(.secondary)
        } else {
            SettingsGroup(footer: "To change the steps, open the action, edit it and save it under the same name.") {
                ForEach($settings.actions) { $action in
                    if action.id != settings.actions.first?.id { SettingsDivider() }
                    HStack(spacing: 10) {
                        TextField("Name", text: $action.name).textFieldStyle(.plain).accessibilityLabel("Action name")
                        Text("\(action.steps.count) \(action.steps.count == 1 ? "step" : "steps")").font(.subheadline).foregroundStyle(.secondary)
                        Button { settings.actions.removeAll { $0.id == action.id } } label: { Image(systemName: "minus.circle").frame(width: 24, height: 24) }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .help("Delete this action")
                            .accessibilityLabel("Delete \(action.name)")
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                }
            }
        }
        if settings.actions != AppSettings.starterActions {
            Button("Add the Built-In Actions") {
                let names = Set(settings.actions.map(\.name))
                settings.actions += AppSettings.starterActions.filter { !names.contains($0.name) }
            }
        }
    }
}
