import Foundation
import TuneTagCore

/// A column of the file list: a tag field or a fact about the file.
struct TableColumn: Codable, Hashable, Identifiable {
    enum Fact: String, Codable, CaseIterable {
        case status, artwork, fileName, folder, duration, format, bitrate, sampleRate, size, modified, tagKinds

        var title: String {
            switch self {
            case .status: "Status"
            case .artwork: "Artwork"
            case .fileName: "File Name"
            case .folder: "Folder"
            case .duration: "Length"
            case .format: "Format"
            case .bitrate: "Bit Rate"
            case .sampleRate: "Sample Rate"
            case .size: "Size"
            case .modified: "Date Modified"
            case .tagKinds: "Tag Format"
            }
        }
    }

    let id: String

    init(_ fact: Fact) { id = "file.\(fact.rawValue)" }
    init(_ field: TagField) { id = field.key }

    var fact: Fact? { id.hasPrefix("file.") ? Fact(rawValue: String(id.dropFirst(5))) : nil }
    var field: TagField? { fact == nil ? TagField(id) : nil }
    var title: String { fact?.title ?? TagField(id).title }

    /// The file name can be typed over as well; it renames the file on Save.
    var isEditable: Bool {
        if fact == .fileName { return true }
        guard let field else { return false }
        return field.kind != .rating && field.kind != .long && field.kind != .flag
    }

    var isNumeric: Bool {
        if let fact { return [.duration, .bitrate, .sampleRate, .size].contains(fact) }
        return field?.kind == .number
    }

    var defaultWidth: Double {
        switch fact {
        case .status: return 22
        case .artwork: return 34
        case .fileName: return 190
        case .folder: return 180
        case .modified: return 140
        case .some: return 82
        case nil: break
        }
        switch field?.kind {
        case .number, .flag: return 54
        case .date, .rating: return 82
        default: return field == .genre ? 100 : 160
        }
    }
    var minWidth: Double { fact == .status ? 22 : fact == .artwork ? 34 : isNumeric ? 44 : 64 }

    static let standard: [TableColumn] = [
        TableColumn(.status), TableColumn(.artwork), TableColumn(TagField.track), TableColumn(TagField.title), TableColumn(TagField.artist),
        TableColumn(TagField.album), TableColumn(TagField.genre), TableColumn(TagField.date), TableColumn(.fileName), TableColumn(.duration), TableColumn(.format),
    ]
    static let facts = Fact.allCases.map { TableColumn($0) }

    func text(_ item: AudioItem) -> String {
        switch fact {
        case .status, .artwork: ""
        case .fileName: item.fileName
        case .folder: item.folder.lastPathComponent
        case .duration: TextTools.duration(item.info.duration)
        case .format: item.info.codec
        case .bitrate: item.info.bitrate > 0 ? "\(item.info.bitrate) kbps" : ""
        case .sampleRate: item.info.sampleRate > 0 ? "\((Double(item.info.sampleRate) / 1000).formatted(.number.precision(.fractionLength(0...1)))) kHz" : ""
        case .size: Int64(item.fileSize).formatted(.byteCount(style: .file))
        case .modified: item.modified.formatted(date: .abbreviated, time: .shortened)
        case .tagKinds: item.info.tagKinds.joined(separator: ", ")
        case nil:
            switch field!.kind {
            case .rating: String(repeating: "★", count: item.stars)
            case .flag: ["", "0"].contains(item.text(field!)) ? "" : "Yes"
            case .date where field == .date: item.year
            default: item.text(field!).replacingOccurrences(of: "\n", with: " ")
            }
        }
    }

    enum SortValue: Comparable {
        case number(Double), text(String), none
        static func < (a: SortValue, b: SortValue) -> Bool {
            switch (a, b) {
            case (.number(let x), .number(let y)): x < y
            case (.text(let x), .text(let y)): x.localizedStandardCompare(y) == .orderedAscending
            case (.number, _): true
            case (.text, .none): true
            default: false
            }
        }
    }

    func sortValue(_ item: AudioItem) -> SortValue {
        switch fact {
        case .status: return .number(item.isDirty ? 0 : 1)
        case .artwork: return .number(Double(item.artworkSummary.width))
        case .duration: return .number(item.info.duration)
        case .bitrate: return .number(Double(item.info.bitrate))
        case .sampleRate: return .number(Double(item.info.sampleRate))
        case .size: return .number(Double(item.fileSize))
        case .modified: return .number(item.modified.timeIntervalSince1970)
        case .folder: return .text(item.folder.path)
        default: break
        }
        if field == .rating { return .number(Double(item.stars)) }
        let text = text(item)
        if text.isEmpty { return .none }
        if field?.kind == .number, let number = Double(text) { return .number(number) }
        return .text(text)
    }
}
