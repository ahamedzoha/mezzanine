import Foundation
import MezzanineKit

/// What the music engine is doing, in Mezzanine's own terms.
public enum MusicStatus: Equatable, Sendable {
    case idle, loading, playing, paused
    /// The last track finished and nothing followed.
    case ended
    case failed(String)

    public var isActive: Bool {
        switch self {
        case .loading, .playing, .paused: return true
        default: return false
        }
    }
}

/// One track to play: the queue entry, the deck that should play it and where its bytes are.
public struct MusicTrackRequest: Sendable {
    public var track: QueuedTrack
    public var route: MusicRoute
    /// A complete local file (from `TrackCache`) for the native deck.
    public var fileURL: URL?
    /// The server URL for the engine deck (and the fallback when the native deck refuses the file).
    public var streamURL: URL?
    /// Plex headers with the token; the token never sits in a URL.
    public var headers: [String: String]
    /// Leveling gain in dB, from `LoudnessPlan`.
    public var gainDB: Double
    /// How this track joins the one before it, from `CrossfadePlanner`; only a follower's is
    /// used. A crossfade happens between two native-deck tracks: any other join is plain.
    public var join: CrossfadePlan

    public init(track: QueuedTrack, route: MusicRoute, fileURL: URL? = nil, streamURL: URL? = nil,
                headers: [String: String] = [:], gainDB: Double = 0, join: CrossfadePlan = .gapless) {
        self.track = track
        self.route = route
        self.fileURL = fileURL
        self.streamURL = streamURL
        self.headers = headers
        self.gainDB = gainDB
        self.join = join
    }

    var gainLinear: Float { Float(pow(10, gainDB / 20)) }

    /// The same audio, scheduled the same way.
    func schedulesLike(_ other: MusicTrackRequest) -> Bool {
        track.id == other.track.id && route == other.route && fileURL == other.fileURL
            && abs(gainDB - other.gainDB) < 0.05 && join == other.join
    }
}

/// What the engine tells its owner (the music session).
///
/// A join the engine makes by itself always reads in this order, so the owner's queue moves
/// exactly once:
/// 1. `trackEnded(old)`: it stops being the current track (at its end, or where a crossfade
///    handed over; the rest of it may still be fading out).
/// 2. Either `trackStarted(new)` and `needsNext` (the follower is already sounding), or
///    `advancing(new)` first when the engine has to load it, with `trackStarted` and
///    `needsNext` once it plays (or `failed`), or `finished` when there was no follower: the
///    owner moves its queue on and starts what comes next itself.
public enum MusicEvent: Sendable {
    /// A track began: one the owner played, or the follower, from the moment it sounds.
    case trackStarted(QueuedTrack, route: MusicRoute)
    /// The current track is over, `position` seconds into it.
    case trackEnded(QueuedTrack, position: TimeInterval)
    /// The follower is being loaded after a join that couldn't be scheduled.
    case advancing(QueuedTrack)
    /// Nothing is scheduled after the current track: call `enqueueNext` (or let the queue end).
    case needsNext
    /// The last track ended and no follower was set.
    case finished
    case failed(QueuedTrack, String)
}

public enum MusicEngineError: Error, Sendable, Equatable {
    case noSource
    case cannotOpen(String)
}
