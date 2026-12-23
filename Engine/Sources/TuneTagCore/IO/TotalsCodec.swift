import Foundation

/// Formats disagree on totals: ID3, MP4 and APE store "3/12" in one field, Vorbis comments and Matroska use two.
/// Inside TuneTag the number and the total are always separate fields.
enum TotalsCodec {
    private static let pairs: [(number: TagField, total: TagField, alias: TagField)] = [
        (.track, .trackTotal, TagField("TOTALTRACKS")),
        (.disc, .discTotal, TagField("TOTALDISCS")),
    ]

    static func decode(_ raw: FieldValues) -> FieldValues {
        var fields = raw
        for pair in pairs {
            if let alias = fields.removeValue(forKey: pair.alias), fields[pair.total] == nil { fields[pair.total] = alias }
            guard let value = fields[pair.number]?.first else { continue }
            let parts = value.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            fields[pair.number] = parts[0].isEmpty || Int(parts[0]) == 0 ? nil : [parts[0]]
            if !parts[1].isEmpty, Int(parts[1]) != 0 { fields[pair.total] = [parts[1]] }
        }
        return fields
    }

    /// Turns changed fields back into what the format stores. `all` is the complete edited set.
    static func encode(changes: FieldValues, all: FieldValues, separateTotals: Bool) -> FieldValues {
        var raw = changes
        for pair in pairs where changes[pair.number] != nil || changes[pair.total] != nil {
            let number = all[pair.number]?.first ?? ""
            let total = all[pair.total]?.first ?? ""
            raw[pair.alias] = []
            if separateTotals {
                raw[pair.number] = number.isEmpty ? [] : [number]
                raw[pair.total] = total.isEmpty ? [] : [total]
            } else {
                raw[pair.total] = []
                if total.isEmpty { raw[pair.number] = number.isEmpty ? [] : [number] }
                else { raw[pair.number] = ["\(number.isEmpty ? "0" : number)/\(total)"] }
            }
        }
        return raw
    }
}
