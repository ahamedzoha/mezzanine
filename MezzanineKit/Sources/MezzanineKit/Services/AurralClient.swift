import Foundation

/// Aurral (aurral.org): music discovery and requests. Uses a per-user API key (Settings ▸ Profile ▸
/// API access in Aurral), sent as `X-Api-Key`: the instance's admin key belongs to no user and
/// can't read anyone's recommendations or feedback.
public struct AurralClient: ServiceHealthChecking {
    public let base: URL
    private let key: String
    private let http: ServiceHTTP

    public init(base: URL, key: String, http: ServiceHTTP = ServiceHTTP()) {
        self.base = base
        self.key = key
        self.http = http
    }

    // MARK: Account

    /// What a check says when the key is the instance's admin key (or a plugin's): Aurral signs it
    /// in as user −1 ("api"), which has no taste, feedback or blocked genres.
    public static let sharedKeyMessage = "That’s Aurral’s admin key. Use your own: in Aurral, Settings ▸ Profile ▸ API access"

    /// Answers the Aurral user the key belongs to. Refuses the admin key: everything would work but
    /// read and write nobody's recommendations.
    public func check() async throws -> String? {
        struct Me: Decodable {
            struct User: Decodable {
                var id: Int?
                var username: String?
                init(from decoder: Decoder) throws {
                    let c = try decoder.container(keyedBy: K.self)
                    id = c.lenientInt(.id)
                    username = try? c.decodeIfPresent(String.self, forKey: .username)
                }
                enum K: String, CodingKey { case id, username }
            }
            var user: User?
        }
        let me: Me = try await get("auth/me")
        guard let user = me.user, let name = user.username else { throw ServiceError.keyRefused }
        if let id = user.id, id < 0 { throw ServiceError.refused(Self.sharedKeyMessage) }
        return name
    }

    // MARK: Discovery

    public func discovery() async throws -> DiscoveryFeed { try await get("discover") }

    /// Artists for one or more tags (genres), `limit` up to 50.
    public func artists(tagged tags: [String], limit: Int = 24, offset: Int = 0) async throws -> [DiscoveryArtist] {
        struct Answer: Decodable {
            var recommendations: [DiscoveryArtist]
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: K.self)
                recommendations = c.list(DiscoveryArtist.self, .recommendations).filter { !$0.id.isEmpty }
            }
            enum K: String, CodingKey { case recommendations }
        }
        let query = tags.map { URLQueryItem(name: "tag", value: $0) }
            + [URLQueryItem(name: "limit", value: String(limit)), URLQueryItem(name: "offset", value: String(offset))]
        let answer: Answer = try await get("discover/by-tag", query)
        return answer.recommendations
    }

    /// Tag names starting with `prefix` (genre search).
    public func tagSuggestions(_ prefix: String, limit: Int = 12) async throws -> [String] {
        struct Answer: Decodable { var tags: [LenientString] }
        let answer: Answer = try await get("discover/tags", [URLQueryItem(name: "q", value: prefix), URLQueryItem(name: "limit", value: String(limit))])
        return answer.tags.compactMap(\.value)
    }

    public func trending() async throws -> TrendingCharts { try await get("discover/trending") }

    public func madeForYou() async throws -> MadeForYou { try await get("discover/playlists/made-for-you") }

    /// A provider's playlist with its tracks.
    public func playlist(provider: String, id: String) async throws -> AurralPlaylist {
        try await get("discover/playlists/\(provider.urlPath)/\(id.urlPath)")
    }

    public func mode() async throws -> DiscoveryMode {
        struct Answer: Decodable { var discoveryMode: String? }
        let answer: Answer = try await get("discover/preferences")
        return answer.discoveryMode.flatMap(DiscoveryMode.init(rawValue:)) ?? .balanced
    }

    public func setMode(_ mode: DiscoveryMode) async throws {
        try await send("POST", "discover/preferences", body: ["discoveryMode": mode.rawValue])
    }

    public func feedback() async throws -> [DiscoveryFeedback] {
        struct Answer: Decodable {
            var feedback: [DiscoveryFeedback]
            init(from decoder: Decoder) throws {
                feedback = try decoder.container(keyedBy: K.self).list(DiscoveryFeedback.self, .feedback)
            }
            enum K: String, CodingKey { case feedback }
        }
        let answer: Answer = try await get("discover/feedback")
        return answer.feedback
    }

    /// Tells Aurral more, less or never of an artist. `seeds` and `tags` say what the suggestion came
    /// from, so the signal reaches them too.
    public func sendFeedback(_ action: DiscoveryFeedbackAction, artistID: String, artistName: String,
                             context: String = "mezzanine", tags: [String] = [], seeds: [String] = []) async throws {
        try await send("POST", "discover/feedback", body: [
            "action": action.rawValue, "artistId": artistID, "artistName": artistName,
            "sourceContext": context, "tagContext": tags, "seedContext": seeds,
        ])
    }

    public func removeFeedback(_ id: String) async throws {
        try await send("DELETE", "discover/feedback/\(id.urlPath)")
    }

    public func blockedTags() async throws -> [String] {
        struct Answer: Decodable { var tags: [LenientString] }
        let answer: Answer = try await get("discover/blocked-tags")
        return answer.tags.compactMap(\.value)
    }

    public func blockTag(_ tag: String) async throws { try await send("POST", "discover/blocked-tags", body: ["tag": tag]) }

    public func unblockTag(_ tag: String) async throws {
        try await send("DELETE", "discover/blocked-tags", query: [URLQueryItem(name: "tag", value: tag)])
    }

    // MARK: Artists and albums

    public func artist(_ mbid: String) async throws -> AurralArtist { try await get("artists/\(mbid.urlPath)") }

    public func similar(to mbid: String) async throws -> [SimilarArtist] {
        struct Answer: Decodable {
            var artists: [SimilarArtist]
            init(from decoder: Decoder) throws {
                artists = try decoder.container(keyedBy: K.self).list(SimilarArtist.self, .artists).filter { !$0.id.isEmpty }
            }
            enum K: String, CodingKey { case artists }
        }
        let answer: Answer = try await get("artists/\(mbid.urlPath)/similar")
        return answer.artists
    }

    /// An album's songs, each with a 30-second preview when one exists.
    public func albumTracks(_ releaseGroup: String) async throws -> [PreviewTrack] {
        try await get("artists/release-group/\(releaseGroup.urlPath)/tracks")
    }

    public func search(_ text: String) async throws -> AurralSearchResults {
        try await get("search/unified", [URLQueryItem(name: "q", value: text)])
    }

    // MARK: Previews and pictures

    /// Where a preview path (`/api/deezer/preview?…` or `/api/deezer/preview/<id>.mp3`) leads: Aurral
    /// answers with a redirect to a signed Deezer clip. Asked with the key; the key never reaches Deezer.
    public func previewLocation(_ path: URL) async throws -> URL {
        guard let url = URL(string: path.relativeString, relativeTo: base)?.absoluteURL else { throw ServiceError.badAnswer }
        var request = URLRequest(url: url)
        request.setValue(key, forHTTPHeaderField: "X-Api-Key")
        let response = try await http.raw(request)
        if (300..<400).contains(response.status), let location = response.header("Location"), let target = URL(string: location) {
            return target
        }
        if response.status == 401 || response.status == 403 { throw ServiceError.keyRefused }
        if response.status == 404 { throw ServiceError.refused("No preview for this song") }
        throw ServiceError.status(response.status)
    }

    /// Has Aurral fetch and keep a picture (it reaches slow hosts like the Cover Art Archive faster,
    /// and serves its copy without a key); answers the address of its copy.
    public func cachedImage(_ source: URL) async throws -> URL {
        struct Answer: Decodable { var url: String? }
        let data = try await send("POST", "image-proxy", body: ["src": source.absoluteString])
        guard let path = (try? JSONDecoder().decode(Answer.self, from: data))?.url,
              let url = URL(string: path, relativeTo: base)?.absoluteURL else { throw ServiceError.badAnswer }
        return url
    }

    // MARK: Requests

    /// Asks Aurral to get an album (it picks the source: slskd, Lidarr, torrents…). Real downloads.
    public func requestAlbum(releaseGroup: String, title: String, artistMbid: String, artist: String) async throws -> AurralRequestResult {
        let data = try await send("POST", "library/albums/request", body: [
            "albumMbid": releaseGroup, "albumName": title, "artistMbid": artistMbid, "artistName": artist,
        ])
        return (try? JSONDecoder().decode(AurralRequestResult.self, from: data)) ?? AurralRequestResult(status: nil, queued: true, albumId: nil)
    }

    /// Asks Aurral for one song. Real download.
    public func requestTrack(title: String, artist: String, album: String?) async throws {
        var body: [String: Any] = ["trackName": title, "artistName": artist]
        if let album { body["albumName"] = album }
        try await send("POST", "library/downloads/track", body: body)
    }

    /// Requests and downloads: what's on its way (`queue`) or done (`history`).
    public func activity(_ view: ActivityView, limit: Int = 40) async throws -> AurralActivityPage {
        try await get("requests/page", [URLQueryItem(name: "view", value: view.rawValue), URLQueryItem(name: "limit", value: String(limit))])
    }

    public enum ActivityView: String, Sendable { case queue, history }

    // MARK: Transport

    func request(_ method: String, _ path: String, query: [URLQueryItem] = [], body: [String: Any]? = nil) throws -> URLRequest {
        var components = URLComponents(url: base.appendingPathComponent("api").appendingPathComponent(path, isDirectory: false),
                                       resolvingAgainstBaseURL: false)!
        // appendingPathComponent escapes "/" inside ids we already escaped; build the path by hand.
        components.percentEncodedPath = (base.path.hasSuffix("/") ? String(base.path.dropLast()) : base.path) + "/api/" + path
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw ServiceError.badAnswer }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(key, forHTTPHeaderField: "X-Api-Key")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        }
        return request
    }

    private func get<T: Decodable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> T {
        let data = try await send("GET", path, query: query)
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw ServiceError.badAnswer }
    }

    @discardableResult
    private func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: [String: Any]? = nil) async throws -> Data {
        let response = try await http.send(try request(method, path, query: query, body: body))
        guard (200..<300).contains(response.status) else {
            struct Failure: Decodable { var error: String?; var message: String? }
            let failure = try? JSONDecoder().decode(Failure.self, from: response.data)
            let reason = failure?.message ?? failure?.error
            if response.status == 404 { throw ServiceError.refused(reason ?? "Aurral doesn't know that") }
            if (400..<500).contains(response.status) { throw ServiceError.refused(reason ?? "Aurral refused the request") }
            throw ServiceError.status(response.status)
        }
        return response.data
    }
}

private extension String {
    /// One path segment, escaped.
    var urlPath: String { addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? self }
}
