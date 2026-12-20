import Foundation
import MezzanineKit
import MezzaninePlayback

/// Reports music playback timelines (`type=track`) and ratings to Plex,
/// respecting `-MezzanineNoActivity YES` (prints `ACTION …` and sends nothing).
/// Also counts how long the song was really heard, for the scrobblers (`ScrobbleCenter`).
@MainActor
final class MusicActivityReporter {
    private let client: PlexServerClient
    private let track: QueuedTrack
    private let sessionID = UUID().uuidString.lowercased()
    private var heartbeat: Task<Void, Never>?
    private var lastState: PlexServerClient.TimelineState?
    private let startedAt = Date()
    private var tracker: ListenTracker
    private var lastSampleWasPlaying = false
    private weak var scrobbles: ScrobbleCenter?
    /// The song's MusicBrainz recording, looked up while it plays (for the scrobblers).
    private var recordingLookup: Task<String?, Never>?

    init(client: PlexServerClient, track: QueuedTrack, scrobbles: ScrobbleCenter?) {
        self.client = client
        self.track = track
        self.scrobbles = scrobbles
        tracker = ListenTracker(duration: track.duration)
    }

    /// The play position, from the session's 250 ms timer.
    func sample(position: TimeInterval, isPlaying: Bool) {
        tracker.sample(position: position, isPlaying: isPlaying)
        lastSampleWasPlaying = isPlaying
    }

    func start(time: TimeInterval, isPlaying: Bool) {
        tracker.sample(position: time, isPlaying: isPlaying)
        lastSampleWasPlaying = isPlaying
        scrobbles?.nowPlaying(track)
        // Read-only (Plex, then MusicBrainz), so it also runs under -MezzanineNoActivity, where the
        // listen's ACTION line shows what it found.
        if scrobbles?.hasScrobblers == true {
            recordingLookup = Task { [client, track] in await Self.recording(of: track, client: client) }
        }
        if ActivityReporter.isDisabled {
            print("ACTION music timeline \(track.ratingKey) start state=\(isPlaying ? "playing" : "paused") time=\(Int(time))/\(Int(track.duration))")
            return
        }
        Task { await report(state: isPlaying ? .playing : .paused, time: time, force: true) }
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                await self?.tick()
            }
        }
    }

    var currentPositionProvider: (@MainActor () -> (time: TimeInterval, status: MusicStatus))?

    private func tick() async {
        guard let (time, status) = currentPositionProvider?() else { return }
        let state: PlexServerClient.TimelineState
        switch status {
        case .playing: state = .playing
        case .paused: state = .paused
        case .loading: state = .buffering
        default: return
        }
        await report(state: state, time: time, force: true)
    }

    func statusChanged(to status: MusicStatus, time: TimeInterval) {
        let state: PlexServerClient.TimelineState
        switch status {
        case .playing: state = .playing
        case .paused: state = .paused
        case .loading: state = .buffering
        default: return
        }
        Task { await report(state: state, time: time, force: false) }
    }

    func stop(at time: TimeInterval) async {
        heartbeat?.cancel()
        heartbeat = nil
        tracker.sample(position: time, isPlaying: lastSampleWasPlaying)
        // Written to the queue before anything else, so a listen survives quitting.
        await scrobbles?.finished(track, startedAt: startedAt, tracker: tracker, recordingMBID: await lookedUpRecording())
        if ActivityReporter.isDisabled {
            print("ACTION music timeline \(track.ratingKey) stopped time=\(Int(time))/\(Int(track.duration))")
            return
        }
        guard track.duration > 0 else { return }
        _ = try? await withTimeout(.seconds(2)) { [client, track, sessionID] in
            try await client.reportTimeline(
                ratingKey: track.ratingKey,
                state: .stopped,
                time: time,
                duration: track.duration,
                sessionID: sessionID,
                type: "track"
            )
        }
    }

    static func rate(ratingKey: String, stars: Int, client: PlexServerClient) async {
        let clampedStars = min(5, max(0, stars))
        let plexRating = clampedStars == 0 ? -1 : clampedStars * 2
        if ActivityReporter.isDisabled {
            print("ACTION rate \(ratingKey) stars=\(clampedStars) plex=\(plexRating)")
            return
        }
        try? await client.rate(ratingKey: ratingKey, rating: plexRating)
    }

    private func report(state: PlexServerClient.TimelineState, time: TimeInterval, force: Bool) async {
        guard !ActivityReporter.isDisabled, track.duration > 0 else { return }
        guard force || state != lastState else { return }
        lastState = state
        try? await client.reportTimeline(
            ratingKey: track.ratingKey,
            state: state,
            time: time,
            duration: track.duration,
            sessionID: sessionID,
            type: "track"
        )
    }

    /// Plex's MusicBrainz ids for the song (a release-track id) and its album (a release id), then
    /// MusicBrainz for the song's recording.
    private nonisolated static func recording(of track: QueuedTrack, client: PlexServerClient) async -> String? {
        let trace = UserDefaults.standard.bool(forKey: "ScrobbleTrace")
        let keys = [track.ratingKey] + (track.albumKey.map { [$0] } ?? [])
        let rows: [(PlexMetadata, Data)]
        do { rows = try await client.rawMusicMetadata(keys: keys) } catch {
            if trace { print("SCROBBLE lookup \(track.ratingKey) plex failed: \(error)") }
            return nil
        }
        guard let trackID = rows.first(where: { $0.0.ratingKey == track.ratingKey })?.0.mbid else {
            if trace { print("SCROBBLE lookup \(track.ratingKey) no MusicBrainz id in Plex") }
            return nil
        }
        let release = rows.first { $0.0.ratingKey == track.albumKey }?.0.mbid
        let position = track.index.map { MusicBrainzLookup.Position(disc: track.discIndex ?? 1, number: $0) }
        let recording = await MusicBrainzLookup.shared.recording(forTrack: trackID, release: release, position: position, title: track.title)
        if trace { print("SCROBBLE lookup \(track.ratingKey) track=\(trackID) release=\(release ?? "none") → \(recording ?? "none")") }
        return recording
    }

    /// The lookup's answer, for a listen that counts. It's normally in long before then; at quit it
    /// gets a second, then the listen goes without it.
    private func lookedUpRecording() async -> String? {
        guard let lookup = recordingLookup else { return nil }
        recordingLookup = nil
        // A skip that won't count shouldn't wait for it.
        guard tracker.counts else { lookup.cancel(); return nil }
        let deadline = Task { try? await Task.sleep(for: .seconds(1)); lookup.cancel() }
        let answer = await lookup.value
        deadline.cancel()
        return answer
    }

    private func withTimeout<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T? {
        try await withThrowingTaskGroup(of: T?.self) { group in
            group.addTask { try await work() }
            group.addTask { try await Task.sleep(for: limit); return nil }
            let first = try await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
