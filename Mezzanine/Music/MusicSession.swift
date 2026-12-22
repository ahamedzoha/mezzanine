import Foundation
import AppKit
import Observation
import MezzanineKit
import MezzaninePlayback

/// App-level coordinator for music playback: owns the `MusicQueue`, `MusicEngine`,
/// `TrackCache`, `NowPlayingPublisher`, and `MusicActivityReporter`, and coordinates
/// with `MediaFocus`.
@MainActor
@Observable
final class MusicSession {
    private(set) var queue = MusicQueue()
    private(set) var status: MusicStatus = .idle {
        didSet {
            // Said once when a song fails, not on every repeated failure of the same one.
            if case .failed = status {
                if case .failed = oldValue { return }
                AccessibilityNotification.Announcement("Couldn’t play this song").post()
            }
        }
    }
    private(set) var position: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var activeRoute: MusicRoute = .native
    private(set) var currentArtwork: NSImage?
    private(set) var error: String?

    // MARK: Room and sleep (Music M3)

    /// The Now Playing room covers the window.
    var isRoomShown = false
    /// What the room's side column shows instead of the song and its next two.
    var roomPanel: RoomPanel?
    /// Music's own sleep timer (the film player keeps its own).
    private(set) var sleep = SleepTimer()
    /// The sleep timer's fade, 1 to 0, applied on top of the volume.
    @ObservationIgnored private var sleepLevel: Float = 1
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var spectrumHandler: (@MainActor ([Float]) -> Void)?

    var volume: Float = 1 {
        didSet {
            let clamped = min(1, max(0, volume))
            if volume != clamped { volume = clamped; return }
            engine?.volume = clamped * sleepLevel
            reportSong()
        }
    }
    var isMuted = false {
        didSet {
            engine?.isMuted = isMuted
            reportSong()
        }
    }

    var isPlaying: Bool { status == .playing }
    var isActive: Bool { status.isActive || queue.current != nil }
    /// Playing, or loading a song that will play.
    var isPlayingOrStarting: Bool { status == .playing || (status == .loading && playWhenReady) }

    @ObservationIgnored private var engine: MusicEngine?
    @ObservationIgnored private var cache: TrackCache?
    @ObservationIgnored private var cacheServerID: String?
    /// Loudness Mezzanine measured itself, for songs Plex hasn't analyzed yet (it does so only
    /// in its nightly maintenance, so new songs would otherwise play un-leveled).
    @ObservationIgnored private var loudnessStore: LoudnessStore?
    @ObservationIgnored private var measuredLoudness: [String: TrackLoudness] = [:]
    @ObservationIgnored private let nowPlaying = NowPlayingPublisher()
    @ObservationIgnored private var reporter: MusicActivityReporter?
    @ObservationIgnored private var positionTask: Task<Void, Never>?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var nowPlayingActive = false
    /// A `startTrack` is fetching or loading: the engine has nothing to say yet.
    @ObservationIgnored private var isStarting = false
    /// Cleared by a pause that arrives while a song loads.
    @ObservationIgnored private var playWhenReady = true
    /// The queue entry the queue was last moved to for the engine (repeat all gives the same
    /// song a new identity, so the engine's and the queue's can differ).
    @ObservationIgnored private var engineEntryID: UUID?
    /// Only the newest preparation of a follower or round of downloads may act.
    @ObservationIgnored private var followerTicket = 0
    @ObservationIgnored private var prefetchTicket = 0
    /// Downloads wanted while the playing song was still being streamed.
    @ObservationIgnored private var downloadsHeld = false
    @ObservationIgnored private var appliedLoudness: LoudnessMode?
    @ObservationIgnored private var appliedCrossfade: CrossfadeSetting?

    @ObservationIgnored private weak var session: SessionStore?
    @ObservationIgnored weak var mediaFocus: MediaFocus?
    /// Asked after every queue change whether radio should add songs (`MusicRadio`).
    @ObservationIgnored var refillHandler: (() -> Void)?
    @ObservationIgnored private var sound: MusicSoundSettings?
    /// Settings ▸ Sound ▸ Boost, added after leveling.
    @ObservationIgnored var boost: MasterBoost? {
        didSet { boost?.onMusicChange = { [weak self] in self?.boostChanged() } }
    }
    /// The profile's scrobblers (Settings ▸ Services); nil or empty sends nothing.
    @ObservationIgnored var scrobbles: ScrobbleCenter?

    init() {}

    func configure(session: SessionStore, mediaFocus: MediaFocus, sound: MusicSoundSettings) {
        self.session = session
        self.mediaFocus = mediaFocus
        self.sound = sound
        sound.onChange = { [weak self] in self?.applySoundSettings() }
        applySoundSettings()
        syncServerState()
    }

    /// Refreshes `TrackCache` and restores the saved `MusicQueue` when server/profile changes.
    func syncServerState() {
        guard let serverID = session?.currentServer?.clientIdentifier else { return }
        if cacheServerID != serverID {
            cacheServerID = serverID
            let bundle = Bundle.main.bundleIdentifier ?? "com.mezzanine.mac"
            if let dir = try? TrackCache.defaultDirectory(bundleID: bundle, serverID: serverID) {
                cache = TrackCache(directory: dir)
                loudnessStore = LoudnessStore(file: dir.deletingLastPathComponent()
                    .appendingPathComponent("Loudness-\(serverID).json"))
                measuredLoudness = [:]
            }
            let userID = session?.account.map { String($0.id) } ?? "default"
            if let saved = MusicQueueStore.load(serverID: serverID, userID: userID), queue.isEmpty {
                queue = saved
                // The bar shows the restored song's length at once, not 0:00 until it plays.
                duration = saved.current?.duration ?? 0
                position = 0
            }
        }
    }

    // MARK: Queue & Playback

    func play(_ track: QueuedTrack, in tracks: [QueuedTrack] = [], contextTitle: String = "",
              contextKind: QueueContext.Kind = .album, ratingKey: String? = nil, shuffled: Bool = false) {
        let list = tracks.isEmpty ? [track] : tracks
        let index = list.firstIndex(where: { $0.id == track.id }) ?? 0
        play(tracks: list, startAt: index, contextTitle: contextTitle,
             contextKind: contextKind, ratingKey: ratingKey, shuffled: shuffled)
    }

    func play(tracks: [QueuedTrack], startAt index: Int = 0, contextTitle: String = "",
              contextKind: QueueContext.Kind = .album, ratingKey: String? = nil, shuffled: Bool = false,
              station: RadioStation? = nil) {
        guard !tracks.isEmpty else { return }
        syncServerState()
        mediaFocus?.musicWillStart()
        let context = QueueContext(kind: contextKind, ratingKey: ratingKey, title: contextTitle, station: station)
        queue.start(context: context, tracks: tracks, at: index, shuffled: shuffled)
        saveQueue()
        if let current = queue.current {
            startTrack(current)
        }
    }

    func enqueueNext(_ track: QueuedTrack) { enqueueNext([track]) }

    func enqueueLater(_ track: QueuedTrack) { enqueueLater([track]) }

    /// Several songs after the current one, in their order.
    func enqueueNext(_ tracks: [QueuedTrack]) {
        guard !tracks.isEmpty else { return }
        editQueue { $0.playNext(tracks) }
    }

    func enqueueLater(_ tracks: [QueuedTrack]) {
        guard !tracks.isEmpty else { return }
        editQueue { $0.playLater(tracks) }
    }

    /// A change to what comes next. The engine first reports any join its audio has already
    /// made, so the change is made to what is really playing; a follower it holds that is no
    /// longer next comes off at once, before it could start.
    private func editQueue(_ change: (inout MusicQueue) -> Void) {
        syncServerState()
        engine?.settle()
        change(&queue)
        saveQueue()
        if let engine, let held = engine.upcoming, !queue.isNextPredictable || held.track.id != queue.peekNext?.id {
            followerTicket += 1
            engine.enqueueNext(nil)
        }
        prefetchUpcoming()
        Task { await prepareNextTrack() }
    }

    // MARK: Radio

    /// A station's next songs, after what it queued before.
    func appendToContext(_ tracks: [QueuedTrack]) {
        guard !tracks.isEmpty else { return }
        editQueue { $0.append(contextTracks: tracks) }
    }

    /// The queue ran out (or is about to): it carries on as `context`, the playing song kept.
    func continueQueue(as context: QueueContext, tracks: [QueuedTrack]) {
        guard !tracks.isEmpty else { return }
        editQueue { $0.continueAs(context, tracks: tracks) }
    }

    /// Everything after the playing song becomes `tracks` (DJ Echo).
    func replaceUpNext(with tracks: [QueuedTrack], context: QueueContext) {
        editQueue { queue in
            for track in queue.upNext { queue.remove(id: track.id) }
            queue.continueAs(context, tracks: tracks)
        }
    }

    // MARK: Up Next editing (the room)

    func removeFromUpNext(_ id: UUID) {
        editQueue { $0.remove(id: id) }
    }

    /// A drag in Up Next: `destination` counts places before the move, as SwiftUI gives it.
    func moveUpNext(_ id: UUID, to destination: Int, manual: Bool) {
        editQueue { queue in
            let list = manual ? queue.playingNext : queue.remaining
            guard let source = list.firstIndex(where: { $0.id == id }) else { return }
            let target = destination > source ? destination - 1 : destination
            if manual { queue.movePlayingNext(from: source, to: target) } else { queue.moveRemaining(from: source, to: target) }
        }
    }

    /// Clears what was queued by hand and the rest of the album or playlist; the song plays on.
    func clearUpNext() {
        editQueue { queue in
            for track in queue.upNext { queue.remove(id: track.id) }
        }
    }

    /// Plays an Up Next entry now; what it skipped over goes to History.
    func playFromUpNext(_ id: UUID) {
        engine?.settle()
        guard let target = queue.skip(to: id) else { return }
        saveQueue()
        mediaFocus?.musicWillStart()
        startTrack(target)
    }

    /// Plays a song from History again, now.
    func playAgain(_ track: QueuedTrack) {
        enqueueNext(track)
        next()
    }

    func next() {
        engine?.settle()
        guard let nextTrack = queue.advance(userInitiated: true) else {
            stop()
            return
        }
        saveQueue()
        mediaFocus?.musicWillStart()
        startTrack(nextTrack)
    }

    func previous() {
        engine?.settle()
        if position > 3, let engine {
            Task {
                await engine.seek(to: 0)
                position = 0
                publishNowPlaying()
            }
            return
        }
        guard let prevTrack = queue.goBack() else {
            Task { await seek(to: 0) }
            return
        }
        saveQueue()
        mediaFocus?.musicWillStart()
        startTrack(prevTrack)
    }

    func togglePlayPause() {
        switch status {
        case .playing:
            pause()
        case .paused:
            resume()
        case .idle, .ended, .failed:
            if let current = queue.current {
                mediaFocus?.musicWillStart()
                startTrack(current)
            }
        case .loading:
            if playWhenReady { pause() } else { resume() }
        }
    }

    func pause() {
        guard status == .playing || status == .loading else { return }
        playWhenReady = false
        if status == .loading {
            engine?.pause()
            return
        }
        engine?.pause()
        status = .paused
        position = engine?.position ?? position
        reporter?.statusChanged(to: .paused, time: position)
        publishNowPlaying()
    }

    func resume() {
        mediaFocus?.musicWillStart()
        activateNowPlaying()
        playWhenReady = true
        if status == .loading {
            engine?.resume()
        } else if engine?.status == .paused {
            engine?.resume()
            // Loading again when the output has to switch back first.
            status = engine?.status ?? .playing
            reporter?.statusChanged(to: status, time: position)
            publishNowPlaying()
            prefetchUpcoming()
        } else if let current = queue.current {
            startTrack(current)
        }
    }

    func seek(to seconds: TimeInterval) async {
        guard let engine else { return }
        await engine.seek(to: seconds)
        position = engine.position
        publishNowPlaying()
    }

    /// Skips within the song (Controls ▸ Skip Back / Forward 10 Seconds).
    func skip(by seconds: TimeInterval) {
        guard queue.current != nil, status == .playing || status == .paused else { return }
        let target = min(max(0, duration), max(0, position + seconds))
        Task { await seek(to: target) }
    }

    func adjustVolume(by delta: Float) {
        volume = min(1, max(0, volume + delta))
    }

    func stop() {
        loadTask?.cancel()
        isStarting = false
        followerTicket += 1
        prefetchTicket += 1
        positionTask?.cancel()
        artworkTask?.cancel()
        let currentPos = position
        let activeReporter = reporter
        reporter = nil
        if let activeReporter {
            Task { await activeReporter.stop(at: currentPos) }
        }
        engine?.stop()
        status = .idle
        position = 0
        duration = queue.current?.duration ?? 0
        reportSong()
        deactivateNowPlaying()
        mediaFocus?.musicDidStop()
    }

    func setShuffle(_ enabled: Bool) {
        editQueue { $0.setShuffled(enabled) }
    }

    func cycleRepeat() {
        editQueue { $0.repeatMode = $0.repeatMode.next }
    }

    func rateCurrent(_ stars: Int) {
        guard let track = queue.current, let client = session?.client else { return }
        Task { await MusicActivityReporter.rate(ratingKey: track.ratingKey, stars: stars, client: client) }
    }

    /// A song is on its way from the server, downloading or streaming (another file's
    /// transfer would cut it off).
    func isUsingServer() async -> Bool {
        if isStarting || isStreamingFromServer { return true }
        return await cache?.isTransferring ?? false
    }

    /// The playing song streams and may still be reading its file; by its last half minute the
    /// rest is buffered.
    private var isStreamingFromServer: Bool {
        activeRoute == .engine && (status == .playing || status == .loading) && duration - position > 30
    }

    // MARK: Spectrum and sleep timer

    /// Band levels for the room while it shows them; nil stops the tap.
    func setSpectrumHandler(_ handler: (@MainActor ([Float]) -> Void)?) {
        spectrumHandler = handler
        engine?.setSpectrumHandler(handler)
    }

    /// What is left of the queue in real time: this song, then everything up next. Nil with
    /// repeat on (it never ends) or nothing playing.
    var queueTimeLeft: TimeInterval? {
        guard queue.current != nil, queue.repeatMode == .off else { return nil }
        return max(0, duration - position) + queue.upNext.reduce(0) { $0 + $1.duration }
    }

    /// The time left on the sleep timer in words: "23 min", "End of Song", or nil when off.
    var sleepLabel: String? {
        switch sleep.choice {
        case .off: nil
        case .endOfTitle: "End of Song"
        case .endOfQueue: "End of Queue"
        case .minutes: sleep.left(remaining: nil).map { "\(max(1, Int(($0 / 60).rounded(.up)))) min" }
        }
    }

    func setSleep(_ choice: SleepTimer.Choice) {
        sleep.set(choice)
        sleepTask?.cancel()
        setSleepLevel(1)
        guard choice != .off else { return }
        AccessibilityNotification.Announcement("Sleep timer: \(MusicSleepWords.label(choice))").post()
        sleepTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                self.sleepTick()
            }
        }
    }

    private func sleepTick() {
        let remaining: TimeInterval? = switch sleep.choice {
        case .endOfTitle: queue.current == nil ? nil : max(0, duration - position)
        case .endOfQueue: queueTimeLeft
        default: nil
        }
        // A paused song isn't running down: the timed stop still is, the others wait.
        guard status == .playing || sleep.choice.isTimed else { return }
        switch sleep.phase(remaining: remaining) {
        case .idle, .waiting:
            setSleepLevel(1)
        case .fading(let seconds, let level):
            setSleepLevel(Float(level))
            if seconds == 0 || (remaining ?? 1) <= 0.3 { sleepEnded() }
        case .due:
            sleepEnded()
        }
    }

    /// The timer ran out: pause (never quit), put the volume back, and forget the timer.
    private func sleepEnded() {
        pause()
        sleepTask?.cancel()
        sleep.set(.off)
        setSleepLevel(1)
        log("SLEEP ended")
    }

    private func setSleepLevel(_ level: Float) {
        guard level != sleepLevel else { return }
        sleepLevel = level
        engine?.volume = volume * level
    }

    // MARK: MediaFocus hooks

    func pauseForVideo() {
        if status == .playing {
            playWhenReady = false
            engine?.pause()
            status = .paused
            position = engine?.position ?? position
            reporter?.statusChanged(to: .paused, time: position)
        } else if status == .loading {
            playWhenReady = false
            engine?.pause()
        }
        // A video plays at the output's own rate, and has the server's attention: another
        // file's download would cut its transfer off.
        engine?.releaseOutputRate()
        prefetchTicket += 1
        if let cache { Task { await cache.cancelBackgroundTransfers() } }
        deactivateNowPlaying()
    }

    func resumeFromMediaFocus() {
        resume()
    }

    func deactivateNowPlaying() {
        nowPlayingActive = false
        nowPlaying.deactivate()
    }

    func reactivateNowPlaying() {
        guard isActive else { return }
        activateNowPlaying()
        publishNowPlaying()
    }

    func flushBeforeQuit() async {
        loadTask?.cancel()
        positionTask?.cancel()
        prefetchTicket += 1
        saveQueue()
        // First, and without waiting: stopping puts a switched output back at its own rate.
        let position = position
        engine?.stop()
        if let activeReporter = reporter {
            reporter = nil
            await activeReporter.stop(at: position)
        }
        nowPlaying.deactivate()
    }

    // MARK: Engine & Reporting

    private func ensureEngine() -> MusicEngine? {
        if let engine { return engine }
        guard let created = try? MusicEngine(mode: .live) else { return nil }
        created.volume = volume * sleepLevel
        created.isMuted = isMuted
        if let spectrumHandler { created.setSpectrumHandler(spectrumHandler) }
        created.onEvent = { [weak self] event in
            self?.handleEngineEvent(event)
        }
        engine = created
        applySoundSettings()
        return created
    }

    /// Hands the settings for the current output to the engine, and re-plans what depends on
    /// the leveling and crossfade settings.
    private func applySoundSettings() {
        guard let sound else { return }
        let loudnessChanged = appliedLoudness.map { $0 != sound.loudnessMode } ?? false
        let crossfadeChanged = appliedCrossfade.map { $0 != sound.crossfade } ?? false
        appliedLoudness = sound.loudnessMode
        appliedCrossfade = sound.crossfade
        guard let engine else { return }
        engine.equalizer = sound.equalizer
        engine.isComparingEqualizer = sound.isComparing
        engine.matchesSampleRate = sound.matchSampleRate
        if loudnessChanged {
            engine.settle()
            if let current = queue.current, engine.current?.track.id == engineEntryID {
                engine.updateCurrentGain(gain(for: current, inAlbumOrder: queue.currentPlaysInAlbumOrder))
            }
        }
        if loudnessChanged || crossfadeChanged { Task { await prepareNextTrack() } }
    }

    private func gain(for track: QueuedTrack, inAlbumOrder: Bool) -> Double {
        let leveled = LoudnessPlan(mode: sound?.loudnessMode ?? .auto).gain(for: loudness(of: track), inAlbumOrder: inAlbumOrder).gainDB
        // The boost comes after the peak guard so every song rises by the same amount; the
        // engine's limiter takes over whenever the total is above 0 dB.
        return min(leveled + (boost?.musicDB ?? 0), 12)
    }

    /// The boost moved: the playing song changes now, the next one is planned again.
    private func boostChanged() {
        guard let engine else { return }
        if let current = queue.current, engine.current?.track.id == engineEntryID {
            engine.updateCurrentGain(gain(for: current, inAlbumOrder: queue.currentPlaysInAlbumOrder))
        }
        Task { await prepareNextTrack() }
    }

    /// Plex's numbers, else Mezzanine's own measurement of the file, else (a new song that
    /// streams, so there is no file to measure) the median gain of the measured songs around it
    /// in the queue: an un-leveled song next to leveled ones is about 10 dB too loud here.
    private func loudness(of track: QueuedTrack) -> TrackLoudness {
        if track.loudness.isMeasured { return track.loudness }
        if let measured = measuredLoudness[track.ratingKey] { return measured }
        let gains = (queue.history.suffix(10) + queue.upNext.prefix(10)).compactMap { loudness(ofKnown: $0)?.gain }.sorted()
        guard !gains.isEmpty else { return track.loudness }
        // No peak: the estimate never raises a song past its own level by much.
        return TrackLoudness(gain: min(gains[gains.count / 2], 0))
    }

    private func loudness(ofKnown track: QueuedTrack) -> TrackLoudness? {
        track.loudness.isMeasured ? track.loudness : measuredLoudness[track.ratingKey]
    }

    /// The song's finished download (a decoded copy for Vorbis), or nil while it isn't here.
    func cachedFile(for track: QueuedTrack) async -> URL? {
        guard let partID = track.partID, let cache else { return nil }
        return await cache.cachedFile(partID: partID)
    }

    /// Measures a song Plex hasn't analyzed from its downloaded file (once; kept on disk).
    private func measureIfNeeded(_ track: QueuedTrack, fileURL: URL?) async {
        guard sound?.loudnessMode != .off, !track.loudness.isMeasured, measuredLoudness[track.ratingKey] == nil,
              let fileURL, let partID = track.partID, let loudnessStore else { return }
        let began = ContinuousClock.now
        guard let measured = await loudnessStore.measurement(partID: partID, fileURL: fileURL) else {
            log("LEVEL \(track.ratingKey) couldn't measure")
            return
        }
        let result = measured.trackLoudness
        measuredLoudness[track.ratingKey] = result
        log("LEVEL \(track.ratingKey) measured \(measured.loudness.map { String(format: "%.1f", $0) } ?? "silence") LUFS gain \(result.gain.map { String(format: "%.1f", $0) } ?? "-") dB in \(ContinuousClock.now - began)")
    }

    private func reportSong() {
        let loaded = status == .playing || status == .paused
        sound?.report(MusicSoundSettings.PlayingSong(
            volume: volume, isMuted: isMuted, sampleRate: loaded ? queue.current?.samplingRate : nil,
            isStreamingPath: loaded && activeRoute == .engine))
    }

    private func startTrack(_ track: QueuedTrack) {
        loadTask?.cancel()
        // Take the previous track's reporter and its position before the state resets,
        // or it would be stopped at 0 s.
        let previousReporter = reporter
        let prevPos = position
        reporter = nil
        // What plays goes quiet now: the owner asked for something else. Its rate stays for
        // the next song.
        positionTask?.cancel()
        engine?.halt()
        engineEntryID = track.id
        followerTicket += 1
        // No further background downloads until this song is in.
        prefetchTicket += 1
        isStarting = true
        playWhenReady = true
        error = nil
        status = .loading
        position = 0
        duration = track.duration
        reportSong()
        activateNowPlaying()
        loadArtwork(for: track)

        loadTask = Task { [weak self] in
            guard let self else { return }
            if let previousReporter {
                await previousReporter.stop(at: prevPos)
            }
            guard !Task.isCancelled else { return }

            guard let engine = self.ensureEngine(),
                  let request = await self.buildRequest(for: track, someoneWaits: true) else {
                guard !Task.isCancelled else { return }
                self.isStarting = false
                // Nothing will play: a rate switched for the last song goes back.
                self.engine?.stop()
                self.status = .failed("Unable to prepare track")
                return
            }
            guard !Task.isCancelled else { return }

            do {
                try await engine.play(request, startAt: 0, autoplay: self.playWhenReady)
                // A newer start replaced this one while it loaded: its answer is stale.
                guard !Task.isCancelled else { return }
                self.isStarting = false
                self.status = engine.status
                self.duration = engine.duration
                self.activeRoute = engine.activeRoute
                // Paused for a video while it loaded.
                if self.mediaFocus?.owner == .film { engine.releaseOutputRate() }
                self.reportSong()
                self.startPositionTimer()
                // `trackStarted` (fired inside `play`) made this track's reporter and asked
                // for the follower.
                self.publishNowPlaying()
                self.prefetchUpcoming()
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self.isStarting = false
                self.error = "\(error)"
                self.status = .failed(String(describing: error))
            }
        }
    }

    private func startReporter(for track: QueuedTrack) {
        guard let client = session?.client else { return }
        let rep = MusicActivityReporter(client: client, track: track, scrobbles: scrobbles)
        rep.currentPositionProvider = { [weak self] in
            guard let self else { return (0, .idle) }
            return (self.position, self.status)
        }
        reporter = rep
        rep.start(time: engine?.position ?? 0, isPlaying: status == .playing)
    }

    private func source(for track: QueuedTrack, client: PlexServerClient) -> TrackCache.Source? {
        guard let partID = track.partID, let partKey = track.partKey,
              let url = client.urls.part(key: partKey) else { return nil }
        return TrackCache.Source(partID: partID, url: url, headers: client.requestHeaders,
                                 fileExtension: (partKey as NSString).pathExtension,
                                 decodesToPCM: MusicRoute.needsDecodedCopy(codec: track.codec))
    }

    /// What the engine needs to play `track`. When someone is waiting for it, a native track
    /// that isn't here is downloaded first, or streamed if that would take too long (never for
    /// that reason while the equalizer or crossfade is on: they need the file); a follower that
    /// isn't here yet is nil (its download finishing prepares it again).
    private func buildRequest(for track: QueuedTrack, someoneWaits: Bool) async -> MusicTrackRequest? {
        guard let client = session?.client,
              let partKey = track.partKey,
              let streamURL = client.urls.part(key: partKey) else { return nil }

        var route = MusicRoute.choose(codec: track.codec, channels: track.channels)
        var fileURL: URL?
        let began = ContinuousClock.now
        var wasCached = false

        if route == .native {
            if let cache, let source = source(for: track, client: client) {
                if let cached = await cache.cachedFile(partID: source.partID) {
                    fileURL = cached
                    wasCached = true
                } else if someoneWaits {
                    var estimate: Double?
                    if let bytes = track.estimatedBytes {
                        estimate = await cache.estimatedSeconds(forBytes: bytes, partID: source.partID)
                    }
                    let maxWait = DownloadPlan.maxStartWait(equalizerAudible: sound?.equalizer.isAudible ?? false,
                                                            crossfadeOn: sound?.crossfade.length != nil)
                    route = DownloadPlan.startRoute(base: route, isCached: false, estimatedSeconds: estimate,
                                                    maxWait: maxWait)
                    if route == .native {
                        // Streams only when a second try couldn't be quick either, or, with
                        // the equalizer or crossfade on, when the further tries fail too.
                        do {
                            let patience: Duration = maxWait.isFinite ? .seconds(2) : .seconds(120)
                            fileURL = try await cache.fetchForPlayback(source, patience: patience)
                        } catch {
                            log("download \(track.ratingKey) failed, streaming: \((error as NSError).code)")
                            route = .engine
                        }
                    }
                    // The stream is about to need the server to itself.
                    if route == .engine { await cache.cancelBackgroundTransfers() }
                } else {
                    return nil
                }
            } else {
                route = .engine
            }
        }

        await measureIfNeeded(track, fileURL: fileURL)
        let gainDB = gain(for: track, inAlbumOrder: queue.currentPlaysInAlbumOrder)
        if someoneWaits {
            log("start \(track.ratingKey) \(route.rawValue) cached=\(wasCached) ready after \(ContinuousClock.now - began) gain \(String(format: "%.1f", gainDB)) dB")
        }
        return MusicTrackRequest(
            track: track,
            route: route,
            fileURL: fileURL,
            streamURL: streamURL,
            headers: client.requestHeaders,
            gainDB: gainDB
        )
    }

    /// Gives the engine the song after the current one, with its gain and how it joins.
    /// Called again whenever any of that may have changed, and when a download finishes.
    private func prepareNextTrack() async {
        followerTicket += 1
        let ticket = followerTicket
        guard let engine, !isStarting else { return }
        guard queue.current != nil, queue.isNextPredictable, let next = queue.peekNext else {
            engine.enqueueNext(nil)
            return
        }
        var request = await buildRequest(for: next, someoneWaits: false)
        // A newer call, or a queue that moved on while the cache was read, owns the follower.
        guard ticket == followerTicket, !isStarting, queue.peekNext?.id == next.id,
              let current = queue.current else { return }
        request?.gainDB = gain(for: next, inAlbumOrder: queue.nextPlaysInAlbumOrder)
        request?.join = CrossfadePlanner().plan(outgoing: current, incoming: next,
                                                setting: sound?.crossfade ?? .off, queue: queue)
        log("follower \(next.ratingKey) \(request.map { "\($0.route.rawValue) gain=\(String(format: "%.1f", $0.gainDB)) join=\($0.join == .gapless ? "gapless" : "crossfade")" } ?? "not ready")")
        engine.enqueueNext(request)
    }

    /// Downloads what is coming up, one song at a time in play order; further into the album on
    /// the local network (`DownloadPlan`).
    private func prefetchUpcoming() {
        prefetchTicket += 1
        let ticket = prefetchTicket
        // Another file's download would cut off the one someone waits for, or a video's.
        guard !isStarting, mediaFocus?.owner != .film, let client = session?.client, let cache else { return }
        // A stream and a download cut each other off: the downloads wait for the stream's end
        // (the position timer comes back here).
        downloadsHeld = activeRoute == .engine && duration - position > 30
        if downloadsHeld {
            log("downloads held while streaming")
            Task { await cache.cancelBackgroundTransfers() }
            return
        }
        let isLocal = session?.connection?.connection.route == .local
        var upNext = queue.upNext
        // Repeat plays what `upNext` doesn't list: the track itself, or the context again.
        if let next = queue.peekNext, queue.repeatMode == .one || upNext.isEmpty { upNext.insert(next, at: 0) }
        let wanted = DownloadPlan.prefetch(current: queue.current, upNext: upNext, isLocalNetwork: isLocal)
        var pins = Set(wanted.compactMap(\.partID))
        if let id = queue.current?.partID { pins.insert(id) }
        let sources = wanted.compactMap { source(for: $0, client: client) }
        let keys = Dictionary(wanted.compactMap { track in track.partID.map { ($0, track.ratingKey) } },
                              uniquingKeysWith: { first, _ in first })
        log("prefetch \(wanted.map(\.ratingKey).joined(separator: ",")) local=\(isLocal)")
        Task { [weak self] in
            await cache.pin(pins)
            for source in sources {
                // A connection can drop part way; what arrived is kept and the next attempt
                // carries on from it.
                for attempt in 1...3 {
                    // A newer round takes over between downloads. One under way is left to
                    // finish: a song someone waits for may be sharing it.
                    guard self?.prefetchTicket == ticket else { return }
                    do {
                        _ = try await cache.fetch(source)
                    } catch {
                        self?.log("download \(keys[source.partID] ?? "?") attempt \(attempt) failed: \((error as NSError).code)")
                        try? await Task.sleep(for: .seconds(attempt))
                        continue
                    }
                    self?.log("cached \(keys[source.partID] ?? "?")")
                    guard let self, self.prefetchTicket == ticket else { return }
                    if self.queue.peekNext?.partID == source.partID { await self.prepareNextTrack() }
                    break
                }
            }
        }
    }

    /// DEBUG test output; rating keys only, never titles or URLs.
    private func log(_ message: @autoclosure () -> String) {
        #if DEBUG
        print("MUSIC \(message())")
        #endif
    }

    /// Moves the queue to a song the engine began by itself. False when it wasn't the one
    /// that comes next: what the queue says is started instead.
    private func follow(_ track: QueuedTrack) -> Bool {
        guard track.id != engineEntryID else { return true }
        let result = queue.follow(track)
        engineEntryID = track.id
        switch result {
        case .current: return true
        case .advanced:
            saveQueue()
            return true
        case .mismatch:
            saveQueue()
            if let current = queue.current { startTrack(current) } else { stop() }
            return false
        }
    }

    private func handleEngineEvent(_ event: MusicEvent) {
        switch event {
        case .trackStarted(let started, let route):
            guard follow(started) else { return }
            activeRoute = route
            status = engine?.status ?? .playing
            duration = engine?.duration ?? started.duration
            position = engine?.position ?? 0
            reportSong()
            if reporter == nil { startReporter(for: started) }
            loadArtwork(for: started)
            publishNowPlaying()
            prefetchUpcoming()
            Task { await prepareNextTrack() }
            refillHandler?()
        case .trackEnded(_, let ended):
            let activeReporter = reporter
            reporter = nil
            if let activeReporter {
                Task { await activeReporter.stop(at: ended) }
            }
        case .advancing(let track):
            guard follow(track) else { return }
            if MusicRoute.choose(codec: track.codec, channels: track.channels) == .engine, let cache {
                Task { await cache.cancelBackgroundTransfers() }
            }
            status = .loading
            playWhenReady = true
            position = 0
            duration = track.duration
            reportSong()
            loadArtwork(for: track)
            publishNowPlaying()
        case .needsNext:
            Task { await prepareNextTrack() }
        case .finished:
            // No follower was ready (or the queue is over): the queue moves on here.
            let following = queue.advance(userInitiated: false)
            saveQueue()
            if let following {
                startTrack(following)
            } else {
                status = .ended
                position = 0
                reportSong()
                nowPlaying.clear()
                mediaFocus?.musicDidStop()
            }
        case .failed(_, let message):
            error = message
            status = .failed(message)
            reportSong()
        }
    }

    private func startPositionTimer() {
        positionTask?.cancel()
        positionTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, let engine = self.engine else { continue }
                // While the next song is fetched the engine has nothing to say.
                guard !self.isStarting else { continue }
                self.position = engine.position
                if self.status != engine.status { self.status = engine.status }
                self.reporter?.sample(position: self.position, isPlaying: self.status == .playing)
                self.reportSong()
                self.publishNowPlaying()
                if self.downloadsHeld, !self.isStreamingFromServer, self.status == .playing { self.prefetchUpcoming() }
            }
        }
    }

    private func activateNowPlaying() {
        guard !nowPlayingActive else { return }
        nowPlayingActive = true
        nowPlaying.activate(handlers: NowPlayingPublisher.Handlers(
            play: { [weak self] in self?.resume() },
            pause: { [weak self] in self?.pause() },
            togglePlayPause: { [weak self] in self?.togglePlayPause() },
            nextTrack: { [weak self] in self?.next() },
            previousTrack: { [weak self] in self?.previous() },
            seek: { [weak self] seconds in Task { await self?.seek(to: seconds) } }
        ))
    }

    private func publishNowPlaying() {
        guard nowPlayingActive, let track = queue.current else { return }
        let count = queue.history.count + 1 + queue.upNext.count
        let index = queue.history.count
        nowPlaying.setNavigationEnabled(next: queue.peekNext != nil, previous: !queue.history.isEmpty || position > 0)
        nowPlaying.publish(
            track: track,
            position: position,
            duration: duration,
            isPlaying: status == .playing,
            queueIndex: index,
            queueCount: count,
            artwork: currentArtwork
        )
    }

    private func loadArtwork(for track: QueuedTrack) {
        artworkTask?.cancel()
        currentArtwork = nil
        guard let session, let url = session.squareURL(track.thumb, pixelWidth: 600) else { return }
        artworkTask = Task { [weak self] in
            guard let cg = try? await session.images.image(for: url, pixelSize: 600),
                  !Task.isCancelled else { return }
            self?.currentArtwork = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            self?.publishNowPlaying()
        }
    }

    private func saveQueue() {
        guard let serverID = session?.currentServer?.clientIdentifier else { return }
        let userID = session?.account.map { String($0.id) } ?? "default"
        MusicQueueStore.save(queue, serverID: serverID, userID: userID)
        refillHandler?()
    }
}
