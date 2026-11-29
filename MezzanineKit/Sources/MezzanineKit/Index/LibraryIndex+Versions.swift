import Foundation
import GRDB

/// Albums that are versions of one another: the same artist and the same title once edition words
/// ("Deluxe", "Remastered", "Extended Version") and punctuation are set aside (`TrackIdentity`).
public struct AlbumVersions: Sendable, Hashable {
    /// Each group's rating keys, the version to show first leading.
    public var groups: [[String]] = []

    public init(groups: [[String]] = []) {
        self.groups = groups
    }

    /// Every album that another version stands in for (hidden while versions are grouped).
    public var hidden: Set<String> { Set(groups.flatMap { $0.dropFirst() }) }

    /// The group an album belongs to, or nil when it has no other version.
    public func group(of ratingKey: String) -> [String]? {
        groups.first { $0.contains(ratingKey) }
    }

    /// One album row's facts that decide which version leads.
    public struct Album: Sendable, Hashable {
        public var ratingKey: String
        public var artistKey: String
        public var title: String
        public var songs: Int
        /// Songs in lossless or better files.
        public var losslessSongs: Int
        public var addedAt: Double

        public init(ratingKey: String, artistKey: String, title: String, songs: Int, losslessSongs: Int, addedAt: Double) {
            self.ratingKey = ratingKey
            self.artistKey = artistKey
            self.title = title
            self.songs = songs
            self.losslessSongs = losslessSongs
            self.addedAt = addedAt
        }
    }

    /// Groups albums. The leader has the most songs, then the most lossless songs, then was added
    /// first. Untitled albums never group.
    public static func grouping(_ albums: [Album]) -> AlbumVersions {
        var buckets: [String: [Album]] = [:]
        for album in albums {
            let key = TrackIdentity.parseTitle(album.title).key
            guard !key.isEmpty else { continue }
            buckets["\(album.artistKey)|\(key)", default: []].append(album)
        }
        let groups = buckets.values.filter { $0.count > 1 }.map { members in
            members.sorted {
                ($0.songs, $0.losslessSongs, -$0.addedAt, $1.ratingKey) > ($1.songs, $1.losslessSongs, -$1.addedAt, $0.ratingKey)
            }.map(\.ratingKey)
        }
        return AlbumVersions(groups: groups.sorted { $0[0] < $1[0] })
    }
}

extension LibraryIndex {
    /// The album version groups in a music section.
    public func albumVersions(section: String) throws -> AlbumVersions {
        let lossless = "(lower(t.audioCodec) IN (\(MusicFacetSQL.losslessCodecs)) OR lower(t.audioCodec) LIKE 'pcm_%')"
        let rows = try pool.read { db in
            try Row.fetchAll(db, sql: """
                SELECT a.ratingKey, a.parentRatingKey, a.title, COALESCE(a.addedAt, 0) AS addedAt,
                       COUNT(t.ratingKey) AS songs, COALESCE(SUM(CASE WHEN \(lossless) THEN 1 ELSE 0 END), 0) AS losslessSongs
                FROM item a LEFT JOIN item t ON t.parentRatingKey = a.ratingKey AND t.kind = 'track'
                WHERE a.section = ? AND a.kind = 'album'
                GROUP BY a.ratingKey
                """, arguments: [section])
        }
        return AlbumVersions.grouping(rows.map { row in
            AlbumVersions.Album(ratingKey: row["ratingKey"], artistKey: row["parentRatingKey"] ?? "", title: row["title"],
                                songs: row["songs"], losslessSongs: row["losslessSongs"], addedAt: row["addedAt"])
        })
    }
}
