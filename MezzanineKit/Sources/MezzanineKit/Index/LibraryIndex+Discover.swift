import Foundation
import GRDB

extension LibraryIndex {
    /// MusicBrainz id → rating key for a section's artists and albums (lowercased ids), so outside
    /// suggestions can say "in your library" and open the Plex page.
    public func musicBrainzMap(section: String) throws -> (artists: [String: String], albums: [String: String]) {
        try pool.read { db in
            var artists: [String: String] = [:]
            var albums: [String: String] = [:]
            let rows = try Row.fetchAll(db, sql: """
                SELECT item.ratingKey, item.kind, e.value FROM item JOIN external_id e ON e.ratingKey = item.ratingKey
                WHERE item.section = ? AND e.scheme = 'mbid' AND item.kind IN ('artist', 'album')
                UNION
                SELECT ratingKey, kind, mbid FROM item WHERE section = ? AND mbid IS NOT NULL AND kind IN ('artist', 'album')
                """, arguments: [section, section])
            for row in rows {
                guard let value: String = row["value"] else { continue }
                let key: String = row["ratingKey"]
                let kind: String = row["kind"]
                let id = value.lowercased()
                if kind == "artist" { artists[id] = key } else { albums[id] = key }
            }
            return (artists, albums)
        }
    }

    /// Artist names (folded) → rating key, for suggestions without a MusicBrainz id.
    public func artistNameMap(section: String) throws -> [String: String] {
        try pool.read { db in
            var out: [String: String] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT ratingKey, title FROM item WHERE section = ? AND kind = 'artist'",
                                        arguments: [section]) {
                let title: String = row["title"]
                out[Self.foldName(title)] = row["ratingKey"]
            }
            return out
        }
    }

    public static func foldName(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "&", with: "and")
            .filter { $0.isLetter || $0.isNumber }
    }
}

extension LibraryIndex {
    /// A section's tracks matched to outside songs: by MusicBrainz id first, then by folded title
    /// and artist. Answers rating keys in `songs` order; unmatched songs are left out.
    public func trackKeys(section: String, songs: [(mbid: String?, title: String, artist: String)]) throws -> [String?] {
        try pool.read { db in
            var byMbid: [String: String] = [:]
            for row in try Row.fetchAll(db, sql: """
                SELECT item.ratingKey, e.value FROM item JOIN external_id e ON e.ratingKey = item.ratingKey
                WHERE item.section = ? AND item.kind = 'track' AND e.scheme = 'mbid'
                UNION SELECT ratingKey, mbid FROM item WHERE section = ? AND kind = 'track' AND mbid IS NOT NULL
                """, arguments: [section, section]) {
                if let value: String = row["value"] { byMbid[value.lowercased()] = row["ratingKey"] }
            }
            var byName: [String: String] = [:]
            for row in try Row.fetchAll(db, sql: """
                SELECT ratingKey, title, COALESCE(originalTitle, grandparentTitle, '') AS artist, COALESCE(grandparentTitle, '') AS albumArtist
                FROM item WHERE section = ? AND kind = 'track'
                """, arguments: [section]) {
                let title: String = row["title"]
                let key: String = row["ratingKey"]
                for artist in [row["artist"] as String, row["albumArtist"] as String] where !artist.isEmpty {
                    byName[Self.foldName(title) + "|" + Self.foldName(artist)] = byName[Self.foldName(title) + "|" + Self.foldName(artist)] ?? key
                }
            }
            return songs.map { song in
                if let id = song.mbid?.lowercased(), let key = byMbid[id] { return key }
                return byName[Self.foldName(song.title) + "|" + Self.foldName(song.artist)]
            }
        }
    }
}
