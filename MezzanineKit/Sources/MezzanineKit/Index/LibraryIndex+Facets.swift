import Foundation
import GRDB

/// Whether music has been played (Plex's play counts).
public enum MusicPlays: String, Sendable, Hashable, Codable, CaseIterable {
    case never, played

    public var label: String {
        switch self {
        case .never: return "Never Played"
        case .played: return "Played"
        }
    }
}

/// One value of a facet and how many items carry it.
public struct FacetValue: Sendable, Hashable, Identifiable {
    public let value: String
    public let count: Int
    public var id: String { value }

    public init(_ value: String, _ count: Int) {
        self.value = value
        self.count = count
    }
}

/// What a music page can be narrowed by, each list most common first, computed over the page's
/// kind in one section. Empty lists mean the library has no such data (the menu hides them).
public struct MusicFacets: Sendable, Hashable {
    public var genres: [FacetValue] = []
    public var styles: [FacetValue] = []
    public var moods: [FacetValue] = []
    public var countries: [FacetValue] = []
    public var labels: [FacetValue] = []
    /// "1990" for the 1990s, newest first.
    public var decades: [FacetValue] = []
    /// `AlbumType` raw values.
    public var albumTypes: [FacetValue] = []
    /// `AudioQuality.Tier` raw values, in tier order.
    public var qualities: [FacetValue] = []
    public var plays: [FacetValue] = []

    public init() {}
}

/// SQL over `item` for the music facets, shared by queries and smart rules.
enum MusicFacetSQL {
    static let losslessCodecs = AudioQuality.losslessCodecs.sorted().map { "'\($0)'" }.joined(separator: ",")

    /// A song row (alias `t`) of this tier.
    static func trackTier(_ tier: AudioQuality.Tier, alias t: String = "t") -> String {
        let lossless = "(lower(\(t).audioCodec) IN (\(losslessCodecs)) OR lower(\(t).audioCodec) LIKE 'pcm_%')"
        let hiRes = "(COALESCE(\(t).bitDepth, 16) > 16 OR COALESCE(\(t).samplingRate, 44100) > 48000)"
        switch tier {
        case .lossy: return "(\(t).audioCodec IS NOT NULL AND NOT \(lossless))"
        case .lossless: return "(\(lossless) AND NOT \(hiRes))"
        case .hiRes: return "(\(lossless) AND \(hiRes))"
        }
    }

    /// `item` matches the tier: a song by its own file, an album or artist when any of its songs does.
    static func quality(_ tier: AudioQuality.Tier) -> String {
        """
        (CASE item.kind
            WHEN 'track' THEN \(trackTier(tier, alias: "item"))
            WHEN 'album' THEN EXISTS (SELECT 1 FROM item t WHERE t.parentRatingKey = item.ratingKey AND t.kind = 'track' AND \(trackTier(tier)))
            WHEN 'artist' THEN EXISTS (SELECT 1 FROM item t WHERE t.grandparentRatingKey = item.ratingKey AND t.kind = 'track' AND \(trackTier(tier)))
            ELSE 0 END)
        """
    }

    /// Albums and artists count as played when any of their songs is (Plex's own counts on
    /// containers lag behind their songs).
    static func plays(_ plays: MusicPlays) -> String {
        let played = """
            (item.viewCount > 0 OR COALESCE(item.viewedLeafCount, 0) > 0
             OR (item.kind = 'album' AND EXISTS (SELECT 1 FROM item t WHERE t.parentRatingKey = item.ratingKey AND t.viewCount > 0))
             OR (item.kind = 'artist' AND EXISTS (SELECT 1 FROM item t WHERE t.grandparentRatingKey = item.ratingKey AND t.viewCount > 0)))
            """
        return plays == .played ? played : "NOT \(played)"
    }
}

extension LibraryIndex {
    /// The facets of one kind ("artist", "album" or "track") in a section, for the Filter menu.
    public func musicFacets(section: String, kind: String) throws -> MusicFacets {
        try pool.read { db in
            var out = MusicFacets()
            let rows = try Row.fetchAll(db, sql: """
                SELECT genres, styles, moods, countries, studio, year, albumType FROM item WHERE section = ? AND kind = ?
                """, arguments: [section, kind])
            var genres: [String: Int] = [:], styles: [String: Int] = [:], moods: [String: Int] = [:], countries: [String: Int] = [:]
            var labels: [String: Int] = [:], decades: [Int: Int] = [:], types: [String: Int] = [:]
            func tally(_ wrapped: String, into counts: inout [String: Int]) {
                for tag in wrapped.split(separator: "|") where !tag.isEmpty { counts[String(tag), default: 0] += 1 }
            }
            for row in rows {
                tally(row["genres"] ?? "", into: &genres)
                tally(row["styles"] ?? "", into: &styles)
                tally(row["moods"] ?? "", into: &moods)
                tally(row["countries"] ?? "", into: &countries)
                if let label: String = row["studio"], !label.isEmpty { labels[label, default: 0] += 1 }
                if let year: Int = row["year"], year > 0 { decades[year / 10 * 10, default: 0] += 1 }
                if let type: String = row["albumType"], !type.isEmpty { types[type, default: 0] += 1 }
            }
            func ranked(_ counts: [String: Int]) -> [FacetValue] {
                counts.sorted { $0.value == $1.value ? $0.key.localizedStandardCompare($1.key) == .orderedAscending : $0.value > $1.value }
                    .map { FacetValue($0.key, $0.value) }
            }
            out.genres = ranked(genres)
            out.styles = ranked(styles)
            out.moods = ranked(moods)
            out.countries = ranked(countries)
            out.labels = ranked(labels)
            out.decades = decades.sorted { $0.key > $1.key }.map { FacetValue(String($0.key), $0.value) }
            out.albumTypes = ranked(types)
            for tier in AudioQuality.Tier.allCases {
                let n = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM item WHERE section = ? AND kind = ? AND \(MusicFacetSQL.quality(tier))",
                                         arguments: [section, kind]) ?? 0
                if n > 0 { out.qualities.append(FacetValue(tier.rawValue, n)) }
            }
            for plays in MusicPlays.allCases {
                let n = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM item WHERE section = ? AND kind = ? AND \(MusicFacetSQL.plays(plays))",
                                         arguments: [section, kind]) ?? 0
                if n > 0 { out.plays.append(FacetValue(plays.rawValue, n)) }
            }
            return out
        }
    }
}
