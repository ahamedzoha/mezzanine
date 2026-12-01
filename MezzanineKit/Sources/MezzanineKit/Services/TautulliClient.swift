import Foundation

/// Tautulli (the Plex server's watch history keeper): read-only `get_*` commands. The API key
/// travels as the `apikey` query value Tautulli requires; `ServiceHTTP.redacted` hides it in logs.
/// The key is admin power over the server's history, so Stats only asks for the active profile.
public struct TautulliClient: ListeningStatsProvider {
    public let base: URL
    private let key: String
    private let http: ServiceHTTP
    /// Rows asked for per page.
    let pageSize: Int
    /// Stops paging here, whatever the history holds.
    let maxRows: Int

    public init(base: URL, key: String, http: ServiceHTTP = ServiceHTTP(), pageSize: Int = 1000, maxRows: Int = 50_000) {
        self.base = base
        self.key = key
        self.http = http
        self.pageSize = pageSize
        self.maxRows = maxRows
    }

    public var isExact: Bool { true }

    /// Answers nil (Tautulli has no user behind a key); throws when the key is refused.
    public func check() async throws -> String? {
        _ = try await command("get_tautulli_info", [:], as: Info.self)
        return nil
    }

    /// Every music listen of one Plex account (Tautulli's user id is the plex.tv account id),
    /// newest first.
    public func plays(accountID: Int) async throws -> [ListeningPlay] {
        var plays: [ListeningPlay] = []
        var start = 0
        while start < maxRows {
            let page = try await command("get_history", [
                "media_type": "track",
                "user_id": String(accountID),
                "order_column": "date",
                "order_dir": "desc",
                "start": String(start),
                "length": String(pageSize),
            ], as: HistoryPage.self)
            plays += page.data.compactMap(\.play)
            if page.data.count < pageSize { break }
            start += pageSize
        }
        return plays
    }

    // MARK: Requests

    func request(_ cmd: String, _ parameters: [String: String]) -> URLRequest {
        var components = URLComponents(url: base.appendingPathComponent("api").appendingPathComponent("v2"),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "apikey", value: key), URLQueryItem(name: "cmd", value: cmd)]
            + parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: components.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func command<T: Decodable>(_ cmd: String, _ parameters: [String: String], as: T.Type) async throws -> T {
        let response = try await http.send(request(cmd, parameters))
        let envelope = try? JSONDecoder().decode(Envelope<T>.self, from: response.data)
        if let answer = envelope?.response, answer.result == "error" {
            let message = answer.message ?? ""
            if message.localizedCaseInsensitiveContains("apikey") || message.localizedCaseInsensitiveContains("api key") {
                throw ServiceError.keyRefused
            }
            throw ServiceError.refused(message.isEmpty ? "Tautulli refused the request" : message)
        }
        guard (200..<300).contains(response.status) else { throw ServiceError.status(response.status) }
        guard let data = envelope?.response.data else { throw ServiceError.badAnswer }
        return data
    }

    struct Envelope<T: Decodable>: Decodable {
        struct Answer: Decodable {
            var result: String?
            var message: String?
            var data: T?
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                result = try? c.decodeIfPresent(String.self, forKey: .result)
                message = try? c.decodeIfPresent(String.self, forKey: .message)
                data = try? c.decodeIfPresent(T.self, forKey: .data)
            }
            enum CodingKeys: String, CodingKey { case result, message, data }
        }
        var response: Answer
    }

    struct Info: Decodable {}

    struct HistoryPage: Decodable {
        var data: [Row]
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            data = c.list(Row.self, .data)
        }
        enum CodingKeys: String, CodingKey { case data }
    }

    /// One history row. Tautulli's types drift between versions (numbers as strings, empty
    /// strings for none), so everything is read leniently.
    struct Row: Decodable {
        var play: ListeningPlay?

        enum CodingKeys: String, CodingKey {
            case date, started, duration, playDuration = "play_duration", pausedCounter = "paused_counter"
            case ratingKey = "rating_key", parentRatingKey = "parent_rating_key", grandparentRatingKey = "grandparent_rating_key"
            case title, parentTitle = "parent_title", grandparentTitle = "grandparent_title", originalTitle = "original_title"
            case thumb, mediaType = "media_type"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard (c.lenientString(.mediaType) ?? "track") == "track",
                  let when = c.lenientInt(.started) ?? c.lenientInt(.date), when > 0 else { return }
            // `play_duration` leaves pauses out; older versions only have `duration` (with them).
            let seconds = c.lenientInt(.playDuration)
                ?? max(0, (c.lenientInt(.duration) ?? 0) - (c.lenientInt(.pausedCounter) ?? 0))
            func text(_ key: CodingKeys) -> String? { c.lenientString(key).flatMap { $0.isEmpty ? nil : $0 } }
            // The album artist, so the name matches `grandparent_rating_key` (as Plex history does).
            let artist = text(.grandparentTitle) ?? text(.originalTitle) ?? ""
            play = ListeningPlay(ratingKey: text(.ratingKey) ?? "", title: text(.title) ?? "", artist: artist,
                                 album: text(.parentTitle) ?? "", artistKey: text(.grandparentRatingKey),
                                 albumKey: text(.parentRatingKey), thumb: text(.thumb),
                                 startedAt: Date(timeIntervalSince1970: TimeInterval(when)), seconds: TimeInterval(seconds))
        }
    }
}
