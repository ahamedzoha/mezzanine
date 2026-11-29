import Foundation
import MezzanineKit
import SwiftUI

/// Radio built on this Mac: stations, Start Radio from any song, album or artist, the two DJs,
/// a path between two songs, and "keep playing similar" when a queue runs out. Every server call
/// is a GET (`/nearest`, `/similar`, `computePath`); the library-wide stations read only the index.
/// Plex play queues are never created.
@MainActor
@Observable
final class MusicRadio {
    /// Settings ▸ Music: when a queue ends, carry on with songs like its last ones.
    static let keepPlayingKey = "music.keepPlayingSimilar"
    /// Sonic distance past which a neighbour stops counting as alike.
    static let maxDistance = 0.6

    /// The station being started (tiles show a spinner); nil when idle.
    private(set) var starting: RadioStation?
    /// Why the last start found nothing, said once on the page.
    private(set) var failure: String?

    @ObservationIgnored private weak var session: SessionStore?
    @ObservationIgnored private weak var library: LibraryStore?
    @ObservationIgnored private weak var music: MusicSession?
    @ObservationIgnored private weak var commands: AppCommandCenter?
    @ObservationIgnored private var refillTask: Task<Void, Never>?
    @ObservationIgnored private var startGeneration = 0
    /// Similar artists per artist key, asked once per run.
    @ObservationIgnored private var similarArtists: [String: [String]] = [:]
    @ObservationIgnored private var planner = RadioPlanner(maxDistance: MusicRadio.maxDistance)

    func configure(session: SessionStore, library: LibraryStore, music: MusicSession, commands: AppCommandCenter) {
        self.session = session
        self.library = library
        self.music = music
        self.commands = commands
        music.refillHandler = { [weak self] in self?.refillIfNeeded() }
    }

    var keepsPlayingSimilar: Bool {
        UserDefaults.standard.object(forKey: Self.keepPlayingKey) as? Bool ?? true
    }

    private var section: String? {
        commands?.musicSections.first?.key
    }

    // MARK: Starting

    /// Replaces the queue with a station and plays it.
    func start(_ station: RadioStation, title: String) {
        startGeneration += 1
        let generation = startGeneration
        starting = station
        failure = nil
        refillTask?.cancel()
        Task {
            defer { if generation == startGeneration { starting = nil } }
            let tracks = await firstBatch(for: station)
            guard generation == startGeneration, let music else { return }
            guard !tracks.isEmpty else {
                failure = "Nothing to play for \(title) yet."
                AccessibilityNotification.Announcement(failure ?? "").post()
                return
            }
            log("start \(Self.tag(station)) \(tracks.count)")
            music.play(tracks: tracks, contextTitle: title, contextKind: station == .echo ? .mix : .radio, station: station)
        }
    }

    /// Start Radio on an artist, album or song.
    func startRadio(from item: PlexMetadata) {
        guard let station = Self.station(for: item) else { return }
        start(station, title: MusicFormat.stationTitle(station, seedTitle: item.title))
    }

    /// Start Radio on the playing song (⌃⌘R).
    func startRadioFromPlaying() {
        guard let current = music?.queue.current else { return }
        let station = RadioStation.track(key: current.ratingKey, name: current.title)
        start(station, title: MusicFormat.stationTitle(station, seedTitle: current.title))
    }

    /// DJ Echo on the current queue: each queued song followed by one that sounds like it.
    func echoQueue() {
        guard let music, let current = music.queue.current else { return }
        let queued = Array(music.queue.upNext.prefix(30))
        startGeneration += 1
        let generation = startGeneration
        starting = .echo
        Task {
            defer { if generation == startGeneration { starting = nil } }
            var recent = music.queue.radioRecent
            var out: [QueuedTrack] = []
            for song in [current] + queued {
                if song.id != current.id { out.append(song) }
                guard let match = await nearestPicks(song.ratingKey, count: 1, recent: recent, ordered: true).first else { continue }
                out.append(match)
                recent.append(RadioPlanner.Recent(match))
            }
            guard generation == startGeneration, !out.isEmpty else { return }
            log("echo \(out.count)")
            music.replaceUpNext(with: out, context: QueueContext(kind: .mix, title: MusicFormat.stationTitle(.echo, seedTitle: nil), station: .echo))
        }
    }

    static func station(for item: PlexMetadata) -> RadioStation? {
        switch item.kind {
        case .artist: return .artist(key: item.ratingKey, name: item.title)
        case .album: return .album(key: item.ratingKey, name: item.title)
        case .track: return .track(key: item.ratingKey, name: item.title)
        default: return nil
        }
    }

    /// Drift from the playing song.
    func startDriftFromPlaying() {
        guard let current = music?.queue.current else { return }
        start(.drift(seed: current.ratingKey), title: MusicFormat.stationTitle(.drift(seed: current.ratingKey), seedTitle: nil))
    }

    // MARK: Page

    /// The four stations, in the page's order.
    static let stations: [RadioStation] = [.library, .deepCuts, .years(from: 0), .randomAlbum]

    /// The years the library's songs span (Year by Year's decades); read with the tiles.
    private(set) var yearSpan: ClosedRange<Int>?

    /// Tiles with the covers each station would draw from (most played, least listened, oldest, random).
    func tiles(for stations: [RadioStation]) async -> [StationTileModel] {
        guard let index = library?.index, let section else { return [] }
        let rows = await indexRows()
        yearSpan = await Task.detached { try? index.trackYears(section: section) }.value
        func albums(_ ordered: [RadioRow]) -> [String] {
            var seen = Set<String>()
            return ordered.compactMap(\.albumKey).filter { seen.insert($0).inserted }.prefix(4).map { $0 }
        }
        var out: [StationTileModel] = []
        for station in stations {
            let keys: [String] = switch station {
            case .library: albums(rows.sorted { $0.viewCount > $1.viewCount })
            case .deepCuts: albums(rows.sorted { ($0.ratingCount ?? 0) < ($1.ratingCount ?? 0) })
            case .years: albums(rows.filter { ($0.year ?? 0) > 0 }.sorted { ($0.year ?? 0) < ($1.year ?? 0) })
            default: albums(rows.shuffled())
            }
            let covers = await Task.detached { keys.map { (try? index.musicDetail($0))?.thumb } }.value
            // Year by Year starts in a random year the library has.
            var shown = station
            if case .years = station, let span = yearSpan { shown = .years(from: Int.random(in: span)) }
            out.append(StationTileModel(station: shown, covers: covers))
        }
        return out
    }

    /// The DJs' covers: what is playing and what comes next.
    func playingCovers() -> [String?] {
        guard let queue = music?.queue else { return [] }
        var seen = Set<String>()
        return ([queue.current].compactMap { $0 } + queue.upNext + queue.history.reversed())
            .compactMap(\.thumb).filter { seen.insert($0).inserted }.prefix(4).map { $0 }
    }

    /// The playing song as an item (Bridge's From).
    func playingSong() -> PlexMetadata? {
        guard let key = music?.queue.current?.ratingKey else { return nil }
        return try? library?.index?.musicDetail(key)
    }

    // MARK: Refilling

    /// Called by the session whenever the queue moves or changes.
    func refillIfNeeded() {
        guard refillTask == nil, let music else { return }
        let queue = music.queue
        // End of Queue sleep means: stop when what is queued now is over.
        if music.sleep.choice == .endOfQueue { return }
        let station: RadioStation
        if queue.needsRadioRefill, let s = queue.station {
            station = s
        } else if queue.needsMoreSimilar, keepsPlayingSimilar, let current = queue.current, queue.station?.refills != true {
            station = .continuation(seed: current.ratingKey)
        } else {
            return
        }
        let generation = startGeneration
        refillTask = Task {
            defer { refillTask = nil }
            let more = await nextBatch(for: station, queue: queue)
            guard generation == startGeneration, !Task.isCancelled, let music = self.music, !more.isEmpty,
                  music.queue.current?.id == queue.current?.id else { return }
            log("refill \(Self.tag(station)) \(more.count)")
            if case .continuation = station, music.queue.station != station {
                music.continueQueue(as: QueueContext(kind: .radio, title: MusicFormat.stationTitle(station, seedTitle: nil), station: station),
                                    tracks: more)
            } else {
                music.appendToContext(more)
            }
        }
    }

    // MARK: Batches

    private func firstBatch(for station: RadioStation) async -> [QueuedTrack] {
        switch station {
        case .path(let from, let to):
            return await pathTracks(from: from, to: to)
        case .track(let key, _), .drift(let key):
            // The seed plays first, then its neighbours.
            let seed = await tracks([key])
            let recent = seed.map(RadioPlanner.Recent.init)
            return seed + (await batch(for: station, recent: recent, last: seed.last))
        default:
            return await batch(for: station, recent: music?.queue.radioRecent ?? [], last: nil)
        }
    }

    private func nextBatch(for station: RadioStation, queue: MusicQueue) async -> [QueuedTrack] {
        await batch(for: station, recent: queue.radioRecent, last: queue.upNext.last ?? queue.current)
    }

    private func batch(for station: RadioStation, recent: [RadioPlanner.Recent], last: QueuedTrack?) async -> [QueuedTrack] {
        let count = RadioPlanner.batchSize
        switch station {
        case .library:
            let rows = await indexRows()
            let pool = rows.map { $0.candidate(weight: RadioPlanner.libraryWeight(viewCount: $0.viewCount, userRating: $0.userRating, skipCount: $0.skipCount)) }
            return await tracks(planner.pick(count, from: pool, recent: recent).map(\.ratingKey))
        case .deepCuts:
            // The least-listened quarter of the library, unplayed songs likelier.
            let rows = await indexRows().sorted { ($0.ratingCount ?? 0) < ($1.ratingCount ?? 0) }
            let pool = rows.prefix(max(80, rows.count / 4)).map { $0.candidate(weight: $0.viewCount == 0 ? 2 : 1) }
            return await tracks(planner.pick(count, from: Array(pool), recent: recent).map(\.ratingKey))
        case .years(let from):
            return await yearTracks(startingAt: last?.year.map { $0 } ?? from, recent: recent, count: count)
        case .randomAlbum:
            return await randomAlbum(recent: recent)
        case .artist(let key, _):
            return await artistTracks(key, recent: recent, count: count)
        case .album(let key, _):
            return await albumNeighbours(key, recent: recent, count: count)
        case .track(let key, _):
            // Around the seed first; once that runs dry, around the newest song.
            var picks = await nearestPicks(key, count: count, recent: recent, ordered: false)
            if picks.count < count / 2, let last { picks += await nearestPicks(last.ratingKey, count: count - picks.count, recent: recent + picks.map(RadioPlanner.Recent.init), ordered: false) }
            return picks.isEmpty ? await fallback(near: last, recent: recent) : picks
        case .drift(let seed):
            return await driftTracks(from: last?.ratingKey ?? seed, recent: recent, count: 6)
        case .continuation(let seed):
            // Around the last few songs, so it follows what was playing.
            let keys = ([last?.ratingKey].compactMap { $0 } + recent.suffix(3).map(\.ratingKey) + [seed])
            var seen = Set<String>()
            let seeds = keys.filter { seen.insert($0).inserted }
            let share = max(4, count / max(1, seeds.count))
            var picks: [QueuedTrack] = []
            for key in seeds where picks.count < count {
                picks += await nearestPicks(key, count: min(share, count - picks.count), recent: recent + picks.map(RadioPlanner.Recent.init), ordered: false)
            }
            return picks.isEmpty ? await fallback(near: last, recent: recent) : picks
        case .echo, .path:
            return []
        }
    }

    /// Songs near `key` (Plex's sonic analysis), spaced and either nearest-first or weighted.
    private func nearestPicks(_ key: String, count: Int, recent: [RadioPlanner.Recent], ordered: Bool) async -> [QueuedTrack] {
        guard let client = session?.client, count > 0 else { return [] }
        let found = (try? await client.nearest(track: key, limit: 60, maxDistance: Self.maxDistance)) ?? []
        let byKey = Dictionary(found.map { ($0.ratingKey, $0) }, uniquingKeysWith: { a, _ in a })
        let pool = found.map { m in
            RadioCandidate(ratingKey: m.ratingKey, artist: m.grandparentRatingKey ?? (m.grandparentTitle ?? "").lowercased(),
                           album: m.parentRatingKey, weight: RadioPlanner.distanceWeight(m.distance, limit: Self.maxDistance),
                           distance: m.distance)
        }
        let chosen = ordered ? planner.ordered(count, from: pool, recent: recent) : planner.pick(count, from: pool, recent: recent)
        return await library?.queuedTracks(chosen.compactMap { byKey[$0.ratingKey] }) ?? []
    }

    private func driftTracks(from start: String, recent: [RadioPlanner.Recent], count: Int) async -> [QueuedTrack] {
        var out: [QueuedTrack] = []
        var key = start
        var seen = recent
        for _ in 0..<count {
            guard let next = await nearestPicks(key, count: 1, recent: seen, ordered: true).first else { break }
            out.append(next)
            seen.append(RadioPlanner.Recent(next))
            key = next.ratingKey
        }
        return out.isEmpty ? await fallback(near: nil, recent: recent) : out
    }

    private func artistTracks(_ key: String, recent: [RadioPlanner.Recent], count: Int) async -> [QueuedTrack] {
        var kin = similarArtists[key]
        if kin == nil, let client = session?.client {
            let similar = (try? await client.similar(key, limit: 20)) ?? []
            let near = (try? await client.nearest(track: key, limit: 15, maxDistance: Self.maxDistance)) ?? []
            kin = (similar + near).filter { $0.kind == .artist }.map(\.ratingKey)
            similarArtists[key] = kin
        }
        let family = Set([key] + (kin ?? []))
        let rows = await indexRows().filter { family.contains($0.artist) }
        // The artist's own songs about a third of the time.
        let ownShare = 0.35
        let own = Double(rows.filter { $0.artist == key }.count), others = Double(rows.count) - own
        let pool = rows.map { row in
            let base = RadioPlanner.libraryWeight(viewCount: row.viewCount, userRating: row.userRating, skipCount: row.skipCount)
            let share = row.artist == key ? ownShare / max(1, own) : (1 - ownShare) / max(1, others)
            return row.candidate(weight: base * share)
        }
        return await tracks(planner.pick(count, from: pool, recent: recent).map(\.ratingKey))
    }

    private func albumNeighbours(_ key: String, recent: [RadioPlanner.Recent], count: Int) async -> [QueuedTrack] {
        let near = (try? await session?.client?.nearest(track: key, limit: 12, maxDistance: Self.maxDistance)) ?? []
        let albums = [key] + near.filter { $0.kind == .album }.map(\.ratingKey)
        guard let index = library?.index else { return [] }
        let keys = await Task.detached { albums.flatMap { (try? index.albumTrackKeys($0)) ?? [] } }.value
        let rows = await Task.detached { (try? index.radioRows(keys: keys)) ?? [] }.value
        let pool = rows.map { $0.candidate(weight: $0.albumKey == key ? 2 : 1) }
        return await tracks(planner.pick(count, from: pool, recent: recent).map(\.ratingKey))
    }

    private func yearTracks(startingAt year: Int, recent: [RadioPlanner.Recent], count: Int) async -> [QueuedTrack] {
        guard let index = library?.index, let section else { return [] }
        let span = await Task.detached { try? index.trackYears(section: section) }.value
        guard let span else { return [] }
        var keys: [String] = []
        var seen = recent
        var y = min(max(year, span.lowerBound), span.upperBound)
        // Walk forward a year at a time until the batch is full (or the library went round once).
        for _ in 0...(span.upperBound - span.lowerBound) where keys.count < count {
            let found = await Task.detached { [y] in try? index.tracks(section: section, fromYear: y) }.value
            guard let found else { break }
            let rows = await Task.detached { (try? index.radioRows(keys: found.keys)) ?? [] }.value
            let picks = planner.ordered(count - keys.count, from: rows.map { $0.candidate() }, recent: seen)
            keys += picks.map(\.ratingKey)
            seen += picks.map { RadioPlanner.Recent(ratingKey: $0.ratingKey, artist: $0.artist, album: $0.album) }
            // A year with songs still to come stays; a used-up year moves on.
            if keys.count < count { y = RadioPlanner.nextYear(after: found.year, oldest: span.lowerBound, newest: span.upperBound) }
        }
        return await tracks(keys)
    }

    private func randomAlbum(recent: [RadioPlanner.Recent]) async -> [QueuedTrack] {
        guard let index = library?.index, let section else { return [] }
        let played = Set(recent.suffix(200).compactMap(\.album))
        let keys = await Task.detached { () -> [String] in
            guard let album = try? index.randomAlbum(section: section, excluding: played) else { return [] }
            return (try? index.albumTrackKeys(album)) ?? []
        }.value
        return await tracks(keys)
    }

    private func pathTracks(from: String, to: String) async -> [QueuedTrack] {
        guard let client = session?.client, let section else { return [] }
        let path = (try? await client.computePath(section: section, start: from, end: to)) ?? []
        let pool = path.map { RadioCandidate(ratingKey: $0.ratingKey, artist: $0.grandparentRatingKey ?? "") }
        let keep = Set(planner.ordered(path.count, from: pool, recent: [], spacing: false).map(\.ratingKey))
        return await library?.queuedTracks(path.filter { keep.contains($0.ratingKey) }) ?? []
    }

    /// No sonic analysis (or the server is away): the library station, which never fails while
    /// the index has songs.
    private func fallback(near last: QueuedTrack?, recent: [RadioPlanner.Recent]) async -> [QueuedTrack] {
        log("fallback to library")
        let rows = await indexRows()
        let artist = last.map(RadioPlanner.Recent.artistKey)
        let pool = rows.map { $0.candidate(weight: $0.artist == artist ? 3 : 1) }
        return await tracks(planner.pick(RadioPlanner.batchSize, from: pool, recent: recent).map(\.ratingKey))
    }

    // MARK: Index

    private func indexRows() async -> [RadioRow] {
        guard let index = library?.index, let section else { return [] }
        return await Task.detached(priority: .userInitiated) { (try? index.radioRows(section: section)) ?? [] }.value
    }

    /// Queue entries for keys, in their order: the index first, the server for any it lacks.
    private func tracks(_ keys: [String]) async -> [QueuedTrack] {
        guard !keys.isEmpty, let library else { return [] }
        let index = library.index
        var items = await Task.detached { (try? index?.trackMetadata(keys)) ?? [] }.value
        let have = Set(items.map(\.ratingKey))
        let missing = keys.filter { !have.contains($0) }
        if !missing.isEmpty, let client = session?.client {
            items += (try? await client.musicMetadata(keys: missing)) ?? []
        }
        let byKey = Dictionary(items.map { ($0.ratingKey, $0) }, uniquingKeysWith: { a, _ in a })
        return await library.queuedTracks(keys.compactMap { byKey[$0] })
    }

    // MARK: Debug

    /// The station's kind without its seed ("drift", "years").
    static func kind(_ station: RadioStation) -> String {
        String(tag(station).split(separator: ":").first ?? "")
    }

    static func tag(_ station: RadioStation) -> String {
        switch station {
        case .library: "library"
        case .deepCuts: "deepCuts"
        case .years(let y): "years:\(y)"
        case .randomAlbum: "randomAlbum"
        case .artist(let k, _): "artist:\(k)"
        case .album(let k, _): "album:\(k)"
        case .track(let k, _): "track:\(k)"
        case .drift(let k): "drift:\(k)"
        case .echo: "echo"
        case .path(let a, let b): "path:\(a)-\(b)"
        case .continuation(let k): "more:\(k)"
        }
    }

    /// DEBUG test output; rating keys only.
    private func log(_ message: @autoclosure () -> String) {
        #if DEBUG
        print("RADIO \(message())")
        #endif
    }
}
