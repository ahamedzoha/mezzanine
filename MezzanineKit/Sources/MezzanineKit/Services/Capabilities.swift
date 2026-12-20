import Foundation

/// One song as a scrobbler hears about it. Built from a `QueuedTrack`; only these facts leave
/// the Mac.
public struct Listen: Sendable, Hashable, Codable {
    public var title: String
    public var artist: String
    public var album: String
    /// Seconds.
    public var duration: TimeInterval
    public var trackNumber: Int?
    /// When the song started playing.
    public var startedAt: Date
    /// The MusicBrainz recording, when Plex matched the song and MusicBrainz answered
    /// (`MusicBrainzLookup`). Listens queued before this existed decode without it.
    public var recordingMBID: String?

    public init(title: String, artist: String, album: String, duration: TimeInterval,
                trackNumber: Int? = nil, startedAt: Date, recordingMBID: String? = nil) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.trackNumber = trackNumber
        self.startedAt = startedAt
        self.recordingMBID = recordingMBID
    }

    public init(_ track: QueuedTrack, startedAt: Date) {
        self.init(title: track.title, artist: track.artist, album: track.album,
                  duration: track.duration, trackNumber: track.index, startedAt: startedAt)
    }

    /// Enough to name the song: scrobblers refuse a listen without a title and an artist.
    public var isNameable: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty && !artist.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// Checks a service's address and secret: answers the user name it reports.
public protocol ServiceHealthChecking: Sendable {
    func check() async throws -> String?
}

/// Sends listens to a listening history (ListenBrainz, Last.fm).
public protocol ScrobbleProvider: ServiceHealthChecking {
    /// The most listens one submission may carry.
    var batchLimit: Int { get }
    func nowPlaying(_ listen: Listen) async throws
    func submit(_ listens: [Listen]) async throws
}

/// A music listening history to count (Tautulli). Plex's own history is the fallback.
public protocol ListeningStatsProvider: ServiceHealthChecking {
    /// Whether the times are real listened time (Tautulli) rather than song lengths.
    var isExact: Bool { get }
    /// One account's music listens, newest first.
    func plays(accountID: Int) async throws -> [ListeningPlay]
}

/// Finds a song's words (LRCLIB).
public protocol LyricsProvider: Sendable {
    func lookup(_ query: LyricsQuery) async throws -> LyricsAnswer
}

extension LRCLIBClient: LyricsProvider {}
