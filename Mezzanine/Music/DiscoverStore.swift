import Foundation
import Observation
import MezzanineKit

/// Music ▸ Discover's data: Aurral's recommendations, charts, mixes, artist pages, your feedback
/// and requests, for the profile's Aurral. Matches everything to the Plex library by MusicBrainz id
/// (then by name) so what you already have opens in Plex instead of being offered again.
///
/// Writes (feedback, discovery mode, blocked tags, requests) print `ACTION aurral …` and send
/// nothing under `-MezzanineNoActivity YES`. Requests download real albums.
@MainActor @Observable
final class DiscoverStore {
    enum Phase: Equatable { case idle, loading, loaded, failed(String) }

    private(set) var feed: DiscoveryFeed? { didSet { recompute() } }
    private(set) var charts: TrendingCharts?
    private(set) var madeForYou: MadeForYou?
    private(set) var feedback: [DiscoveryFeedback] = []
    private(set) var blockedTags: [String] = []
    private(set) var mode: DiscoveryMode = .balanced { didSet { if mode != oldValue { recompute() } } }
    private(set) var phase: Phase = .idle
    /// Artists given "less" or "never" in this session, gone from every shelf at once.
    private(set) var hidden: Set<String> = [] { didSet { if hidden != oldValue { recompute() } } }
    /// Artists given "more" in this session (the card says so).
    private(set) var boosted: Set<String> = []
    private(set) var artists: [String: AurralArtist] = [:]
    private(set) var albumTracks: [String: [PreviewTrack]] = [:]
    private(set) var playlists: [String: AurralPlaylist] = [:]
    /// Album requests made here: release group → state.
    private(set) var requests: [String: RequestState] = [:]
    private(set) var queue: [AurralActivity] = []
    private(set) var history: [AurralActivity] = []
    /// Shown once under the page after a write fails.
    var notice: String?

    enum RequestState: Equatable {
        case sending
        case requested
        case alreadyThere
        case failed(String)
    }

    @ObservationIgnored private weak var services: ServiceRegistry?
    @ObservationIgnored private weak var library: LibraryStore?
    @ObservationIgnored private var images: ImagePipeline?
    @ObservationIgnored private var section: String?
    @ObservationIgnored private var artistMap: [String: String] = [:]
    @ObservationIgnored private var albumMap: [String: String] = [:]
    @ObservationIgnored private var nameMap: [String: String] = [:]
    @ObservationIgnored private var loadedAt: Date?
    @ObservationIgnored private var loadedFor: UUID?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var activityTask: Task<Void, Never>?

    static var noActivity: Bool { ActivityReporter.isDisabled }

    func configure(services: ServiceRegistry, library: LibraryStore, images: ImagePipeline) {
        self.services = services
        self.library = library
        self.images = images
    }

    /// Aurral's address, for its pictures and previews given as paths.
    var base: URL? { services?.discovery?.config.address }

    // MARK: Previews and pictures

    /// The clip behind an Aurral preview path (asked with the key; Aurral redirects to Deezer).
    func previewURL(_ path: URL) async -> URL? {
        guard let client else { return nil }
        return try? await client.previewLocation(path)
    }

    @ObservationIgnored private var proxied: [URL: URL] = [:]
    @ObservationIgnored private var proxyFailed: Set<URL> = []
    @ObservationIgnored private var proxyWaiting = 0

    /// Where to load a picture from. Cover Art Archive answers slowly from here (5–25 s, sometimes
    /// not at all), so those go through Aurral's picture cache (about 3 s once, then instant); at
    /// most six cache requests run at a time. Aurral paths are made absolute.
    func displayURL(_ url: URL?) async -> URL? {
        guard let url else { return nil }
        guard url.host() != nil else { return resolve(url) }
        guard url.host()?.contains("coverartarchive.org") == true, let client else { return url }
        if let done = proxied[url] { return done }
        if proxyFailed.contains(url) { return url }
        while proxyWaiting >= 6 {
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled { return nil }
        }
        if let done = proxied[url] { return done }
        proxyWaiting += 1
        defer { proxyWaiting -= 1 }
        if let copy = try? await client.cachedImage(url) {
            proxied[url] = copy
            return copy
        }
        proxyFailed.insert(url)
        return url
    }

    /// An Aurral path made absolute (pictures and previews come as `/api/…`).
    func resolve(_ url: URL?) -> URL? {
        guard let url else { return nil }
        if url.host() != nil { return url }
        guard let base else { return nil }
        return URL(string: url.relativeString, relativeTo: base)?.absoluteURL
    }

    var client: AurralClient? { services?.discovery?.client }
    var isAvailable: Bool { services?.discovery != nil }

    // MARK: Loading

    /// Loads the feed, charts and mixes unless fresh (5 minutes). The three answer separately, so
    /// one slow provider doesn't hold the page.
    func load(section: String, force: Bool = false) async {
        guard let discovery = services?.discovery else { phase = .failed("Add Aurral in Settings ▸ Services."); return }
        self.section = section
        rebuildMaps()
        if !force, loadedFor == discovery.config.id, let loadedAt, Date().timeIntervalSince(loadedAt) < 300, feed != nil { return }
        if loadedFor != discovery.config.id { feed = nil; charts = nil; madeForYou = nil; artists = [:]; hidden = []; boosted = [] }
        generation += 1
        let asked = generation
        let client = discovery.client
        // Aurral's own pictures need the key; it goes to the Aurral host only.
        if let host = discovery.config.address?.host(), let key = services?.secret(discovery.config.id) {
            await images?.setHeaders(["X-Api-Key": key], host: host)
        }
        phase = feed == nil ? .loading : phase
        async let feedAnswer = attempt { try await client.discovery() }
        async let chartAnswer = attempt { try await client.trending() }
        async let mixAnswer = attempt { try await client.madeForYou() }
        async let feedbackAnswer = attempt { try await client.feedback() }
        async let blockedAnswer = attempt { try await client.blockedTags() }
        async let meAnswer = attempt { try await client.check() }
        let (f, c, m, fb, bt, me) = await (feedAnswer, chartAnswer, mixAnswer, feedbackAnswer, blockedAnswer, meAnswer)
        guard asked == generation else { return }
        // The admin key answers every call with nobody's (empty) recommendations: say why instead.
        if case .failure(let error) = me, let refusal = error as? ServiceError,
           refusal == .refused(AurralClient.sharedKeyMessage) {
            feed = nil; charts = nil; madeForYou = nil; feedback = []; blockedTags = []
            loadedFor = nil
            phase = .failed(AurralClient.sharedKeyMessage + ".")
            return
        }
        switch f {
        case .success(let value):
            feed = value
            mode = value.mode ?? mode
            phase = .loaded
            loadedAt = Date()
            loadedFor = discovery.config.id
        case .failure(let error):
            if feed == nil { phase = .failed(ServiceHealth(error).label) }
        }
        if case .success(let value) = c { charts = value }
        if case .success(let value) = m { madeForYou = value }
        if case .success(let value) = fb { feedback = value }
        if case .success(let value) = bt { blockedTags = value }
        Task { await refreshActivity() }
    }

    func artist(_ mbid: String) async -> AurralArtist? {
        if let cached = artists[mbid] { return cached }
        guard let client else { return nil }
        guard let answer = try? await client.artist(mbid) else { return nil }
        artists[mbid] = answer
        return answer
    }

    func tracks(ofAlbum releaseGroup: String) async -> [PreviewTrack] {
        if let cached = albumTracks[releaseGroup] { return cached }
        guard let client, let answer = try? await client.albumTracks(releaseGroup) else { return [] }
        albumTracks[releaseGroup] = answer
        return answer
    }

    func playlist(_ list: AurralPlaylist) async -> AurralPlaylist {
        if let cached = playlists[list.key] { return cached }
        guard let client, let answer = try? await client.playlist(provider: list.provider, id: list.id) else { return list }
        playlists[list.key] = answer
        return answer
    }

    func artists(tagged tag: String) async -> [DiscoveryArtist] {
        guard let client else { return [] }
        return ((try? await client.artists(tagged: [tag], limit: 40)) ?? []).filter { !hidden.contains($0.id) }
    }

    func search(_ text: String) async -> AurralSearchResults? {
        try? await client?.search(text)
    }

    // MARK: Plex

    private func rebuildMaps() {
        guard let section, let index = library?.index else { return }
        if let maps = try? index.musicBrainzMap(section: section) {
            artistMap = maps.artists
            albumMap = maps.albums
        }
        nameMap = (try? index.artistNameMap(section: section)) ?? [:]
        recompute()
    }

    /// The Plex artist for an Aurral artist: by MusicBrainz id, else by name.
    func plexArtist(mbid: String?, name: String) -> String? {
        if let mbid, let key = artistMap[mbid.lowercased()] { return key }
        return nameMap[LibraryIndex.foldName(name)]
    }

    func plexAlbum(mbid: String?) -> String? {
        mbid.flatMap { albumMap[$0.lowercased()] }
    }

    /// The Plex tracks for outside songs (a mix's), in order; songs Plex doesn't have are skipped.
    func plexTracks(_ songs: [PreviewTrack]) -> [PlexMetadata] {
        guard let section, let index = library?.index,
              let keys = try? index.trackKeys(section: section, songs: songs.map { ($0.trackMbid, $0.title, $0.artist) }) else { return [] }
        var seen = Set<String>()
        return keys.compactMap { $0 }.filter { seen.insert($0).inserted }.compactMap { try? index.musicDetail($0) }
    }

    // MARK: Recommendations as the page shows them

    // MARK: Derived lists (computed once per change, not per redraw)

    /// Suggestions still on the table (not hidden), ordered for the mode.
    private(set) var recommendations: [DiscoveryArtist] = []
    /// Not in the Plex library.
    private(set) var newToYou: [DiscoveryArtist] = []
    /// Suggested and already in the library.
    private(set) var owned: [DiscoveryArtist] = []
    /// Suggestions grouped by the artist they grew from, biggest groups first.
    private(set) var groups: [SeedGroup] = []
    /// The tags most suggestions share, with how many carry each.
    private(set) var tasteTags: [(tag: String, count: Int)] = []
    /// The artists suggestions grow from, once each (Aurral lists one per song it drew on).
    private(set) var seedArtists: [DiscoverySeed] = []
    /// What the mode is showing, in a few words (under the switch).
    private(set) var modeLine = ""

    struct SeedGroup: Identifiable {
        let seed: String
        let artists: [DiscoveryArtist]
        var id: String { seed }
    }

    func becauseYouLike(limit: Int = 6) -> [SeedGroup] { Array(groups.prefix(limit)) }

    private func recompute() {
        let pool = (feed?.recommendations ?? []).filter { !hidden.contains($0.id) }
        let ordered = Self.ordered(pool, for: mode)
        var fresh: [DiscoveryArtist] = [], have: [DiscoveryArtist] = []
        for artist in ordered {
            if plexArtist(mbid: artist.id, name: artist.name) == nil { fresh.append(artist) } else { have.append(artist) }
        }
        recommendations = ordered
        newToYou = fresh
        owned = have
        var bySeed: [String: [DiscoveryArtist]] = [:]
        for artist in fresh { if let seed = artist.sourceArtists.first { bySeed[seed, default: []].append(artist) } }
        groups = bySeed.filter { $0.value.count >= 3 }
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .map { SeedGroup(seed: $0.key, artists: $0.value) }
        var counts: [String: Int] = [:]
        for artist in ordered { for tag in Set(artist.matchedTags.map { $0.lowercased() }) { counts[tag, default: 0] += 1 } }
        tasteTags = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map { ($0.key, $0.value) }
        seedArtists = (feed?.basedOn ?? []).reduce(into: [DiscoverySeed]()) { out, seed in
            if !out.contains(where: { $0.name.caseInsensitiveCompare(seed.name) == .orderedSame }) { out.append(seed) }
        }
        let close = pool.filter { $0.tier == "safer" }.count
        let far = pool.filter { $0.tier == "deeper" }.count
        switch mode {
        case .safer: modeLine = "Closest to what you play first · \(close) close matches"
        case .balanced: modeLine = "Aurral’s mix of close and new · \(close) close, \(far) further out"
        case .deeper: modeLine = "Further from what you know first · \(far) further out"
        }
    }

    /// The mode as a lens over the pool, at once: each suggestion carries Aurral's tier (safer:
    /// close to your taste; deeper: further out). Familiar puts safer and balanced first, best match
    /// first; Adventurous puts deeper first; Balanced keeps Aurral's order. Aurral also gets the mode
    /// and uses it for its own ranking and next rebuild.
    static func ordered(_ list: [DiscoveryArtist], for mode: DiscoveryMode) -> [DiscoveryArtist] {
        func rank(_ a: DiscoveryArtist) -> Int {
            switch (mode, a.tier) {
            case (.safer, "safer"?): 0
            case (.safer, "balanced"?): 1
            case (.safer, _): 2
            case (.deeper, "deeper"?): 0
            case (.deeper, "balanced"?): 1
            case (.deeper, _): 2
            default: 0
            }
        }
        guard mode != .balanced else { return list }
        return list.enumerated().sorted { l, r in
            let a = rank(l.element), b = rank(r.element)
            if a != b { return a < b }
            if mode == .safer, (l.element.matchPercent ?? 0) != (r.element.matchPercent ?? 0) {
                return (l.element.matchPercent ?? 0) > (r.element.matchPercent ?? 0)
            }
            return l.offset < r.offset
        }.map(\.element)
    }

    // MARK: Writes

    private func act(_ line: @autoclosure () -> String) -> Bool {
        if Self.noActivity { print("ACTION aurral \(line())"); return false }
        return true
    }

    func sendFeedback(_ action: DiscoveryFeedbackAction, artistID: String, name: String, tags: [String] = [], seeds: [String] = []) {
        switch action {
        case .moreLikeThis: boosted.insert(artistID)
        case .lessLikeThis, .blockArtist: hidden.insert(artistID)
        }
        guard act("feedback \(action.rawValue) \(artistID)"), let client else { return }
        Task {
            do {
                try await client.sendFeedback(action, artistID: artistID, artistName: name, tags: tags, seeds: seeds)
                feedback = (try? await client.feedback()) ?? feedback
            } catch {
                notice = "Aurral didn’t take that: \(ServiceHealth(error).label)."
            }
        }
    }

    /// Takes back a "more", "less" or "never".
    func undoFeedback(_ entry: DiscoveryFeedback) {
        if let id = entry.artistId { hidden.remove(id); boosted.remove(id) }
        feedback.removeAll { $0.id == entry.id }
        guard act("feedback remove \(entry.id)"), let client else { return }
        Task {
            do { try await client.removeFeedback(entry.id) } catch { notice = "Aurral didn’t take that back: \(ServiceHealth(error).label)." }
            feedback = (try? await client.feedback()) ?? feedback
        }
    }

    func setMode(_ newMode: DiscoveryMode) {
        guard newMode != mode else { return }
        mode = newMode
        guard act("mode \(newMode.rawValue)"), let client else { return }
        Task {
            do {
                try await client.setMode(newMode)
                // Aurral ranks with the saved mode on every read: ask again for its order.
                if let fresh = try? await client.discovery(), mode == newMode { feed = fresh }
            } catch {
                notice = "Aurral didn’t change the mode: \(ServiceHealth(error).label)."
            }
        }
    }

    func blockTag(_ tag: String) {
        let clean = tag.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty, !blockedTags.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) else { return }
        blockedTags.append(clean)
        guard act("block-tag \(clean)"), let client else { return }
        Task {
            do { try await client.blockTag(clean); blockedTags = (try? await client.blockedTags()) ?? blockedTags }
            catch { notice = "Aurral didn’t block it: \(ServiceHealth(error).label)." }
        }
    }

    func unblockTag(_ tag: String) {
        blockedTags.removeAll { $0 == tag }
        guard act("unblock-tag \(tag)"), let client else { return }
        Task {
            do { try await client.unblockTag(tag); blockedTags = (try? await client.blockedTags()) ?? blockedTags }
            catch { notice = "Aurral didn’t unblock it: \(ServiceHealth(error).label)." }
        }
    }

    /// Asks Aurral to download an album (real download).
    func request(_ album: AurralAlbum, artistMbid: String, artistName: String) {
        guard requests[album.id] == nil || requests[album.id].map({ if case .failed = $0 { true } else { false } }) == true else { return }
        guard act("request album \(album.id) artist=\(artistMbid)") else { requests[album.id] = .requested; return }
        guard let client else { return }
        requests[album.id] = .sending
        Task {
            do {
                let result = try await client.requestAlbum(releaseGroup: album.id, title: album.title, artistMbid: artistMbid, artist: artistName)
                requests[album.id] = result.status == "available" ? .alreadyThere : .requested
                remember(album, artist: artistName)
                await refreshActivity()
                watchActivity()
            } catch {
                requests[album.id] = .failed(ServiceHealth(error).label)
            }
        }
    }

    /// Asks Aurral for one song (real download).
    func request(_ track: PreviewTrack) {
        let key = "track:" + track.id
        guard requests[key] == nil else { return }
        guard act("request track \(track.artist) — \(track.title)") else { requests[key] = .requested; return }
        guard let client else { return }
        requests[key] = .sending
        Task {
            do {
                try await client.requestTrack(title: track.title, artist: track.artist, album: track.album)
                requests[key] = .requested
                await refreshActivity()
                watchActivity()
            } catch {
                requests[key] = .failed(ServiceHealth(error).label)
            }
        }
    }

    func requestState(album id: String) -> RequestState? { requests[id] }
    func requestState(track: PreviewTrack) -> RequestState? { requests["track:" + track.id] }

    // MARK: Arrivals

    private static let requestedKey = "discover.requested.v1"

    /// Release group → "title\u{1F}artist" for albums requested here, until they reach Plex.
    private var remembered: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: Self.requestedKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: Self.requestedKey) }
    }

    private func remember(_ album: AurralAlbum, artist: String) {
        var all = remembered
        all[album.id.lowercased()] = album.title + "\u{1F}" + artist
        remembered = all
    }

    /// After a library sync: requested albums now in Plex, with their rating keys (forgotten once found).
    func arrivals(section: String?) -> [(title: String, artist: String, ratingKey: String)] {
        guard !remembered.isEmpty else { return [] }
        if let section { self.section = section }
        rebuildMaps()
        var all = remembered
        var found: [(String, String, String)] = []
        for (mbid, names) in all {
            guard let key = albumMap[mbid] else { continue }
            let parts = names.components(separatedBy: "\u{1F}")
            found.append((parts.first ?? "", parts.dropFirst().first ?? "", key))
            all[mbid] = nil
        }
        if !found.isEmpty { remembered = all }
        return found
    }

    // MARK: Activity

    func refreshActivity() async {
        guard let client else { return }
        if let page = try? await client.activity(.queue) { queue = page.items }
        if let page = try? await client.activity(.history, limit: 25) { history = page.items }
    }

    /// Asks every 20 s while something is on its way; stops when the queue is empty.
    func watchActivity() {
        guard activityTask == nil else { return }
        activityTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard let self else { return }
                await self.refreshActivity()
                if !self.queue.contains(where: \.isActive) { break }
            }
            self?.activityTask = nil
        }
    }

    /// The activity line for an album, by its release group (when Aurral named it).
    func activity(album mbid: String) -> AurralActivity? {
        (queue + history).first { $0.albumMbid?.lowercased() == mbid.lowercased() }
    }
}

private func attempt<T: Sendable>(_ body: @Sendable () async throws -> T) async -> Result<T, Error> {
    do { return .success(try await body()) } catch { return .failure(error) }
}
