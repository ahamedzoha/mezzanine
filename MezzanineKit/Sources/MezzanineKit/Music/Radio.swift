import Foundation

// MARK: - Stations

/// A radio station built on this Mac from read-only calls (Plex's own stations are only
/// playable through play queues, which Mezzanine never creates). The station rides in the
/// queue's context, so a refill knows where more songs come from after a relaunch too.
public enum RadioStation: Sendable, Hashable, Codable {
    /// The whole library, leaning towards songs that are played and rated.
    case library
    /// Songs few people have played (`ratingCount` low first).
    case deepCuts
    /// Songs in year order, walking forward from `from` (wrapping back to the oldest year).
    case years(from: Int)
    /// A random album start to finish, then another.
    case randomAlbum
    /// Songs by an artist and by artists like them.
    case artist(key: String, name: String)
    /// An album's sound: its songs' nearest neighbours.
    case album(key: String, name: String)
    /// One song's sound, widening from there.
    case track(key: String, name: String)
    /// DJ: each song leads to the one nearest it, so the sound wanders.
    case drift(seed: String)
    /// DJ: the queued songs, each followed by one that sounds like it (refills don't apply).
    case echo
    /// A path of songs from one song's sound to another's (ends there).
    case path(from: String, to: String)
    /// "Keep playing similar": what plays after a queue runs out, near its last songs.
    case continuation(seed: String)

    /// Whether the station keeps adding songs as it plays.
    public var refills: Bool {
        switch self {
        case .echo, .path: return false
        default: return true
        }
    }

    /// Whether songs come from the server's sonic analysis (`/nearest`, `/similar`, `computePath`)
    /// rather than the local index alone.
    public var usesSonicAnalysis: Bool {
        switch self {
        case .library, .deepCuts, .years, .randomAlbum: return false
        default: return true
        }
    }

    /// An album station plays whole albums in their order (`RadioPlanner` must not mix them).
    public var keepsOrder: Bool {
        switch self {
        case .randomAlbum, .years, .path, .echo: return true
        default: return false
        }
    }
}

// MARK: - Planner

/// A song the planner may choose: just enough to pick and space it.
public struct RadioCandidate: Sendable, Hashable {
    public var ratingKey: String
    /// The artist that separation spaces (the track artist's key, or a name when there is no key).
    public var artist: String
    public var album: String?
    /// Relative chance of being picked (1 = ordinary).
    public var weight: Double
    /// Plex's sonic distance from the seed (smaller is closer), when the candidate came from `/nearest`.
    public var distance: Double?

    public init(ratingKey: String, artist: String, album: String? = nil, weight: Double = 1, distance: Double? = nil) {
        self.ratingKey = ratingKey
        self.artist = artist
        self.album = album
        self.weight = weight
        self.distance = distance
    }
}

/// Chooses a station's next songs from a pool of candidates: no song from the recent history,
/// the same artist spaced apart, nothing past a sonic distance limit, weighted at random.
/// Pure (randomness comes in), so tests can seed it.
public struct RadioPlanner: Sendable, Hashable {
    /// The same artist at most once in this many songs in a row (soft: relaxed when nothing else is left).
    public var artistSeparation: Int
    /// The same album at most once in this many songs in a row (soft, like the artist rule).
    public var albumSeparation: Int
    /// Songs among the last this many played (or queued) never come back.
    public var historyWindow: Int
    /// Candidates further than this from the seed are dropped (when they carry a distance).
    public var maxDistance: Double?

    public init(artistSeparation: Int = 4, albumSeparation: Int = 6, historyWindow: Int = 150, maxDistance: Double? = nil) {
        self.artistSeparation = artistSeparation
        self.albumSeparation = albumSeparation
        self.historyWindow = historyWindow
        self.maxDistance = maxDistance
    }

    /// How many songs a refill adds, and when one is due: a few songs ahead, so the next song is
    /// always known (gapless and crossfade need it) without the queue growing without end.
    public static let batchSize = 12
    public static let refillBelow = 4

    /// What separation and history look at: the songs before the ones being picked, oldest first.
    public struct Recent: Sendable, Hashable {
        public var ratingKey: String
        public var artist: String
        public var album: String?

        public init(ratingKey: String, artist: String, album: String? = nil) {
            self.ratingKey = ratingKey
            self.artist = artist
            self.album = album
        }

        public init(_ track: QueuedTrack) {
            self.init(ratingKey: track.ratingKey, artist: Self.artistKey(track), album: track.albumKey ?? track.album)
        }

        /// The artist key separation compares: the album artist's key, else the artist's name.
        public static func artistKey(_ track: QueuedTrack) -> String {
            track.artistKey ?? track.artist.lowercased()
        }
    }

    /// The candidates left once history, duplicates and the distance limit have had their say,
    /// in the pool's order.
    public func eligible(_ pool: [RadioCandidate], recent: [Recent]) -> [RadioCandidate] {
        let played = Set(recent.suffix(historyWindow).map(\.ratingKey))
        var seen = Set<String>()
        return pool.filter { c in
            if played.contains(c.ratingKey) { return false }
            if let maxDistance, let d = c.distance, d > maxDistance { return false }
            return seen.insert(c.ratingKey).inserted
        }
    }

    /// Up to `count` songs picked at random by weight, spacing artists and albums.
    public func pick<G: RandomNumberGenerator>(_ count: Int, from pool: [RadioCandidate], recent: [Recent],
                                               using generator: inout G) -> [RadioCandidate] {
        var left = eligible(pool, recent: recent)
        var tail = recent.map { (artist: $0.artist, album: $0.album) }
        var out: [RadioCandidate] = []
        while out.count < count, !left.isEmpty {
            let choices = spaced(left, tail: tail)
            guard let chosen = weightedIndex(choices.map { left[$0].weight }, using: &generator) else { break }
            let index = choices[chosen]
            let c = left.remove(at: index)
            out.append(c)
            tail.append((c.artist, c.album))
        }
        return out
    }

    public func pick(_ count: Int, from pool: [RadioCandidate], recent: [Recent]) -> [RadioCandidate] {
        var generator = SystemRandomNumberGenerator()
        return pick(count, from: pool, recent: recent, using: &generator)
    }

    /// Up to `count` songs in the pool's own order (nearest first, a path, an album), skipping
    /// history and duplicates; a song whose artist just played moves back while others can go first.
    public func ordered(_ count: Int, from pool: [RadioCandidate], recent: [Recent], spacing: Bool = true) -> [RadioCandidate] {
        var left = eligible(pool, recent: recent)
        guard spacing else { return Array(left.prefix(count)) }
        var tail = recent.map { (artist: $0.artist, album: $0.album) }
        var out: [RadioCandidate] = []
        while out.count < count, !left.isEmpty {
            let index = spaced(left, tail: tail).first ?? 0
            let c = left.remove(at: index)
            out.append(c)
            tail.append((c.artist, c.album))
        }
        return out
    }

    /// Indexes of `left` that keep both spacing rules, else those that keep the artist rule, else
    /// all of them (a one-artist library still plays).
    private func spaced(_ left: [RadioCandidate], tail: [(artist: String, album: String?)]) -> [Int] {
        let artists = Set(tail.suffix(max(0, artistSeparation - 1)).map(\.artist))
        let albums = Set(tail.suffix(max(0, albumSeparation - 1)).compactMap(\.album))
        let both = left.indices.filter { !artists.contains(left[$0].artist) && !(left[$0].album.map(albums.contains) ?? false) }
        if !both.isEmpty { return both }
        let artistOnly = left.indices.filter { !artists.contains(left[$0].artist) }
        if !artistOnly.isEmpty { return artistOnly }
        return Array(left.indices)
    }

    private func weightedIndex<G: RandomNumberGenerator>(_ weights: [Double], using generator: inout G) -> Int? {
        let clean = weights.map { $0.isFinite ? max(0, $0) : 0 }
        let total = clean.reduce(0, +)
        guard !clean.isEmpty else { return nil }
        guard total > 0 else { return Int.random(in: 0..<clean.count, using: &generator) }
        var roll = Double.random(in: 0..<total, using: &generator)
        for (i, w) in clean.enumerated() {
            if roll < w { return i }
            roll -= w
        }
        return clean.count - 1
    }

    // MARK: Weights

    /// Library station weight: played songs a little more often, highly rated ones twice as
    /// often, low-rated and often-skipped ones rarely. `userRating` is Plex's 0–10.
    public static func libraryWeight(viewCount: Int, userRating: Double?, skipCount: Int?) -> Double {
        var w = 1 + 0.35 * log2(1 + Double(max(0, viewCount)))
        if let r = userRating, r > 0 {
            if r >= 8 { w *= 2 } else if r <= 4 { w *= 0.25 }
        }
        if let skips = skipCount, skips > 0 {
            let plays = Double(max(1, viewCount))
            w *= max(0.2, 1 - Double(skips) / (plays + Double(skips)))
        }
        return w
    }

    /// Sonic stations: closer songs are likelier (distance 0 counts 1, the limit about a third).
    public static func distanceWeight(_ distance: Double?, limit: Double) -> Double {
        guard let distance, limit > 0 else { return 1 }
        return max(0.05, 1 - 0.66 * min(1, distance / limit))
    }

    /// Years walks forward from `start`: the year to fetch after `last` (wraps to `oldest` past `newest`).
    public static func nextYear(after last: Int, oldest: Int, newest: Int) -> Int {
        last >= newest ? oldest : last + 1
    }
}

// MARK: - Queue

extension MusicQueue {
    /// The station behind the context, when the queue is a radio station.
    public var station: RadioStation? { context?.station }

    /// A station that refills is running low: time to fetch the next batch.
    public var needsRadioRefill: Bool {
        guard let station, station.refills, repeatMode == .off, current != nil else { return false }
        return remaining.count < RadioPlanner.refillBelow
    }

    /// What separation and history should look at before new songs are picked: history, the
    /// playing song and everything queued, oldest first.
    public var radioRecent: [RadioPlanner.Recent] {
        (history + [current].compactMap { $0 } + upNext).map(RadioPlanner.Recent.init)
    }
}
