import Foundation

/// Counts how long a song was really heard: forward steps of the play position while playing.
/// Seeks (jumps forward or back) and paused time don't count, so skipping to the end of a song
/// never makes it a listen.
public struct ListenTracker: Sendable, Hashable {
    /// Steps longer than this are seeks, not listening (the app samples every 250 ms).
    public static let maximumStep: TimeInterval = 3

    public let duration: TimeInterval
    public private(set) var listened: TimeInterval = 0
    private var lastPosition: TimeInterval?

    public init(duration: TimeInterval) {
        self.duration = duration
    }

    public mutating func sample(position: TimeInterval, isPlaying: Bool) {
        defer { lastPosition = position }
        guard isPlaying, let last = lastPosition else { return }
        let step = position - last
        if step > 0, step <= Self.maximumStep { listened += step }
    }

    /// The song reached the threshold (half or four minutes, longer than 30 s).
    public var counts: Bool { ScrobbleRules.counts(played: listened, duration: duration) }
}
