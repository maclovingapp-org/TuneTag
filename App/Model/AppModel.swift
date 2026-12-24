import AppKit
import TuneTagCore

struct SortKey: Equatable { var column: TableColumn; var ascending = true }

struct Problem: Identifiable {
    let id = UUID()
    let file: String
    let message: String
}

struct ProblemReport: Identifiable {
    let id = UUID()
    let title: String
    let problems: [Problem]
}

struct Notice: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var symbol = "checkmark.circle.fill"
    /// Offers to put this save back.
    var historyEntry: UUID?
}

struct WorkProgress: Equatable {
    var label: String
    var done = 0
    var total: Int
    var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case tags, artwork, lyrics, fields, info
    var id: String { rawValue }
    var title: String {
        switch self {
        case .tags: "Tags"
        case .artwork: "Artwork"
        case .lyrics: "Lyrics"
        case .fields: "All Fields"
        case .info: "File Info"
        }
    }
    var symbol: String {
        switch self {
        case .tags: "tag"
        case .artwork: "photo"
        case .lyrics: "quote.bubble"
        case .fields: "list.bullet"
        case .info: "info.circle"
        }
    }
}

enum AppSheet: Identifiable {
    case batch([BatchStep], name: String?)
    case lookup
    case export
    case problems(ProblemReport)
    var id: String {
        switch self {
        case .batch: "batch"
        case .lookup: "lookup"
        case .export: "export"
        case .problems(let report): report.id.uuidString
        }
    }
}

/// The open files, what's selected and shown, and every change to them.
@Observable
final class AppModel {
    let settings: AppSettings
    let history: HistoryStore
    @ObservationIgnored let undo = UndoManager()
    @ObservationIgnored let web = WebClient(userAgent: AppModel.userAgent)

    /// MusicBrainz asks apps for a name, a version and a contact address.
    static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        return "TuneTag/\(version) (https://macloving.app/support)"
    }

    private(set) var items: [AudioItem] = []
    @ObservationIgnored private var positions: [UUID: Int] = [:]
    @ObservationIgnored private var paths: Set<String> = []

    @ObservationIgnored var openQueue: [URL] = []

    var selection: Set<UUID> = []
    var sidebar: SidebarItem = .all { didSet { if sidebar != oldValue { refresh(); keepSelectionVisible() } } }
    var browse: BrowseMode = .folders { didSet { refresh() } }
    var search = "" { didSet { if search != oldValue { refresh(); keepSelectionVisible() } } }
    var sort: [SortKey] = [] { didSet { refresh() } }

    // Derived from the above by refresh().
    private(set) var visible: [UUID] = []
    private(set) var changedCount = 0
    private(set) var checkCounts: [LibraryCheck: Int] = [:]
    private(set) var groups: [BrowseGroup] = []
    /// Changes whenever the list has to redraw its cells.
    private(set) var revision = 0

    var inspectorVisible = true
    var inspectorTab = InspectorTab.tags
    var sheet: AppSheet?
    var notice: Notice?
    var progress: WorkProgress?
    var historyEntries: [HistoryStore.Entry] = []
    @ObservationIgnored var historyChanges = 0
    let player = AudioPlayer()

    init(settings: AppSettings = .shared, history: HistoryStore = HistoryStore(folder: AppModel.historyFolder)) {
        self.settings = settings
        self.history = history
        undo.levelsOfUndo = 100
        // Each edit is its own step, however quickly they follow each other.
        undo.groupsByEvent = false
    }

    static var historyFolder: URL {
        URL.applicationSupportDirectory.appendingPathComponent("TuneTag/History", isDirectory: true)
    }

    var isBusy: Bool { progress != nil }

    // MARK: Access

    func item(_ id: UUID) -> AudioItem? { positions[id].map { items[$0] } }
    var visibleItems: [AudioItem] { visible.compactMap(item) }
    /// Selected files in list order.
    var selectedItems: [AudioItem] { selection.isEmpty ? [] : visible.filter(selection.contains).compactMap(item) }
    /// What batch commands work on: the selection, or everything shown when nothing is selected.
    var targets: [AudioItem] { selection.isEmpty ? visibleItems : selectedItems }
    var changedItems: [AudioItem] { items.filter(\.isDirty) }

    // MARK: Changing the list

    func append(_ new: [AudioItem]) {
        for item in new where paths.insert(item.url.path).inserted {
            positions[item.id] = items.count
            items.append(item)
        }
        refresh()
    }

    func contains(_ url: URL) -> Bool { paths.contains(url.path) }

    func remove(_ ids: Set<UUID>) {
        items.removeAll { ids.contains($0.id) }
        reindex()
        selection.subtract(ids)
        undo.removeAllActions()
        refresh()
    }

    /// Puts updated versions of files in place, without registering undo.
    func replace(_ updated: [AudioItem]) {
        for item in updated { if let position = positions[item.id] { items[position] = item } }
        paths = Set(items.map(\.url.path))
        refresh()
    }

    private func reindex() {
        positions = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($1.id, $0) })
        paths = Set(items.map(\.url.path))
    }

    // MARK: Derived state

    func refresh() {
        var changed = 0
        var checks: [LibraryCheck: Int] = [:]
        var groupCounts: [String: Int] = [:]
        let duplicates = duplicateIDs()
        let query = FilterQuery(search)
        var shown: [(Int, AudioItem)] = []
        for (index, item) in items.enumerated() {
            if item.isDirty { changed += 1 }
            for check in LibraryCheck.allCases where fails(check, item, duplicates) { checks[check, default: 0] += 1 }
            for name in browse.names(item) { groupCounts[name, default: 0] += 1 }
            if belongs(item, duplicates), query.isEmpty || query.matches(item) { shown.append((index, item)) }
        }
        if !sort.isEmpty {
            let keyed = shown.map { ($0.0, $0.1.id, sort.map { [item = $0.1] key in key.column.sortValue(item) }) }
            visible = keyed.sorted { a, b in
                for (index, key) in sort.enumerated() where a.2[index] != b.2[index] {
                    // Empty values stay at the end in both directions.
                    if a.2[index] == .none { return false }
                    if b.2[index] == .none { return true }
                    return key.ascending ? a.2[index] < b.2[index] : b.2[index] < a.2[index]
                }
                return a.0 < b.0
            }.map(\.1)
        } else {
            visible = shown.map(\.1.id)
        }
        changedCount = changed
        checkCounts = checks
        groups = groupCounts.map { BrowseGroup(name: $0.key, label: browse.label($0.key), count: $0.value) }
            .sorted { a, b in
                if a.name.isEmpty != b.name.isEmpty { return b.name.isEmpty }
                let order = a.label.localizedStandardCompare(b.label)
                return order == .orderedSame ? a.name < b.name : order == .orderedAscending
            }
        revision += 1
    }

    private func keepSelectionVisible() { selection.formIntersection(visible) }

    private func belongs(_ item: AudioItem, _ duplicates: Set<UUID>) -> Bool {
        switch sidebar {
        case .all, .history: true
        // A file stays here until it's saved, even while it's being changed back.
        case .changed: item.isDirty
        case .check(let check): fails(check, item, duplicates)
        case .group(let mode, let name): mode.names(item).contains(name)
        }
    }

    private func fails(_ check: LibraryCheck, _ item: AudioItem, _ duplicates: Set<UUID>) -> Bool {
        switch check {
        case .details: item[.title].isEmpty || (item.info.supportsAllFields && (item[.artist].isEmpty || item[.album].isEmpty))
        case .artwork: item.info.supportsPictures && item.artworkSummary.count == 0
        case .smallArtwork: item.artworkSummary.width > 0 && item.artworkSummary.width < 500
        case .trackNumber: item.info.supportsAllFields && item[.track].isEmpty
        case .duplicates: duplicates.contains(item.id)
        }
    }

    private func duplicateIDs() -> Set<UUID> {
        var seen: [String: [(UUID, Double)]] = [:]
        for item in items {
            let title = item.text(.title), artist = item.text(.artist)
            guard !title.isEmpty, !artist.isEmpty else { continue }
            seen["\(title.lowercased())\u{1}\(artist.lowercased())", default: []].append((item.id, item.info.duration))
        }
        var result = Set<UUID>()
        for group in seen.values where group.count > 1 {
            let ordered = group.sorted { $0.1 < $1.1 }
            for (a, b) in zip(ordered, ordered.dropFirst()) where b.1 - a.1 <= 3 { result.insert(a.0); result.insert(b.0) }
        }
        return result
    }

    // MARK: Sorting

    func toggleSort(_ column: TableColumn, adding: Bool) {
        if let index = sort.firstIndex(where: { $0.column == column }) {
            if !adding && sort.count > 1 { sort = [SortKey(column: column)]; return }
            // Third click goes back to the order the files were added in.
            if sort[index].ascending { sort[index].ascending = false } else { sort.remove(at: index) }
        } else if adding { sort.append(SortKey(column: column)) } else { sort = [SortKey(column: column)] }
    }
}
