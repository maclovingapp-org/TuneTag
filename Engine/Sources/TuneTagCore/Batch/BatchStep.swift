import Foundation

/// One change that can be applied to many files, alone or as part of a saved action.
public enum BatchStep: Codable, Sendable, Equatable {
    case rename(pattern: String)
    case fromFileName(pattern: String)
    case setField(field: TagField, pattern: String, onlyIfEmpty: Bool)
    case replace(fields: [TagField], find: String, with: String, isRegex: Bool, matchCase: Bool)
    case changeCase(fields: [TagField], style: TextCase)
    case number(NumberOptions)
    case cleanUp(CleanOptions)
    case featuring(FeaturingPlace)
    case splitValues(field: TagField, separator: String)
    case joinValues(field: TagField, separator: String)
    case removeFields([TagField])
    case keepFields([TagField])
    case repairText(fields: [TagField], encoding: TextRepair)
    case artworkFromFolder(onlyMissing: Bool)
    case resizeArtwork(maxPixels: Int)
    case removeArtwork

    public struct NumberOptions: Codable, Sendable, Equatable {
        public enum Restart: String, Codable, Sendable, CaseIterable, Identifiable {
            case never, folder, album
            public var id: String { rawValue }
        }
        public var start = 1
        public var restart = Restart.folder
        public var padding = 0
        public var setTotal = true
        public init() {}
    }

    public struct CleanOptions: Codable, Sendable, Equatable {
        public var trimSpaces = true
        public var underscoresToSpaces = false
        public var removeDuplicateValues = true
        public var straightenQuotes = false
        public var removeURLs = false
        public init() {}
    }

    public enum FeaturingPlace: String, Codable, Sendable, CaseIterable, Identifiable {
        case artist, title
        public var id: String { rawValue }
    }

    public enum Kind: String, CaseIterable, Sendable, Identifiable, Codable {
        case rename, fromFileName, setField, replace, changeCase, number, cleanUp, featuring
        case splitValues, joinValues, removeFields, keepFields, repairText, artworkFromFolder, resizeArtwork, removeArtwork
        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .rename: "Rename Files"
            case .fromFileName: "Tags from File Names"
            case .setField: "Set Field"
            case .replace: "Find and Replace"
            case .changeCase: "Change Case"
            case .number: "Number Tracks"
            case .cleanUp: "Clean Up Text"
            case .featuring: "Move Featured Artists"
            case .splitValues: "Split Values"
            case .joinValues: "Join Values"
            case .removeFields: "Remove Fields"
            case .keepFields: "Keep Only Some Fields"
            case .repairText: "Repair Garbled Text"
            case .artworkFromFolder: "Artwork from Folder"
            case .resizeArtwork: "Resize Artwork"
            case .removeArtwork: "Remove Artwork"
            }
        }

        public var symbol: String {
            switch self {
            case .rename: "pencil.line"
            case .fromFileName: "doc.text.magnifyingglass"
            case .setField: "equal.square"
            case .replace: "arrow.left.arrow.right"
            case .changeCase: "textformat"
            case .number: "number"
            case .cleanUp: "wand.and.sparkles"
            case .featuring: "person.2"
            case .splitValues: "arrow.triangle.branch"
            case .joinValues: "arrow.triangle.merge"
            case .removeFields: "minus.circle"
            case .keepFields: "checklist"
            case .repairText: "character.bubble"
            case .artworkFromFolder: "photo.on.rectangle"
            case .resizeArtwork: "arrow.down.right.and.arrow.up.left"
            case .removeArtwork: "photo.badge.minus"
            }
        }

        public var defaultStep: BatchStep {
            switch self {
            case .rename: .rename(pattern: "$num(%track%,2) - %title%")
            case .fromFileName: .fromFileName(pattern: "%track% - %title%")
            case .setField: .setField(field: .albumArtist, pattern: "%artist%", onlyIfEmpty: true)
            case .replace: .replace(fields: [], find: "", with: "", isRegex: false, matchCase: false)
            case .changeCase: .changeCase(fields: [.title, .artist, .album, .albumArtist], style: .title)
            case .number: .number(NumberOptions())
            case .cleanUp: .cleanUp(CleanOptions())
            case .featuring: .featuring(.artist)
            case .splitValues: .splitValues(field: .genre, separator: ";")
            case .joinValues: .joinValues(field: .artist, separator: " & ")
            case .removeFields: .removeFields([.comment])
            case .keepFields: .keepFields([.title, .artist, .album, .albumArtist, .genre, .date, .track, .trackTotal, .disc, .discTotal])
            case .repairText: .repairText(fields: [], encoding: .cyrillic)
            case .artworkFromFolder: .artworkFromFolder(onlyMissing: true)
            case .resizeArtwork: .resizeArtwork(maxPixels: 1200)
            case .removeArtwork: .removeArtwork
            }
        }
    }

    public var kind: Kind {
        switch self {
        case .rename: .rename
        case .fromFileName: .fromFileName
        case .setField: .setField
        case .replace: .replace
        case .changeCase: .changeCase
        case .number: .number
        case .cleanUp: .cleanUp
        case .featuring: .featuring
        case .splitValues: .splitValues
        case .joinValues: .joinValues
        case .removeFields: .removeFields
        case .keepFields: .keepFields
        case .repairText: .repairText
        case .artworkFromFolder: .artworkFromFolder
        case .resizeArtwork: .resizeArtwork
        case .removeArtwork: .removeArtwork
        }
    }

    /// Why the step can't run yet, or nil when it's ready.
    public var problem: String? {
        do {
            switch self {
            case .rename(let pattern):
                if pattern.trimmingCharacters(in: .whitespaces).isEmpty { return "Enter a pattern for the new names." }
                _ = try Pattern(pattern)
            case .fromFileName(let pattern): _ = try NameParser(pattern)
            case .setField(_, let pattern, _): _ = try Pattern(pattern)
            case .replace(_, let find, _, let isRegex, _):
                if find.isEmpty { return "Enter the text to find." }
                if isRegex { _ = try NSRegularExpression(pattern: find) }
            case .splitValues(_, let separator): if separator.isEmpty { return "Enter the separator to split at." }
            case .removeFields(let fields): if fields.isEmpty { return "Choose the fields to remove." }
            case .keepFields(let fields): if fields.isEmpty { return "Choose the fields to keep." }
            default: break
            }
            return nil
        } catch let error as TuneTagError { return error.message
        } catch { return "The regular expression isn’t valid." }
    }
}

/// A named list of steps people can run again.
public struct SavedAction: Codable, Sendable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
    public var steps: [BatchStep]
    public init(name: String, steps: [BatchStep]) { self.name = name; self.steps = steps }
}
