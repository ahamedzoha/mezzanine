import Foundation

/// What a lyrics lookup found for one song.
public enum LyricsAnswer: Sendable, Hashable, Codable {
    case lyrics(Lyrics)
    /// The source knows the song and says it has no words.
    case instrumental
    /// Nothing found (or lookups are off).
    case none

    public var lyrics: Lyrics? {
        if case .lyrics(let l) = self { return l }
        return nil
    }
}

/// What a lookup sends: the song's title, artist, album and length. Nothing else leaves the Mac.
public struct LyricsQuery: Sendable, Hashable, Codable {
    public var title: String
    public var artist: String
    public var album: String
    /// Seconds.
    public var duration: TimeInterval

    public init(title: String, artist: String, album: String, duration: TimeInterval) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }

    /// A stable file name for the cache (no song names on disk outside the JSON).
    var cacheKey: String {
        let raw = [title, artist, album].map { $0.lowercased().trimmingCharacters(in: .whitespaces) }.joined(separator: "\u{1F}")
            + "\u{1F}\(Int(duration.rounded()))"
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in raw.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return String(hash, radix: 16)
    }
}

/// LRCLIB (lrclib.net): keyless synced lyrics. `get` matches on title, artist, album and a length
/// within about 2 s and answers 404 on a miss; then a `search` by title and artist is tried and
/// the closest length within 2 s wins. Lyrics are never logged.
public struct LRCLIBClient: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    public static let base = URL(string: "https://lrclib.net/api")!
    /// Lengths further apart than this are a different recording.
    static let lengthTolerance: TimeInterval = 2

    private let transport: Transport

    public init(userAgent: String, transport: Transport? = nil) {
        if let transport {
            self.transport = transport
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 8
            config.timeoutIntervalForResource = 15
            config.httpAdditionalHeaders = ["User-Agent": userAgent]
            let session = URLSession(configuration: config)
            self.transport = { request in
                let (data, response) = try await session.data(for: request)
                return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
            }
        }
    }

    public func lookup(_ query: LyricsQuery) async throws -> LyricsAnswer {
        var items = [URLQueryItem(name: "track_name", value: query.title),
                     URLQueryItem(name: "artist_name", value: query.artist)]
        if !query.album.isEmpty { items.append(URLQueryItem(name: "album_name", value: query.album)) }
        if query.duration > 0 { items.append(URLQueryItem(name: "duration", value: String(Int(query.duration.rounded())))) }
        let (data, status) = try await transport(Self.request("get", items))
        switch status {
        case 200:
            if let record = try? JSONDecoder().decode(Record.self, from: data), let answer = record.answer { return answer }
        case 404: break
        default: throw LRCLIBError.status(status)
        }
        return try await search(query)
    }

    private func search(_ query: LyricsQuery) async throws -> LyricsAnswer {
        let items = [URLQueryItem(name: "track_name", value: query.title),
                     URLQueryItem(name: "artist_name", value: query.artist)]
        let (data, status) = try await transport(Self.request("search", items))
        guard status == 200 else {
            if status == 404 { return .none }
            throw LRCLIBError.status(status)
        }
        let records = (try? JSONDecoder().decode([Record].self, from: data)) ?? []
        return Self.best(records, duration: query.duration)
    }

    /// The closest length within the tolerance; synced beats plain at equal fit.
    static func best(_ records: [Record], duration: TimeInterval) -> LyricsAnswer {
        let fitting = records.filter { record in
            guard duration > 0, let d = record.duration else { return duration <= 0 }
            return abs(d - duration) <= lengthTolerance
        }
        let ranked = fitting.sorted { a, b in
            let da = abs((a.duration ?? duration) - duration), db = abs((b.duration ?? duration) - duration)
            if (a.syncedLyrics != nil) != (b.syncedLyrics != nil) { return a.syncedLyrics != nil }
            return da < db
        }
        for record in ranked { if let answer = record.answer { return answer } }
        return .none
    }

    static func request(_ endpoint: String, _ items: [URLQueryItem]) -> URLRequest {
        var components = URLComponents(url: base.appendingPathComponent(endpoint), resolvingAgainstBaseURL: false)!
        components.queryItems = items
        var request = URLRequest(url: components.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    struct Record: Decodable {
        var duration: Double?
        var instrumental: Bool?
        var plainLyrics: String?
        var syncedLyrics: String?

        var answer: LyricsAnswer? {
            if let synced = syncedLyrics, var lyrics = LRC.parse(synced) {
                lyrics.provider = "LRCLIB"
                return .lyrics(lyrics)
            }
            if let plain = plainLyrics, var lyrics = LRC.plain(plain) {
                lyrics.provider = "LRCLIB"
                return .lyrics(lyrics)
            }
            if instrumental == true { return .instrumental }
            return nil
        }
    }
}

public enum LRCLIBError: Error, Equatable {
    case status(Int)
}

/// Finds a song's lyrics: Plex's own lyric stream first (cheap, usually empty), then LRCLIB when
/// lookups are on. LRCLIB answers, misses included, are kept on disk so a song is asked about once;
/// a miss is asked again after `missLifetime`. Failed requests are not cached.
public actor LyricsFinder {
    public typealias PlexLookup = @Sendable () async throws -> Lyrics?

    private let client: LRCLIBClient
    private let directory: URL
    private let missLifetime: TimeInterval
    private let now: @Sendable () -> Date
    private var memory: [String: LyricsAnswer] = [:]

    public init(client: LRCLIBClient, directory: URL, missLifetime: TimeInterval = 14 * 86_400,
                now: @escaping @Sendable () -> Date = Date.init) {
        self.client = client
        self.directory = directory
        self.missLifetime = missLifetime
        self.now = now
    }

    public func lyrics(for query: LyricsQuery, plex: PlexLookup?, useLRCLIB: Bool) async -> LyricsAnswer {
        if let plex, let found = try? await plex(), found.lines.contains(where: { !$0.text.isEmpty }) {
            var lyrics = found
            if lyrics.provider == nil { lyrics.provider = "Plex" }
            return .lyrics(lyrics)
        }
        guard useLRCLIB, !query.title.isEmpty, !query.artist.isEmpty else { return .none }
        let key = query.cacheKey
        if let cached = memory[key] { return cached }
        if let stored = read(key) {
            memory[key] = stored
            return stored
        }
        do {
            let answer = try await client.lookup(query)
            memory[key] = answer
            write(answer, key: key)
            return answer
        } catch {
            return .none
        }
    }

    /// Forgets every stored answer (Settings, or turning lookups off).
    public func clear() {
        memory = [:]
        try? FileManager.default.removeItem(at: directory)
    }

    private struct Entry: Codable {
        var answer: LyricsAnswer
        var saved: Date
    }

    private func file(_ key: String) -> URL { directory.appendingPathComponent(key).appendingPathExtension("json") }

    private func read(_ key: String) -> LyricsAnswer? {
        guard let data = try? Data(contentsOf: file(key)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else { return nil }
        if entry.answer == .none, now().timeIntervalSince(entry.saved) > missLifetime { return nil }
        return entry.answer
    }

    private func write(_ answer: LyricsAnswer, key: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(Entry(answer: answer, saved: now())) else { return }
        try? data.write(to: file(key), options: .atomic)
    }
}
