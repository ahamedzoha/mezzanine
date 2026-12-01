import Foundation
import GRDB

extension LibraryIndex {
    /// Song lengths in seconds by rating key, for the tracks of a section the index holds.
    public func trackSeconds(section: String) throws -> [String: TimeInterval] {
        try pool.read { db in
            var out: [String: TimeInterval] = [:]
            for row in try Row.fetchAll(db, sql: """
                SELECT ratingKey, duration FROM item WHERE section = ? AND kind = 'track' AND duration > 0
                """, arguments: [section]) {
                let ms: Int = row["duration"]
                out[row["ratingKey"]] = TimeInterval(ms) / 1000
            }
            return out
        }
    }
}

extension ListeningPlay {
    /// Plays from Plex's history. Plex keeps when, not how long: each counts the song's length
    /// (`seconds` by rating key); a song no longer in the library counts the average of the rest.
    public static func fromPlexHistory(_ entries: [PlexHistoryEntry], seconds: [String: TimeInterval]) -> [ListeningPlay] {
        let known = entries.compactMap { seconds[$0.ratingKey] }
        let average = known.isEmpty ? 0 : (known.reduce(0, +) / Double(known.count)).rounded()
        return entries.compactMap { entry in
            guard entry.kind == .track, let when = entry.viewedAt else { return nil }
            return ListeningPlay(ratingKey: entry.ratingKey, title: entry.title, artist: entry.grandparentTitle ?? "",
                                 album: entry.parentTitle ?? "", artistKey: entry.grandparentRatingKey,
                                 albumKey: entry.parentRatingKey, thumb: entry.parentThumb ?? entry.thumb, startedAt: when,
                                 seconds: seconds[entry.ratingKey] ?? average)
        }
    }
}
