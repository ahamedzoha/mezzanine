import Foundation

/// Turns the MusicBrainz ids Plex matched on a song into the recording id scrobblers link a listen
/// with. A track's `mbid://` guid is a release-track id (one song on one release), not a recording
/// id; ListenBrainz uses a submitted `recording_mbid` over its own name matching, so sending it
/// links listens whose names don't match MusicBrainz's spelling.
///
/// The album's release is asked first (`release/<id>?inc=recordings`: one answer covers every song
/// on it, and lookups stay up when MusicBrainz's search is overloaded); a track that release doesn't
/// list is searched by its id (`tid:`). Merged releases answer with the surviving one, whose track ids
/// differ from the stale ones Plex keeps; there the song is found by disc and track number, only when
/// the title matches too. Answers are kept for the session.
///
/// Public catalogue data only: the ids leave the Mac, nothing about the listener. MusicBrainz allows
/// one request a second per address and answers 503 when busy, so requests are spaced and retried a
/// few times; a song it can't answer for is sent without the id.
public actor MusicBrainzLookup {
    public static let shared = MusicBrainzLookup()

    private let base: URL
    private let http: ServiceHTTP
    private let spacing: Duration
    private let retryPause: Duration
    private let attempts: Int
    /// Track id → recording id; a nil value means MusicBrainz doesn't know the track.
    private var known: [String: String?] = [:]
    /// Releases already read: their songs by position (track ids went into `known`).
    private var releases: [String: [Position: Song]] = [:]
    private var nextSlot = ContinuousClock.now

    public init(base: URL = URL(string: "https://musicbrainz.org/ws/2/")!, http: ServiceHTTP = ServiceHTTP(),
                spacing: Duration = .milliseconds(1100), retryPause: Duration = .seconds(3), attempts: Int = 4) {
        self.base = base
        self.http = http
        self.spacing = spacing
        self.retryPause = retryPause
        self.attempts = max(1, attempts)
    }

    /// Where a song sits on its release, as Plex numbers it.
    public struct Position: Hashable, Sendable {
        public var disc: Int
        public var number: Int
        public init(disc: Int, number: Int) { self.disc = disc; self.number = number }
    }

    struct Song: Sendable { var recording: String; var title: String }

    /// The recording for a release-track id, or nil (unknown, malformed, or MusicBrainz away).
    /// `release` is the album's MusicBrainz release id, when Plex has one; `position` and `title`
    /// find the song on it when its track id is stale.
    public func recording(forTrack trackID: String, release: String? = nil, position: Position? = nil,
                          title: String? = nil) async -> String? {
        guard let track = Self.normalized(trackID) else { return nil }
        if let cached = known[track] { return cached }
        if let release = release.flatMap(Self.normalized) {
            if releases[release] == nil, let read = await retrying({ try await self.releaseSongs(release) }) {
                releases[release] = read.byPosition
                for (id, recording) in read.byTrack { known[id] = .some(recording) }
            }
            if let cached = known[track] { return cached }
            if let position, let title, let song = releases[release]?[position], Self.sameTitle(song.title, title) {
                return song.recording
            }
        }
        if Task.isCancelled { return nil }
        guard let answer = await retrying({ try await self.search(track) }) else { return nil }
        known[track] = .some(answer)
        return answer
    }

    // MARK: Requests

    /// Every song on a release: recording by track id and by position.
    private func releaseSongs(_ release: String) async throws -> (byTrack: [String: String], byPosition: [Position: Song]) {
        guard let data = try await get("release/\(release)", [URLQueryItem(name: "inc", value: "recordings")]) else { return ([:], [:]) }
        guard let answer = try? JSONDecoder().decode(ReleaseAnswer.self, from: data) else { throw ServiceError.badAnswer }
        var byTrack: [String: String] = [:]
        var byPosition: [Position: Song] = [:]
        for medium in answer.media ?? [] {
            for track in medium.tracks ?? [] {
                guard let recording = track.recording?.id.lowercased() else { continue }
                byTrack[track.id.lowercased()] = recording
                if let disc = medium.position, let number = track.position {
                    byPosition[Position(disc: disc, number: number)] = Song(recording: recording, title: track.title ?? track.recording?.title ?? "")
                }
            }
        }
        return (byTrack, byPosition)
    }

    /// Titles that name the same song: equal once case, accents and punctuation are gone, or one
    /// starting with the other ("Song" and "Song (feat. Someone)").
    static func sameTitle(_ a: String, _ b: String) -> Bool {
        func plain(_ s: String) -> String {
            s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
                .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
        }
        let x = plain(a), y = plain(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        return x == y || (min(x.count, y.count) >= 4 && (x.hasPrefix(y) || y.hasPrefix(x)))
    }

    /// The recording found by searching for the track id; nil when MusicBrainz has none (an answer,
    /// kept), as opposed to a thrown error (no answer).
    private func search(_ track: String) async throws -> String? {
        guard let data = try await get("recording", [URLQueryItem(name: "query", value: "tid:\(track)"),
                                                     URLQueryItem(name: "limit", value: "3")]) else { return nil }
        guard let answer = try? JSONDecoder().decode(SearchAnswer.self, from: data) else { throw ServiceError.badAnswer }
        return answer.recording(holding: track)
    }

    /// The JSON body, nil for 404 (no such id). One redirect on MusicBrainz's host is followed (a
    /// merged id answers 301 with the surviving one). Busy, rate-limited or away throws a temporary error.
    private func get(_ path: String, _ query: [URLQueryItem]) async throws -> Data? {
        var components = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false)!
        components.queryItems = query + [URLQueryItem(name: "fmt", value: "json")]
        var url = components.url!
        for _ in 0..<2 {
            await waitForSlot()
            var request = URLRequest(url: url)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let response = try await http.raw(request)
            switch response.status {
            case 200..<300: return response.data
            case 301, 302, 307, 308:
                guard let location = response.header("Location"), let next = URL(string: location, relativeTo: url)?.absoluteURL,
                      next.host() == base.host() else { throw ServiceError.badAnswer }
                url = next
            case 404: return nil
            case 429: throw ServiceError.rateLimited(retryAfter: response.header("Retry-After").flatMap(TimeInterval.init))
            case 500...: throw ServiceError.status(response.status)
            default: throw ServiceError.badAnswer
            }
        }
        throw ServiceError.badAnswer
    }

    /// Runs `body` up to `attempts` times while the failure is temporary. Nil when it never answered.
    private func retrying<T>(_ body: () async throws -> T) async -> T? {
        for attempt in 1...attempts {
            do { return try await body() }
            catch let error as ServiceError where error.isTemporary && attempt < attempts {
                try? await Task.sleep(for: retryPause * attempt)
                if Task.isCancelled { return nil }
            } catch {
                return nil
            }
        }
        return nil
    }

    /// Keeps requests `spacing` apart. The slot is taken before sleeping, so overlapping callers queue up.
    private func waitForSlot() async {
        let now = ContinuousClock.now
        let slot = max(now, nextSlot)
        nextSlot = slot + spacing
        if slot > now { try? await Task.sleep(until: slot, clock: .continuous) }
    }

    private static func normalized(_ id: String) -> String? { UUID(uuidString: id)?.uuidString.lowercased() }

    // MARK: Answers

    struct ReleaseAnswer: Decodable {
        struct Medium: Decodable { var position: Int?; var tracks: [Track]? }
        struct Track: Decodable {
            struct Recording: Decodable { var id: String; var title: String? }
            var id: String
            var position: Int?
            var title: String?
            var recording: Recording?
        }
        var media: [Medium]?
    }

    struct SearchAnswer: Decodable {
        struct Recording: Decodable {
            var id: String
            var score: Int?
            var releases: [Release]?
        }
        struct Release: Decodable { var media: [Medium]? }
        struct Medium: Decodable { var track: [Track]? }
        struct Track: Decodable { var id: String }

        var recordings: [Recording]?

        /// The recording one of whose releases lists the track; failing that, a lone perfect match.
        func recording(holding trackID: String) -> String? {
            let all = recordings ?? []
            let holding = all.first { recording in
                (recording.releases ?? []).contains { release in
                    (release.media ?? []).contains { ($0.track ?? []).contains { $0.id.lowercased() == trackID } }
                }
            }
            if let holding { return holding.id.lowercased() }
            if all.count == 1, all[0].score == 100, all[0].releases == nil { return all[0].id.lowercased() }
            return nil
        }
    }
}
