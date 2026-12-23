import Foundation

public enum TrackMatcher {
    /// Pairs files with a release's tracks from title, length, number and disc. Files without a fitting track get
    /// none, and no track is used twice.
    public static func match(_ items: [AudioItem], to tracks: [ReleaseTrack]) -> [UUID: ReleaseTrack.ID] {
        var candidates: [(score: Double, item: Int, track: Int)] = []
        for (i, item) in items.enumerated() {
            for (t, track) in tracks.enumerated() {
                let score = score(item, track, index: i, position: t, sameCount: items.count == tracks.count)
                if score > 0.35 { candidates.append((score, i, t)) }
            }
        }
        candidates.sort { $0.score > $1.score }
        var usedItems = Set<Int>(), usedTracks = Set<Int>()
        var result: [UUID: ReleaseTrack.ID] = [:]
        for candidate in candidates where !usedItems.contains(candidate.item) && !usedTracks.contains(candidate.track) {
            usedItems.insert(candidate.item)
            usedTracks.insert(candidate.track)
            result[items[candidate.item].id] = tracks[candidate.track].id
        }
        return result
    }

    static func score(_ item: AudioItem, _ track: ReleaseTrack, index: Int, position: Int, sameCount: Bool) -> Double {
        let name = item.baseName.replacingOccurrences(of: #"^[\d\s\-._]+"#, with: "", options: .regularExpression)
        let tagged = item.text(.title).isEmpty ? 0 : TextTools.similarity(item.text(.title), track.title)
        var fromName = TextTools.similarity(name, track.title)
        if fromName < 0.9, let last = name.components(separatedBy: " - ").last { fromName = max(fromName, TextTools.similarity(last, track.title)) }
        let title = max(tagged, fromName)

        var length = 0.5
        if item.info.duration > 0, track.duration > 0 {
            let gap = abs(item.info.duration - track.duration)
            length = gap <= 3 ? 1 : gap >= 30 ? 0 : 1 - (gap - 3) / 27
        }
        var place = sameCount && index == position ? 0.6 : 0.3
        if let number = Int(item.text(.track)) {
            let disc = Int(item.text(.disc)) ?? 1
            place = number == track.number && (disc == track.disc) ? 1 : 0
        }
        return title * 0.5 + length * 0.3 + place * 0.2
    }
}
