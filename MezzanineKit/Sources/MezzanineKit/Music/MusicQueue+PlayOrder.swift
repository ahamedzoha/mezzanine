import Foundation

/// What the play order says about a track and its neighbours: leveling (album gain while an
/// album runs in order), crossfades (never inside one) and following the engine through a join.
extension MusicQueue {
    /// The track after the one `advance` would start.
    public var peekAfterNext: QueuedTrack? {
        if repeatMode == .one { return current }
        let up = upNext
        if up.count >= 2 { return up[1] }
        guard repeatMode == .all else { return nil }
        if up.count == 1 { return contextOrder.first }
        return contextOrder.count > 1 ? contextOrder[1] : contextOrder.first
    }

    /// False when `peekNext` is only a guess: repeat all reshuffles when it comes round, so the
    /// first track of the next pass isn't known until `advance` runs.
    public var isNextPredictable: Bool {
        !(repeatMode == .all && isShuffled && playingNext.isEmpty && remaining.isEmpty)
    }

    /// The playing track sits next to its album neighbour in play order (`LoudnessMode.auto`).
    public var currentPlaysInAlbumOrder: Bool {
        guard let current, repeatMode != .one else { return false }
        return LoudnessPlan.playsInAlbumOrder(current, previous: history.last, next: peekNext, isShuffled: isShuffled)
    }

    /// The same for the track that plays next.
    public var nextPlaysInAlbumOrder: Bool {
        guard let next = peekNext, repeatMode != .one else { return false }
        return LoudnessPlan.playsInAlbumOrder(next, previous: current, next: peekAfterNext, isShuffled: isShuffled)
    }

    public enum FollowResult: Sendable, Equatable {
        /// The queue already plays it (the owner started it, or repeat one came round).
        case current
        /// It was the next track: the queue moved to it.
        case advanced
        /// It was not what comes next: the queue moved on once, and `current` is what should play.
        case mismatch
    }

    /// The engine began `track` by itself (a join): moves the queue to match, at most once.
    public mutating func follow(_ track: QueuedTrack) -> FollowResult {
        if current?.id == track.id { return .current }
        let advanced = advance(userInitiated: false)
        // Repeat all starts the context again under new identities: the song is what counts.
        return advanced?.id == track.id || advanced?.ratingKey == track.ratingKey ? .advanced : .mismatch
    }
}
