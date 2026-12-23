import Foundation
import TuneTagCore

/// Preferences, kept in UserDefaults.
@Observable
final class AppSettings {
    static let shared = AppSettings()
    @ObservationIgnored private let defaults: UserDefaults

    var writing: WriteSettings { didSet { store(writing, "writing") } }
    var includeSubfolders: Bool { didSet { defaults.set(includeSubfolders, forKey: "includeSubfolders") } }
    /// Stands in for characters a file name can't contain, such as the slash in AC/DC.
    var nameReplacement: String { didSet { defaults.set(nameReplacement, forKey: "nameReplacement") } }
    /// How long previous tags are kept. 0 means until deleted by hand.
    var historyDays: Int { didSet { defaults.set(historyDays, forKey: "historyDays") } }
    var coverSize: MusicBrainz.CoverSize { didSet { defaults.set(coverSize.rawValue, forKey: "coverSize") } }
    /// New artwork larger than this is scaled down. 0 keeps the original.
    var artworkLimit: Int { didSet { defaults.set(artworkLimit, forKey: "artworkLimit") } }
    var columns: [TableColumn] { didSet { store(columns, "columns") } }
    var columnWidths: [String: Double] { didSet { defaults.set(columnWidths, forKey: "columnWidths") } }
    var actions: [SavedAction] { didSet { store(actions, "actions") } }
    var recentNamePatterns: [String] { didSet { defaults.set(recentNamePatterns, forKey: "recentNamePatterns") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func load<T: Decodable>(_ key: String, _ fallback: T) -> T {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } ?? fallback
        }
        writing = load("writing", WriteSettings())
        includeSubfolders = defaults.object(forKey: "includeSubfolders") as? Bool ?? true
        nameReplacement = defaults.string(forKey: "nameReplacement") ?? "-"
        historyDays = defaults.object(forKey: "historyDays") as? Int ?? 30
        coverSize = MusicBrainz.CoverSize(rawValue: defaults.object(forKey: "coverSize") as? Int ?? 1200) ?? .large
        artworkLimit = defaults.object(forKey: "artworkLimit") as? Int ?? 0
        columns = load("columns", TableColumn.standard)
        columnWidths = defaults.dictionary(forKey: "columnWidths") as? [String: Double] ?? [:]
        actions = load("actions", Self.starterActions)
        recentNamePatterns = defaults.stringArray(forKey: "recentNamePatterns") ?? []
    }

    private func store(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    func remember(namePattern: String) {
        recentNamePatterns = Array(([namePattern] + recentNamePatterns.filter { $0 != namePattern }).prefix(6))
    }

    static let starterActions: [SavedAction] = [
        SavedAction(name: "Tidy Up", steps: [
            .cleanUp(BatchStep.CleanOptions()), .featuring(.artist), .setField(field: .albumArtist, pattern: "%artist%", onlyIfEmpty: true),
        ]),
        SavedAction(name: "Sort into Artist and Album Folders", steps: [
            .rename(pattern: "$if2(%albumartist%,%artist%)/%album%/[$num(%track%,2) ]%title%"),
        ]),
    ]
}
