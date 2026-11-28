import Foundation

/// Plans track prefetching and initial deck routing around download latency.
public enum DownloadPlan {
    /// The upcoming tracks to fetch ahead, in play order, without duplicates by partID.
    /// Only tracks the native deck plays (MusicRoute.choose == .native) with a partID and partKey.
    /// Always the next `ahead` entries; on the local network also every further entry that is on the
    /// same album as `current` for as long as the run is unbroken, up to `limit` tracks in total.
    public static func prefetch(
        current: QueuedTrack?,
        upNext: [QueuedTrack],
        isLocalNetwork: Bool,
        ahead: Int = 2,
        limit: Int = 16
    ) -> [QueuedTrack] {
        guard limit > 0 else { return [] }
        let aheadEntries = max(0, ahead)
        let currentAlbum = isLocalNetwork ? current?.albumKey : nil
        var unbrokenAlbumRun = currentAlbum != nil
        var picked: [QueuedTrack] = []
        var seenPartIDs: Set<Int> = []

        for (index, track) in upNext.enumerated() {
            if track.albumKey != currentAlbum {
                unbrokenAlbumRun = false
            }
            if index >= aheadEntries && !unbrokenAlbumRun { break }
            guard MusicRoute.choose(codec: track.codec, channels: track.channels) == .native,
                  let partID = track.partID,
                  let partKey = track.partKey, !partKey.isEmpty else {
                continue
            }
            if seenPartIDs.insert(partID).inserted {
                picked.append(track)
                if picked.count >= limit { break }
            }
        }
        return picked
    }

    /// How long someone waits for the whole file when nothing depends on having it.
    public static let quickStartWait: Double = 1.5

    /// The longest wait for the whole file before the song streams instead. The equalizer and
    /// crossfade don't reach a stream, so with either on there is no limit: the song waits.
    public static func maxStartWait(equalizerAudible: Bool, crossfadeOn: Bool) -> Double {
        equalizerAudible || crossfadeOn ? .infinity : quickStartWait
    }

    /// Which deck a track should start on when someone is waiting for it: a native track that
    /// isn't cached and would take longer than `maxWait` to arrive starts on the engine deck.
    /// An unknown estimate keeps the base route.
    public static func startRoute(
        base: MusicRoute,
        isCached: Bool,
        estimatedSeconds: Double?,
        maxWait: Double = quickStartWait
    ) -> MusicRoute {
        guard base == .native, !isCached, let estimatedSeconds, estimatedSeconds > maxWait else {
            return base
        }
        return .engine
    }
}

extension QueuedTrack {
    /// Rough file size from bitrate (kbit/s, as Plex reports it) and duration; nil if either is unknown or <= 0.
    public var estimatedBytes: Int64? {
        guard let bitrate, bitrate > 0, duration > 0, duration.isFinite else { return nil }
        return Int64(Double(bitrate) * 1000 / 8 * duration)
    }
}
