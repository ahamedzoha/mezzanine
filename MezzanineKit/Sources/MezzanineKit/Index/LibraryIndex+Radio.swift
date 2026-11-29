import Foundation
import GRDB

/// One track as the radio stations see it: the columns they pick and space by, without the JSON.
public struct RadioRow: Sendable, Hashable {
    public var ratingKey: String
    /// The album artist's key (what `RadioPlanner.Recent.artistKey` compares), else the name.
    public var artist: String
    public var albumKey: String?
    public var year: Int?
    public var viewCount: Int
    public var userRating: Double?
    public var skipCount: Int?
    /// How many listeners the song has on Last.fm-style counts Plex keeps (`ratingCount`).
    public var ratingCount: Int?

    public init(ratingKey: String, artist: String, albumKey: String? = nil, year: Int? = nil, viewCount: Int = 0,
                userRating: Double? = nil, skipCount: Int? = nil, ratingCount: Int? = nil) {
        self.ratingKey = ratingKey
        self.artist = artist
        self.albumKey = albumKey
        self.year = year
        self.viewCount = viewCount
        self.userRating = userRating
        self.skipCount = skipCount
        self.ratingCount = ratingCount
    }

    public func candidate(weight: Double = 1, distance: Double? = nil) -> RadioCandidate {
        RadioCandidate(ratingKey: ratingKey, artist: artist, album: albumKey, weight: weight, distance: distance)
    }
}

/// What the radio stations read from the index: everything local, so a station starts at once
/// and asks the server nothing for the library-wide ones.
extension LibraryIndex {
    /// Every track of a music section, light.
    public func radioRows(section: String) throws -> [RadioRow] {
        try pool.read { db in
            try Row.fetchAll(db, sql: """
                SELECT ratingKey, grandparentRatingKey, grandparentTitle, parentRatingKey, year, viewCount,
                       userRating, skipCount, ratingCount
                FROM item WHERE section = ? AND kind = 'track'
                """, arguments: [section]).map(Self.radioRow)
        }
    }

    /// Light rows for the given tracks (those the index has), in no set order.
    public func radioRows(keys: [String]) throws -> [RadioRow] {
        guard !keys.isEmpty else { return [] }
        return try pool.read { db in
            var out: [RadioRow] = []
            for chunk in keys.chunked(into: 500) {
                out += try Row.fetchAll(db, sql: """
                    SELECT ratingKey, grandparentRatingKey, grandparentTitle, parentRatingKey, year, viewCount,
                           userRating, skipCount, ratingCount
                    FROM item WHERE kind = 'track' AND ratingKey IN (\(chunk.map { _ in "?" }.joined(separator: ",")))
                    """, arguments: StatementArguments(chunk)).map(Self.radioRow)
            }
            return out
        }
    }

    /// The oldest and newest year a section's tracks carry.
    public func trackYears(section: String) throws -> ClosedRange<Int>? {
        try pool.read { db in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT MIN(year) AS lo, MAX(year) AS hi FROM item
                WHERE section = ? AND kind = 'track' AND year > 0
                """, arguments: [section]),
                let lo = row["lo"] as Int?, let hi = row["hi"] as Int? else { return nil }
            return lo...hi
        }
    }

    /// The first year at or after `year` that has tracks (wrapping to the oldest), with them in album order.
    public func tracks(section: String, fromYear year: Int) throws -> (year: Int, keys: [String])? {
        try pool.read { db in
            let found = try Int.fetchOne(db, sql: """
                SELECT year FROM item WHERE section = ? AND kind = 'track' AND year >= ? ORDER BY year LIMIT 1
                """, arguments: [section, year])
                ?? Int.fetchOne(db, sql: """
                SELECT year FROM item WHERE section = ? AND kind = 'track' AND year > 0 ORDER BY year LIMIT 1
                """, arguments: [section])
            guard let found else { return nil }
            let keys = try String.fetchAll(db, sql: """
                SELECT ratingKey FROM item WHERE section = ? AND kind = 'track' AND year = ?
                ORDER BY RANDOM()
                """, arguments: [section, found])
            return (found, keys)
        }
    }

    /// A random album of the section with songs in the index, not one of `excluding`.
    public func randomAlbum(section: String, excluding: Set<String> = []) throws -> String? {
        try pool.read { db in
            let keys = try String.fetchAll(db, sql: """
                SELECT a.ratingKey FROM item a
                WHERE a.section = ? AND a.kind = 'album'
                  AND EXISTS (SELECT 1 FROM item t WHERE t.parentRatingKey = a.ratingKey AND t.kind = 'track')
                ORDER BY RANDOM() LIMIT 20
                """, arguments: [section])
            return keys.first { !excluding.contains($0) } ?? keys.first
        }
    }

    /// An album's tracks in disc and track order.
    public func albumTrackKeys(_ album: String) throws -> [String] {
        try pool.read { db in
            try String.fetchAll(db, sql: """
                SELECT ratingKey FROM item WHERE parentRatingKey = ? AND kind = 'track'
                ORDER BY COALESCE(parentIndex, 0), COALESCE("index", 0), titleSort
                """, arguments: [album])
        }
    }

    /// Full metadata for tracks by key (detail when fetched, else the listing), in `keys` order.
    public func trackMetadata(_ keys: [String]) throws -> [PlexMetadata] {
        try keys.compactMap { try musicDetail($0) }
    }

    private static func radioRow(_ row: Row) -> RadioRow {
        let name: String? = row["grandparentTitle"]
        return RadioRow(ratingKey: row["ratingKey"],
                        artist: (row["grandparentRatingKey"] as String?) ?? (name ?? "").lowercased(),
                        albumKey: row["parentRatingKey"], year: row["year"], viewCount: row["viewCount"] ?? 0,
                        userRating: row["userRating"], skipCount: row["skipCount"], ratingCount: row["ratingCount"])
    }
}
