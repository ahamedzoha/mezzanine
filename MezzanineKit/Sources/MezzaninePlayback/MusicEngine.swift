import Foundation
import AVFAudio
import AudioToolbox
import Observation
import Synchronization
import MezzanineKit

/// Plays music: two `AVAudioPlayerNode` decks into one graph, plus a second AetherEngine deck
/// for what `AVAudioFile` can't play well.
///
/// ```
/// deck A player → gain A → mixer A ─┐
///                                    ├→ bus → EQ → (keep) → peak limiter → (choose) → main → output
/// deck B player → gain B → mixer B ─┘
/// ```
/// - Native tracks are whole local files (`TrackCache`). Consecutive tracks in the same format
///   and at the same leveling gain are scheduled back to back on one player: sample-exact
///   gapless. When the next track differs (sample rate, channels, gain) it is scheduled on the
///   idle deck and started at the first deck's end time, so the join is aligned to the engine
///   clock instead of sample-exact.
/// - A follower whose request carries a crossfade starts on the idle deck while the current
///   track is still sounding. Each deck's gain unit (`DeckGainUnit`) carries its track's
///   leveling gain and its fade, per sample on the render clock. Everything is in
///   place when the follower is scheduled, so a busy main thread can't leave a track silent or
///   at the wrong level; it only delays the events. The follower becomes `current` the moment it
///   sounds, and the outgoing track plays out as the tail.
/// - A follower that has to be taken back from the playing deck is replaced without a gap: the
///   current track moves to the other deck at a render time a moment ahead.
/// - The equalizer is `EqualizerSettings` on ten parametric bands. The limiter's output is in
///   the signal path only while something can push the signal over full scale (positive gain,
///   the equalizer, two tracks overlapping); otherwise what leaves is what came in
///   (`LimiterSwitch`).
/// - Match source sample rate (`matchesSampleRate`) switches the output device between tracks
///   and rebuilds the graph at its rate. A follower that needs another rate is not scheduled:
///   the current track ends, the device switches, the next starts.
/// - Anything `AVAudioFile` refuses, and WMA and surround, plays on `EngineDeck`. Joins to and
///   from it are plain (not gapless, no crossfade), and the equalizer, the boost and the spectrum
///   don't reach it. Vorbis plays here from the cache's decoded copy (`DecodedCopy`).
///
/// macOS 27 deprecates `connect(_:to:format:)` and `play()` / `play(at:)`; see
/// `AudioGraphCompat.swift` for how the macOS 26 target stays warning-free.
///
/// `scheduleSegment` completion handlers run on a private queue. Closures made inside this
/// main-actor class would inherit its isolation and trap there (the artwork-handler crash), so
/// every handler is built by a nonisolated helper and hops back with a `Task`.
@MainActor
@Observable
public final class MusicEngine {
    public enum Mode: Sendable {
        /// The real output device.
        case live
        /// No device: the owner pulls rendered audio with `renderOffline` (tests and the Lab).
        case offline(sampleRate: Double)
    }

    // MARK: Published state

    public private(set) var status: MusicStatus = .idle
    public private(set) var current: MusicTrackRequest?
    /// The follower the owner queued; scheduled ahead when it can be.
    public private(set) var upcoming: MusicTrackRequest?
    public private(set) var activeRoute: MusicRoute = .native
    public private(set) var duration: TimeInterval = 0
    /// How long the last `play` took to put its first audio into the graph (native deck).
    public private(set) var firstAudioLatency: Duration?
    /// The track before this one is still fading out.
    public private(set) var isCrossfading = false
    /// The peak limiter is in the signal path.
    public private(set) var isLimiterEngaged = false
    /// The rate the graph renders at (the output's, in live mode).
    public private(set) var graphSampleRate: Double

    /// 0…1, in front of the output.
    public var volume: Float = 1 { didSet { applyVolume() } }
    public var isMuted = false { didSet { applyVolume() } }
    public var equalizer = EqualizerSettings.flat {
        didSet { if equalizer != oldValue { applyEqualizer() } }
    }
    /// Hold to compare: the bands are bypassed but the headroom pre-amp stays, so comparing
    /// isn't a loudness trick.
    public var isComparingEqualizer = false {
        didSet { if isComparingEqualizer != oldValue { applyEqualizer() } }
    }
    /// "Match source sample rate" for the current output. Switching it on applies from the next
    /// track that starts; switching it off restores the device at once and resumes the current
    /// track where it was.
    public var matchesSampleRate = false {
        didSet { if matchesSampleRate != oldValue { sampleRateSettingChanged() } }
    }
    @ObservationIgnored public var onEvent: (@MainActor (MusicEvent) -> Void)?
    /// The device-rate switcher: the Mac's devices in live mode, or whatever was passed in.
    @ObservationIgnored public let outputRate: OutputSampleRate?

    // MARK: Graph

    @ObservationIgnored let engine = AVAudioEngine()
    @ObservationIgnored private var decks: [Deck] = []
    @ObservationIgnored private let bus = AVAudioMixerNode()
    @ObservationIgnored let eq = AVAudioUnitEQ(numberOfBands: EqualizerSettings.frequencies.count)
    @ObservationIgnored private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    /// Nil when the engine was made without a limiter.
    @ObservationIgnored private var limiterSwitch: (input: AVAudioUnitEffect, output: AVAudioUnitEffect, link: LimiterSwitch)?
    @ObservationIgnored private let mode: Mode

    // MARK: Transport state

    /// Scheduled native audio: the current track, then at most one follower.
    @ObservationIgnored private var slots: [Slot] = []
    /// The track that just stopped being current and still sounds on the other deck.
    @ObservationIgnored private var tail: Slot?
    @ObservationIgnored private var nextSlotID = 1
    /// Changes whenever playback is replaced; stale asynchronous work compares it.
    @ObservationIgnored private var playToken = 0
    @ObservationIgnored private var pausedPosition: TimeInterval = 0
    @ObservationIgnored private var lastKnownPosition: TimeInterval = 0
    /// Play or pause once what is loading has loaded.
    @ObservationIgnored private var wantsPlayback = true
    /// A seek asked for while loading.
    @ObservationIgnored private var pendingSeek: TimeInterval?
    /// The audio engine was stopped under a paused track: schedule it again before resuming.
    @ObservationIgnored private var needsReschedule = false
    @ObservationIgnored private var isAdvancing = false
    /// A join couldn't be timed yet (a deck has to render first): try again shortly.
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var needsRetry = false
    @ObservationIgnored private var engineDeck: EngineDeck?
    @ObservationIgnored private var firstAudioTask: Task<Void, Never>?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) private var configObserver: NSObjectProtocol?

    private final class Deck {
        let player = AVAudioPlayerNode()
        let gain: AVAudioUnitEffect
        let control: DeckGainControl
        /// Converts the file's format to the graph's.
        let mixer = AVAudioMixerNode()
        var connectedFormat: AVAudioFormat?
        /// The render time the player reported when it was last started: it belongs to the run
        /// before, and says nothing about this one.
        var staleRenderSample: AVAudioFramePosition?
        /// Connected while the engine ran: until the deck renders something due after this host
        /// time its clock is the old format's, and nothing can be timed against it.
        var awaitsRenderSince: UInt64?
        init(gain: AVAudioUnitEffect, control: DeckGainControl) {
            self.gain = gain
            self.control = control
        }
    }

    /// A fade on a track's own clock, in frames of its file (`length` 0: a cut).
    private struct Fade {
        var start: AVAudioFramePosition
        var length: AVAudioFramePosition
    }

    /// One scheduled stretch of a file. `startSample` is where it begins on its deck's player
    /// timeline (0 for the first thing after the deck started).
    private struct Slot {
        var id: Int
        var request: MusicTrackRequest
        var file: AVAudioFile
        var deck: Int
        var startFrame: AVAudioFramePosition
        var frames: AVAudioFrameCount
        var startSample: AVAudioFramePosition
        /// A crossfading follower: the frame of the current track where it starts to sound.
        var handover: AVAudioFramePosition?
        /// A stretch the current track has moved away from: finished once past this frame.
        var retireFrame: AVAudioFramePosition?
        var fadeIn: Fade?
        var fadeOut: Fade?
        var curve: FadeCurve = .equalPower
        /// The completion handler fired (live mode: it has played back).
        var isPlayed = false

        var sampleRate: Double { file.processingFormat.sampleRate }
        var endFrame: AVAudioFramePosition { startFrame + AVAudioFramePosition(frames) }
        func seconds(_ frame: AVAudioFramePosition) -> TimeInterval { Double(frame) / sampleRate }
    }

    private var isLive: Bool {
        if case .live = mode { return true }
        return false
    }

    /// How far ahead a start on another deck is set, so the main thread is done before it.
    private var scheduleLead: TimeInterval { isLive ? 0.1 : 0.02 }

    /// `rateDevices` is what `matchesSampleRate` switches: live mode uses the Mac's own when
    /// none is given; offline mode has none unless a test passes a fake.
    public init(mode: Mode = .live, bypassLimiter: Bool = false, rateDevices: (any OutputRateDevices)? = nil) throws {
        self.mode = mode
        switch mode {
        case .live:
            let hardware = engine.outputNode.outputFormat(forBus: 0)
            graphSampleRate = hardware.channelCount > 0 && hardware.sampleRate > 0 ? hardware.sampleRate : 44_100
            outputRate = OutputSampleRate(devices: rateDevices ?? CoreAudioRateDevices())
        case .offline(let sampleRate):
            graphSampleRate = sampleRate
            outputRate = rateDevices.map { OutputSampleRate(devices: $0) }
        }
        for _ in 0..<2 {
            let (gain, control) = try MusicRenderUnits.deckGain()
            let deck = Deck(gain: gain, control: control)
            engine.attach(deck.player)
            engine.attach(deck.gain)
            engine.attach(deck.mixer)
            decks.append(deck)
        }
        engine.attach(bus)
        engine.attach(eq)
        engine.attach(limiter)
        if !bypassLimiter {
            let stage = try MusicRenderUnits.limiterSwitch()
            engine.attach(stage.input)
            engine.attach(stage.output)
            limiterSwitch = stage
        }
        limiter.bypass = bypassLimiter
        try connectGraph()
        applyEqualizer()
        if case .offline = mode {
            try engine.enableManualRenderingMode(.offline, format: graphFormat(), maximumFrameCount: 4096)
        } else {
            configObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.handleConfigurationChange() }
            }
        }
        applyVolume()
    }

    deinit {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
    }

    // MARK: Transport

    /// Starts a track, replacing whatever plays (and any follower). `startAt` seeks before the
    /// first sample; `autoplay: false` leaves it loaded and paused.
    public func play(_ request: MusicTrackRequest, startAt: TimeInterval = 0, autoplay: Bool = true) async throws {
        let began = ContinuousClock.now
        playToken += 1
        let token = playToken
        resetTransport()
        upcoming = nil
        status = .loading
        current = request
        duration = request.track.duration
        activeRoute = request.route
        wantsPlayback = autoplay
        pausedPosition = max(0, startAt)
        lastKnownPosition = pausedPosition
        stateChanged()
        do {
            try await prepareOutput(for: request, token: token)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            guard token == playToken else { throw CancellationError() }
            fail(request, error)
            throw error
        }
        var route = request.route
        if route == .native {
            do {
                try startNative(request, at: pendingSeek ?? startAt)
            } catch {
                stopDecks()
                guard request.streamURL != nil else {
                    fail(request, error)
                    throw error
                }
                // `AVAudioFile` refused the file: the engine deck takes it.
                route = .engine
            }
        }
        if route == .engine {
            do {
                try await startOnEngineDeck(request, startAt: startAt, token: token)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard token == playToken else { throw CancellationError() }
                fail(request, error)
                throw error
            }
        }
        measureFirstAudio(since: began)
        onEvent?(.trackStarted(request.track, route: route))
        if upcoming == nil, token == playToken { onEvent?(.needsNext) }
    }

    public func pause() {
        if status == .loading {
            wantsPlayback = false
            return
        }
        advanceState()
        guard status == .playing else { return }
        if activeRoute == .engine {
            pausedPosition = position
            engineDeck?.pause()
        } else {
            let at = position
            if tail?.retireFrame != nil {
                // Between decks: put the current track on one of them, paused.
                reschedule(at: at, playing: false, keepFades: true)
            } else {
                // A follower on the other deck waits for its start time; pausing would let it
                // start on resume. It is scheduled again on resume.
                if slots.count > 1, slots[1].deck != slots[0].deck { removeFollower() }
                for deck in soundingDecks {
                    decks[deck].control.hold()
                    decks[deck].player.pause()
                }
            }
            pausedPosition = at
        }
        status = .paused
        stateChanged()
    }

    public func resume() {
        if status == .loading {
            wantsPlayback = true
            return
        }
        guard status == .paused else { return }
        if activeRoute == .engine {
            engineDeck?.play()
            status = .playing
            return
        }
        guard let slot = slots.first else { return }
        if needsReschedule {
            restart(at: pausedPosition, playing: true)
            return
        }
        do {
            try startEngineIfNeeded()
            let sounding = soundingDecks
            for deck in sounding { try startDeck(deck) }
            status = .playing
            for deck in sounding { applyEnvelope(deck: deck) }
        } catch {
            fail(slot.request, error)
            return
        }
        advanceState()
        scheduleUpcomingIfPossible()
        stateChanged()
    }

    public func togglePlayPause() {
        switch status {
        case .playing: pause()
        case .paused: resume()
        default: break
        }
    }

    /// Stops and forgets the track, and puts a switched output back at its own rate.
    public func stop() {
        halt()
        restoreOutputRate()
    }

    /// `stop` without restoring the output's rate: for an owner about to play something else.
    public func halt() {
        playToken += 1
        resetTransport()
        current = nil
        upcoming = nil
        duration = 0
        status = .idle
        stateChanged()
    }

    /// Gives the output back its own rate while paused (something else is about to use it).
    /// Resuming switches again.
    public func releaseOutputRate() {
        guard status != .playing, status != .loading, outputRate?.changedDevices.isEmpty == false else { return }
        if activeRoute == .native, status == .paused { needsReschedule = true }
        restoreOutputRate()
    }

    /// Moves within the current track. Exact on the native deck (frames, not time estimates).
    /// A fade in progress ends: the track sought in plays at full level.
    public func seek(to seconds: TimeInterval) async {
        if status == .loading {
            pendingSeek = max(0, seconds)
            pausedPosition = pendingSeek ?? 0
            return
        }
        advanceState()
        let target = min(max(0, seconds), max(0, duration - 0.05))
        if activeRoute == .engine {
            if status == .paused { pausedPosition = target }
            await engineDeck?.seek(to: target)
            return
        }
        guard status == .playing || status == .paused, !slots.isEmpty else { return }
        if needsReschedule {
            pausedPosition = target
            return
        }
        reschedule(at: target, playing: status == .playing, keepFades: false)
    }

    /// Where the current track is, in seconds.
    public var position: TimeInterval {
        if status == .loading || current == nil { return pausedPosition }
        if activeRoute == .engine { return engineDeck?.position ?? 0 }
        guard status == .playing, let slot = slots.first else { return pausedPosition }
        guard let frame = contentFrame(slot) else { return lastKnownPosition }
        lastKnownPosition = min(duration, max(0, slot.seconds(frame)))
        return lastKnownPosition
    }

    // MARK: The follower

    /// Sets the track that follows the current one (nil clears it), with how it joins
    /// (`MusicTrackRequest.join`). On the native deck it is scheduled now; otherwise it starts
    /// when the current track ends. Passing the follower again with a new gain or join
    /// schedules it again.
    public func enqueueNext(_ request: MusicTrackRequest?) {
        advanceState()
        if slots.count > 1 {
            if let request, slots[1].request.schedulesLike(request) {
                upcoming = request
                return
            }
            upcoming = request
            // Too close to the join to take the scheduled one back: it plays, and the owner
            // hears of it through `trackStarted`.
            guard removeFollower() else { return }
        } else {
            upcoming = request
        }
        scheduleUpcomingIfPossible()
        stateChanged()
    }

    /// Changes the leveling gain of the track playing now.
    public func updateCurrentGain(_ gainDB: Double) {
        advanceState()
        guard var request = current, abs(request.gainDB - gainDB) >= 0.05 else { return }
        request.gainDB = gainDB
        current = request
        if activeRoute == .native, !slots.isEmpty {
            slots[0].request.gainDB = gainDB
            if status == .playing { applyEnvelope(deck: slots[0].deck) }
            // A follower behind it on the same deck would inherit the new gain: it comes off,
            // to be scheduled with its own.
            if slots.count > 1, slots[1].deck == slots[0].deck { removeFollower() }
            scheduleUpcomingIfPossible()
        } else {
            applyVolume()
        }
        stateChanged()
    }

    /// Applies joins that have already happened in the audio but not been reported yet. Call it
    /// before changing what comes next, so the change is made against what is really playing.
    public func settle() { advanceState() }

    private func scheduleUpcomingIfPossible() {
        // While a tail still sounds, the next join waits: it may need the other deck, and a
        // follower queued behind the current track couldn't be taken back without it.
        guard status == .playing, activeRoute == .native, slots.count == 1, tail == nil, let next = upcoming,
              next.route == .native, let url = next.fileURL,
              let file = try? AVAudioFile(forReading: url), file.length > 0 else { return }
        // Another rate: no join is scheduled. The track ends, the output switches, this starts.
        guard !needsOutputSwitch(rate: file.processingFormat.sampleRate) else { return }
        if case .crossfade(let parameters) = next.join,
           scheduleCrossfade(next, file: file, parameters: parameters) { return }
        scheduleGapless(next, file: file)
    }

    private func scheduleGapless(_ next: MusicTrackRequest, file: AVAudioFile) {
        let first = slots[0]
        let sameFormat = Self.sameFormat(file.processingFormat, first.file.processingFormat)
        let sameGain = abs(next.gainDB - first.request.gainDB) < 0.05
        do {
            if sameFormat && sameGain && first.fadeOut == nil {
                let left = first.endFrame - reachedFrame(first)
                // Too late to append: the end-of-track path plays it.
                guard first.seconds(left) > (isLive ? 0.05 : 0) else { return }
                // Back to back on one player: sample-exact.
                let slot = makeSlot(next, file: file, deck: first.deck, startFrame: 0,
                                    startSample: first.startSample + AVAudioFramePosition(first.frames))
                try enqueueSegment(slot)
                slots.append(slot)
                stateChanged()
            } else {
                let other = 1 - first.deck
                guard try deckIsReady(other, format: file.processingFormat),
                      let end = nodeSample(first, frame: first.endFrame),
                      let when = time(end, on: first.deck, rate: first.sampleRate,
                                      convertedTo: other, rate: file.processingFormat.sampleRate) else {
                    retryScheduling()
                    return
                }
                let slot = makeSlot(next, file: file, deck: other, startFrame: 0, startSample: 0)
                try enqueueSegment(slot)
                prepare(deck: other, for: slot)
                try startDeck(other, at: when)
                slots.append(slot)
                stateChanged()
            }
        } catch {
            // The follower can't be pre-scheduled; it starts when the current track ends.
            slots = Array(slots.prefix(1))
        }
    }

    /// Puts the follower on the idle deck so it starts while the current track still sounds,
    /// and gives both decks their ramps. False: join plainly instead (true also when it is to
    /// be tried again in a moment).
    private func scheduleCrossfade(_ next: MusicTrackRequest, file: AVAudioFile, parameters: CrossfadeParameters) -> Bool {
        var outgoing = slots[0]
        let position = outgoing.seconds(reachedFrame(outgoing))
        let incomingRate = file.processingFormat.sampleRate
        guard let timing = CrossfadeTiming.resolve(
            parameters, outgoingDuration: outgoing.seconds(outgoing.file.length),
            incomingDuration: Double(file.length) / incomingRate,
            earliestStart: position + (isLive ? scheduleLead : 0)) else { return false }
        func frame(_ seconds: Double) -> AVAudioFramePosition { AVAudioFramePosition((seconds * outgoing.sampleRate).rounded()) }
        let handover = frame(timing.handover)
        guard handover < outgoing.endFrame else { return false }
        let other = 1 - outgoing.deck
        let ready: Bool
        do { ready = try deckIsReady(other, format: file.processingFormat) } catch { return false }
        guard ready, let start = nodeSample(outgoing, frame: handover),
              let when = time(start, on: outgoing.deck, rate: outgoing.sampleRate,
                              convertedTo: other, rate: incomingRate) else {
            retryScheduling()
            return true
        }
        var incoming = makeSlot(next, file: file, deck: other, startFrame: 0, startSample: 0)
        incoming.handover = handover
        incoming.curve = timing.curve
        if timing.incomingFadeLength > 0 {
            incoming.fadeIn = Fade(start: 0, length: AVAudioFramePosition(timing.incomingFadeLength * incomingRate))
        }
        do {
            try enqueueSegment(incoming)
            // The incoming ramp is known before its first sample renders.
            prepare(deck: other, for: incoming, envelope: envelope(for: incoming, origin: when.sampleTime))
            try startDeck(other, at: when)
        } catch {
            stopDeck(other)
            return false
        }
        outgoing.curve = timing.curve
        outgoing.fadeOut = timing.outgoingFadeLength > 0
            ? Fade(start: frame(timing.outgoingFadeStart), length: frame(timing.outgoingFadeLength)) : nil
        slots = [outgoing, incoming]
        applyEnvelope(deck: outgoing.deck)
        stateChanged()
        Self.log("XFADE scheduled at \(Self.format(timing.handover))s of \(Self.format(outgoing.seconds(outgoing.file.length)))s out=\(Self.format(timing.outgoingFadeLength))s in=\(Self.format(timing.incomingFadeLength))s deck=\(other)")
        return true
    }

    /// Takes the scheduled follower back (`upcoming` is left to the caller). False when it is
    /// too late to.
    @discardableResult
    private func removeFollower() -> Bool {
        guard slots.count > 1 else { return true }
        let follower = slots[1]
        if follower.deck != slots[0].deck {
            slots.removeLast()
            stopDeck(follower.deck)
            if follower.handover != nil {
                slots[0].fadeOut = nil
                if status == .playing { applyEnvelope(deck: slots[0].deck) }
                Self.log("XFADE cancelled")
            }
            stateChanged()
            return true
        }
        // The same player holds it in its queue, which can't be edited.
        if status == .playing { return moveCurrentToOtherDeck() }
        reschedule(at: pausedPosition, playing: false, keepFades: true)
        return true
    }

    /// Carries the current track over to the idle deck, which takes up at a render time a
    /// moment ahead while this one lets go over 20 ms. The two ramps are linear, so where the
    /// decks line up sample for sample (a file at the output's rate) the sum is the file; where
    /// a rate conversion leaves them a couple of milliseconds apart, there is still no click.
    /// What was queued behind the track on the old deck is dropped with it.
    private func moveCurrentToOtherDeck() -> Bool {
        guard let playing = slots.first else { return false }
        dropTail()
        let lead = AVAudioFramePosition(scheduleLead * playing.sampleRate)
        let blend = AVAudioFramePosition(0.02 * playing.sampleRate)
        let switchFrame = reachedFrame(playing) + lead
        guard switchFrame + blend + lead < playing.endFrame,
              let file = try? AVAudioFile(forReading: playing.file.url),
              let start = nodeSample(playing, frame: switchFrame) else { return false }
        let other = 1 - playing.deck
        guard (try? deckIsReady(other, format: file.processingFormat)) == true,
              let when = time(start, on: playing.deck, rate: playing.sampleRate,
                              convertedTo: other, rate: playing.sampleRate) else {
            // The other deck can't be timed yet (it changed format a moment ago): a brief
            // gap, here on the same deck.
            reschedule(at: playing.seconds(reachedFrame(playing)), playing: true, keepFades: true)
            return true
        }
        var moved = makeSlot(playing.request, file: file, deck: other, startFrame: switchFrame, startSample: 0)
        moved.fadeIn = Fade(start: switchFrame, length: blend)
        moved.curve = .linear
        do {
            try enqueueSegment(moved)
            prepare(deck: other, for: moved, envelope: envelope(for: moved, origin: when.sampleTime))
            try startDeck(other, at: when)
        } catch {
            stopDeck(other)
            return false
        }
        var old = playing
        // (A fade-in the track arrived with is long over: no follower is queued behind a track
        // while the one before it still sounds.)
        old.fadeIn = nil
        old.curve = .linear
        old.retireFrame = switchFrame + blend
        old.fadeOut = Fade(start: switchFrame, length: blend)
        tail = old
        slots = [moved]
        applyEnvelope(deck: old.deck)
        stateChanged()
        return true
    }

    // MARK: Joins

    /// Reports and applies whatever the audio has reached: a crossfade's hand-over, the end of
    /// a track, the end of a tail. Events go out from here, after the state is consistent.
    private func advanceState() {
        guard !isAdvancing else { return }
        isAdvancing = true
        defer { isAdvancing = false }
        while status == .playing, activeRoute == .native {
            if let tail, isDone(tail) {
                dropTail()
                scheduleUpcomingIfPossible()
                matchIdleDeck()
                stateChanged()
            } else if slots.count > 1, let handover = slots[1].handover, let playing = slots.first,
                      (contentFrame(playing) ?? -1) >= handover || isDone(playing) {
                handOver()
            } else if let playing = slots.first, isDone(playing) {
                finishCurrent()
            } else {
                break
            }
        }
    }

    private func isDone(_ slot: Slot) -> Bool {
        if let retire = slot.retireFrame { return (contentFrame(slot) ?? slot.startFrame) >= retire }
        // Offline, `.dataPlayedBack` handlers never fire: the player's position says it.
        if !isLive { return contentFrame(slot).map { $0 >= slot.endFrame } ?? false }
        return slot.isPlayed
    }

    /// The crossfading follower has started to sound: it is the current track from here, and
    /// the one before it plays out on its own deck.
    private func handOver() {
        let outgoing = slots.removeFirst()
        let left = outgoing.seconds(contentFrame(outgoing) ?? outgoing.endFrame)
        tail = outgoing
        let incoming = slots[0]
        adopt(incoming)
        stateChanged()
        Self.log("XFADE hand over at \(Self.format(left))s, next at \(Self.format(position))s")
        onEvent?(.trackEnded(outgoing.request.track, position: left))
        onEvent?(.trackStarted(incoming.request.track, route: .native))
        onEvent?(.needsNext)
        scheduleUpcomingIfPossible()
    }

    private func finishCurrent() {
        let finished = slots.removeFirst()
        let length = finished.seconds(finished.file.length)
        guard let follower = slots.first else {
            endCurrent(finished.request, at: length)
            return
        }
        // Gapless: the follower is already sounding.
        adopt(follower)
        if follower.deck != finished.deck { stopDeck(finished.deck) }
        applyEnvelope(deck: follower.deck)
        stateChanged()
        Self.log("GAP join \(follower.deck == finished.deck ? "same deck" : "other deck")")
        onEvent?(.trackEnded(finished.request.track, position: length))
        onEvent?(.trackStarted(follower.request.track, route: .native))
        onEvent?(.needsNext)
        scheduleUpcomingIfPossible()
        matchIdleDeck()
    }

    private func adopt(_ slot: Slot) {
        current = slot.request
        duration = slot.seconds(slot.file.length)
        upcoming = nil
        pausedPosition = 0
        lastKnownPosition = 0
    }

    /// The current track is over with nothing scheduled behind it (either deck).
    private func endCurrent(_ finished: MusicTrackRequest, at position: TimeInterval) {
        if let next = upcoming {
            resetTransport()
            upcoming = nil
            current = next
            status = .loading
            duration = next.track.duration
            activeRoute = next.route
            wantsPlayback = true
            let token = playToken
            stateChanged()
            onEvent?(.trackEnded(finished.track, position: position))
            onEvent?(.advancing(next.track))
            Task { @MainActor in
                guard token == self.playToken else { return }
                do { try await self.play(next, autoplay: self.wantsPlayback) } catch { /* `play` reported it */ }
            }
        } else {
            stopDecks()
            status = .ended
            pausedPosition = position
            stateChanged()
            restoreOutputRateUnlessReplaced()
            onEvent?(.trackEnded(finished.track, position: position))
            onEvent?(.finished)
        }
    }

    private func dropTail() {
        guard let finished = tail else { return }
        tail = nil
        if !slots.contains(where: { $0.deck == finished.deck }) { stopDeck(finished.deck) }
    }

    /// Gives a free deck the current track's format ahead of need: most followers share it, and
    /// moving the track between decks needs it.
    private func matchIdleDeck() {
        guard !needsRetry, let playing = slots.first, slots.count == 1, tail == nil else { return }
        let other = 1 - playing.deck
        _ = try? deckIsReady(other, format: playing.file.processingFormat)
    }

    private func slotPlayed(id: Int) {
        // A handler also fires when a player is cut off: an engine that has stopped (the output
        // changed under it) has played nothing back.
        guard engine.isRunning else { return }
        if tail?.id == id {
            tail?.isPlayed = true
        } else if let index = slots.firstIndex(where: { $0.id == id }) {
            slots[index].isPlayed = true
        } else {
            return
        }
        advanceState()
    }

    /// Bookkeeping after any change: the limiter, the crossfade flag and the live poll.
    private func stateChanged() {
        let sounding = slots + [tail].compactMap { $0 }
        let crossfading = tail.map { $0.retireFrame == nil } ?? false
        if isCrossfading != crossfading { isCrossfading = crossfading }
        let overlaps = crossfading || (slots.count > 1 && slots[1].handover != nil)
        let boosted = sounding.contains { $0.request.gainDB > 0.001 }
        let engaged = limiterSwitch != nil && activeRoute == .native && !sounding.isEmpty
            && (equalizer.isAudible || boosted || overlaps)
        limiterSwitch?.link.isEngaged.store(engaged, ordering: .relaxed)
        if isLimiterEngaged != engaged { isLimiterEngaged = engaged }
        updatePoll()
    }

    /// Completion handlers report ends; a hand-over (and a move between decks) is only visible
    /// in the player's position, so live mode watches for it.
    private func updatePoll() {
        pollTask?.cancel()
        pollTask = nil
        let waiting = (slots.count > 1 && slots[1].handover != nil) || tail?.retireFrame != nil
        guard isLive, status == .playing, activeRoute == .native, waiting else { return }
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                try? await Task.sleep(for: .seconds(self.pollInterval()))
                if Task.isCancelled { return }
                self.advanceState()
            }
        }
    }

    private func pollInterval() -> TimeInterval {
        guard tail?.retireFrame == nil, slots.count > 1, let handover = slots[1].handover,
              let playing = slots.first else { return 0.02 }
        let ahead = playing.seconds(handover) - position
        return min(0.5, max(0.02, ahead - 0.02))
    }

    // MARK: Scheduling

    private func startNative(_ request: MusicTrackRequest, at startAt: TimeInterval, fadeIn: Fade? = nil) throws {
        guard let url = request.fileURL else { throw MusicEngineError.noSource }
        let file: AVAudioFile
        do { file = try AVAudioFile(forReading: url) } catch { throw MusicEngineError.cannotOpen(String(describing: error)) }
        guard file.length > 0 else { throw MusicEngineError.cannotOpen("empty file") }
        let sr = file.processingFormat.sampleRate
        duration = Double(file.length) / sr
        let start = min(AVAudioFramePosition(max(0, startAt) * sr), max(0, file.length - 1))
        stopDecks()
        // The leveling gain may have changed while the track was on its way.
        var request = request
        if let latest = current, latest.track.id == request.track.id { request.gainDB = latest.gainDB }
        // The idle deck takes the same format now: its clock settles long before a follower
        // (usually in the same format) is timed against it.
        try connect(decks[1], format: file.processingFormat)
        var slot = makeSlot(request, file: file, deck: 0, startFrame: start, startSample: 0)
        slot.fadeIn = fadeIn
        try enqueueSegment(slot)
        prepare(deck: 0, for: slot)
        slots = [slot]
        try startEngineIfNeeded()
        pausedPosition = slot.seconds(start)
        lastKnownPosition = pausedPosition
        pendingSeek = nil
        needsReschedule = false
        activeRoute = .native
        if wantsPlayback {
            try startDeck(0)
            status = .playing
            applyEnvelope(deck: 0)
        } else {
            status = .paused
        }
        stateChanged()
        scheduleUpcomingIfPossible()
    }

    private func makeSlot(_ request: MusicTrackRequest, file: AVAudioFile, deck: Int,
                          startFrame: AVAudioFramePosition, startSample: AVAudioFramePosition) -> Slot {
        defer { nextSlotID += 1 }
        return Slot(id: nextSlotID, request: request, file: file, deck: deck, startFrame: startFrame,
                    frames: AVAudioFrameCount(max(0, file.length - startFrame)), startSample: startSample)
    }

    private func enqueueSegment(_ slot: Slot) throws {
        let deck = decks[slot.deck]
        try connect(deck, format: slot.file.processingFormat)
        let id = slot.id
        deck.player.scheduleSegment(slot.file, startingFrame: slot.startFrame, frameCount: slot.frames, at: nil,
                                    completionCallbackType: .dataPlayedBack,
                                    completionHandler: Self.completion { [weak self] in
            Task { @MainActor in self?.slotPlayed(id: id) }
        })
    }

    /// Built outside the main actor on purpose (see the type's notes).
    nonisolated private static func completion(_ body: @escaping @Sendable () -> Void) -> @Sendable (AVAudioPlayerNodeCompletionCallbackType) -> Void {
        { _ in body() }
    }

    nonisolated private static func sameFormat(_ a: AVAudioFormat, _ b: AVAudioFormat) -> Bool {
        a.sampleRate == b.sampleRate && a.channelCount == b.channelCount && a.commonFormat == b.commonFormat
    }

    /// Schedules the current track again from `seconds`, dropping the follower (it stays
    /// `upcoming`) and any tail.
    private func reschedule(at seconds: TimeInterval, playing: Bool, keepFades: Bool) {
        guard let slot = slots.first else { return }
        stopDecks()
        let start = min(AVAudioFramePosition(max(0, seconds) * slot.sampleRate), max(0, slot.file.length - 1))
        var again = makeSlot(slot.request, file: slot.file, deck: slot.deck, startFrame: start, startSample: 0)
        if keepFades {
            again.fadeIn = slot.fadeIn
            again.curve = slot.curve
        }
        do {
            try enqueueSegment(again)
            prepare(deck: again.deck, for: again)
            slots = [again]
            pausedPosition = again.seconds(start)
            lastKnownPosition = pausedPosition
            if playing {
                try startEngineIfNeeded()
                try startDeck(again.deck)
                applyEnvelope(deck: again.deck)
                scheduleUpcomingIfPossible()
            }
        } catch {
            fail(slot.request, error)
        }
        stateChanged()
    }

    /// Loads the current track again, with the output set up for it, without any events.
    private func restart(at seconds: TimeInterval, playing: Bool) {
        guard let slot = slots.first, let request = current else { return }
        let fadeIn = slot.fadeIn
        playToken += 1
        let token = playToken
        stopDecks()
        needsReschedule = false
        status = .loading
        wantsPlayback = playing
        pausedPosition = seconds
        stateChanged()
        Task { @MainActor in
            do {
                try await self.prepareOutput(for: request, token: token)
                try self.startNative(request, at: self.pendingSeek ?? seconds, fadeIn: fadeIn)
            } catch is CancellationError {
            } catch {
                if token == self.playToken { self.fail(request, error) }
            }
        }
    }

    // MARK: Render time

    private func startDeck(_ index: Int, at time: AVAudioTime? = nil) throws {
        let deck = decks[index]
        let before = deck.player.lastRenderTime
        deck.staleRenderSample = before?.isSampleTimeValid == true ? before?.sampleTime : nil
        try deck.player.startPlaying(at: time)
    }

    /// Where a deck is in a stretch's file, from the player's clock. Nil until it renders.
    private func contentFrame(_ slot: Slot) -> AVAudioFramePosition? {
        let deck = decks[slot.deck]
        let player = deck.player
        guard player.isPlaying, let node = player.lastRenderTime, node.isSampleTimeValid,
              node.sampleTime != deck.staleRenderSample,
              let time = player.playerTime(forNodeTime: node) else { return nil }
        return min(slot.endFrame, max(slot.startFrame, slot.startFrame + time.sampleTime - slot.startSample))
    }

    /// `contentFrame`, or where the current track was last seen while the player has yet to say.
    private func reachedFrame(_ slot: Slot) -> AVAudioFramePosition {
        contentFrame(slot) ?? min(slot.endFrame, max(slot.startFrame, AVAudioFramePosition(lastKnownPosition * slot.sampleRate)))
    }

    /// The render sample time (on the stretch's deck) at which a frame of its file plays.
    private func nodeSample(_ slot: Slot, frame: AVAudioFramePosition) -> AVAudioFramePosition? {
        let player = decks[slot.deck].player
        guard player.isPlaying,
              let origin = player.nodeTime(forPlayerTime: AVAudioTime(sampleTime: 0, atRate: slot.sampleRate)),
              origin.isSampleTimeValid else { return nil }
        return origin.sampleTime + slot.startSample + (frame - slot.startFrame)
    }

    /// A render time of one deck as a render time of the other.
    ///
    /// Each deck counts samples on a clock of its own: at its file's rate, from an origin that
    /// moves whenever the deck changes rate. The two are related through what each last
    /// rendered, and when (the host time; offline, the same pull). Nil while a deck can't say.
    private func time(_ sample: AVAudioFramePosition, on source: Int, rate sourceRate: Double,
                      convertedTo target: Int, rate targetRate: Double) -> AVAudioTime? {
        let ratio = targetRate / sourceRate
        let a = decks[source].player.lastRenderTime, b = decks[target].player.lastRenderTime
        guard let a, let b, a.isSampleTimeValid, b.isSampleTimeValid else {
            // Nothing rendered since the engine started: the clocks still share their origin.
            guard !isLive else { return nil }
            return AVAudioTime(sampleTime: AVAudioFramePosition((Double(sample) * ratio).rounded()), atRate: targetRate)
        }
        var apart = 0.0
        if isLive {
            guard a.isHostTimeValid, b.isHostTimeValid else { return nil }
            apart = AVAudioTime.seconds(forHostTime: a.hostTime) - AVAudioTime.seconds(forHostTime: b.hostTime)
        }
        let converted = Double(b.sampleTime) + (Double(sample - a.sampleTime) / sourceRate + apart) * targetRate
        return AVAudioTime(sampleTime: AVAudioFramePosition(converted.rounded()), atRate: targetRate)
    }

    /// Stops a free deck and connects it for `format`. False when it must render once before
    /// anything can be timed against it.
    private func deckIsReady(_ index: Int, format: AVAudioFormat) throws -> Bool {
        let deck = decks[index]
        stopDeck(index)
        try connect(deck, format: format)
        guard let since = deck.awaitsRenderSince else { return true }
        // Offline, `pull` clears the mark.
        guard isLive, let render = deck.player.lastRenderTime, render.isHostTimeValid, render.hostTime > since else {
            return false
        }
        deck.awaitsRenderSince = nil
        return true
    }

    private func retryScheduling() {
        needsRetry = true
        guard isLive else { return }
        retryTask?.cancel()
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            self?.retryIfNeeded()
        }
    }

    private func retryIfNeeded() {
        guard needsRetry else { return }
        needsRetry = false
        scheduleUpcomingIfPossible()
    }

    private func envelope(for slot: Slot, origin: AVAudioFramePosition) -> DeckEnvelope {
        func ramp(_ fade: Fade) -> GainRamp {
            GainRamp(start: Double(origin + slot.startSample + (fade.start - slot.startFrame)), length: Double(fade.length))
        }
        return DeckEnvelope(fadeIn: slot.fadeIn.map(ramp), fadeOut: slot.fadeOut.map(ramp), curve: slot.curve)
    }

    private func smoothingFrames(_ rate: Double) -> Int { Int(rate / 100) }

    /// Sets a deck up for audio about to start on it: its leveling gain from the first sample,
    /// and `envelope` when the ramps are already known. A stretch with ramps that aren't known
    /// yet stays silent until `applyEnvelope`.
    private func prepare(deck index: Int, for slot: Slot, envelope: DeckEnvelope? = nil) {
        if envelope == nil, slot.fadeIn != nil {
            decks[index].control.silence()
        } else {
            decks[index].control.set(envelope ?? .unity, level: slot.request.gainLinear, snap: true,
                                     smoothingFrames: smoothingFrames(slot.sampleRate))
        }
    }

    /// Hands a playing deck the gain and ramps of the stretch it is sounding.
    private func applyEnvelope(deck index: Int) {
        guard let slot = tail?.deck == index ? tail : slots.first(where: { $0.deck == index }) else { return }
        var envelope = DeckEnvelope.unity
        if slot.fadeIn != nil || slot.fadeOut != nil {
            // Not playing: the deck holds its gain until it is.
            guard let origin = nodeSample(slot, frame: slot.startFrame) else { return }
            envelope = self.envelope(for: slot, origin: origin - slot.startSample)
        }
        decks[index].control.set(envelope, level: slot.request.gainLinear, snap: false,
                                 smoothingFrames: smoothingFrames(slot.sampleRate))
    }

    private var soundingDecks: [Int] {
        var out: [Int] = []
        if let slot = slots.first { out.append(slot.deck) }
        if let tail, !out.contains(tail.deck) { out.append(tail.deck) }
        return out
    }

    private func stopDeck(_ index: Int) {
        decks[index].player.stop()
        decks[index].control.set(.unity, level: 1, snap: true, smoothingFrames: smoothingFrames(graphSampleRate))
    }

    /// Drops everything scheduled and silences both decks. Late completion handlers find no
    /// slot with their id.
    private func stopDecks() {
        retryTask?.cancel()
        needsRetry = false
        slots = []
        tail = nil
        for index in decks.indices { stopDeck(index) }
    }

    private func resetTransport() {
        firstAudioTask?.cancel()
        stopDecks()
        engineDeck?.stop()
        activeRoute = .native
        pausedPosition = 0
        lastKnownPosition = 0
        pendingSeek = nil
        needsReschedule = false
    }

    // MARK: Engine deck

    private func startOnEngineDeck(_ request: MusicTrackRequest, startAt: TimeInterval, token: Int) async throws {
        guard let url = request.streamURL ?? request.fileURL else { throw MusicEngineError.noSource }
        let deck: EngineDeck
        if let engineDeck { deck = engineDeck } else {
            deck = try EngineDeck()
            deck.onEnded = { [weak self] failure in self?.engineDeckEnded(failure: failure) }
            engineDeck = deck
        }
        activeRoute = .engine
        stateChanged()
        let start = pendingSeek ?? startAt
        pendingSeek = nil
        let autoplay = wantsPlayback
        try await deck.load(url: url, headers: request.headers, startAt: start, autoplay: autoplay,
                            volume: engineVolume(for: request))
        guard token == playToken else { throw CancellationError() }
        // What was asked for while it loaded.
        if let seek = pendingSeek {
            pendingSeek = nil
            await deck.seek(to: seek)
            guard token == playToken else { throw CancellationError() }
        }
        if wantsPlayback != autoplay {
            if wantsPlayback { deck.play() } else { deck.pause() }
        }
        deck.volume = engineVolume(for: current ?? request)
        duration = deck.duration > 0 ? deck.duration : request.track.duration
        pausedPosition = start
        status = wantsPlayback ? .playing : .paused
    }

    private func engineVolume(for request: MusicTrackRequest) -> Float {
        isMuted ? 0 : min(1, volume * request.gainLinear)
    }

    private func engineDeckEnded(failure: String?) {
        guard activeRoute == .engine, status == .playing || status == .paused, let finished = current else { return }
        if let failure {
            status = .failed(failure)
            restoreOutputRateUnlessReplaced()
            onEvent?(.failed(finished.track, failure))
            return
        }
        endCurrent(finished, at: duration)
    }

    // MARK: Spectrum

    @ObservationIgnored private var spectrumHandler: (@MainActor ([Float]) -> Void)?

    /// Band levels (0…1, 32 bands) for the Now Playing room, delivered on the main actor a few
    /// dozen times a second while a handler is set. The tap sits before the volume (after the
    /// equalizer and limiter), so it shows the music at any volume. Set nil to remove the tap (it
    /// costs an FFT per buffer).
    public func setSpectrumHandler(_ handler: (@MainActor ([Float]) -> Void)?) {
        spectrumHandler = handler
        installSpectrumTap()
    }

    /// The last node before the main mixer, so the spectrum shows the music at any volume.
    private var spectrumNode: AVAudioNode { limiterSwitch?.output ?? limiter }

    private func installSpectrumTap() {
        let node = spectrumNode
        node.removeTap(onBus: 0)
        guard let handler = spectrumHandler, isLive else { return }
        node.installAudioTap(bus: 0, bufferSize: 2048, block: Self.spectrumBlock(handler))
    }

    /// Built off the main actor: the tap's block runs on an audio thread (see the class note).
    nonisolated private static func spectrumBlock(_ handler: @escaping @MainActor ([Float]) -> Void) -> AVAudioNodeTapBlock {
        let analyzer = SpectrumAnalyzer()
        let deliver = UncheckedSendable(handler)
        return { buffer, _ in
            guard let channels = buffer.floatChannelData else { return }
            let frames = Int(buffer.frameLength), count = Int(buffer.format.channelCount)
            guard frames > 0, count > 0 else { return }
            var mono = [Float](repeating: 0, count: frames)
            for c in 0..<count {
                let channel = UnsafeBufferPointer(start: channels[c], count: frames)
                for i in 0..<frames { mono[i] += channel[i] }
            }
            if count > 1 { let k = 1 / Float(count); for i in 0..<frames { mono[i] *= k } }
            let levels = mono.withUnsafeBufferPointer { analyzer.levels($0, sampleRate: buffer.format.sampleRate) }
            Task { @MainActor in deliver.value(levels) }
        }
    }

    // MARK: Output

    private func graphFormat() -> AVAudioFormat {
        // A standard format at any positive rate always exists.
        AVAudioFormat(standardFormatWithSampleRate: graphSampleRate, channels: 2)!
    }

    private func connectGraph() throws {
        let format = graphFormat()
        for deck in decks {
            try engine.connectNodes(deck.mixer, to: bus, format: format)
            // Connected before the engine starts, so the deck's clock lines up with the graph's.
            deck.connectedFormat = nil
            try connect(deck, format: format)
        }
        try engine.connectNodes(bus, to: eq, format: format)
        if let stage = limiterSwitch {
            try engine.connectNodes(eq, to: stage.input, format: format)
            try engine.connectNodes(stage.input, to: limiter, format: format)
            try engine.connectNodes(limiter, to: stage.output, format: format)
            try engine.connectNodes(stage.output, to: engine.mainMixerNode, format: format)
            stage.link.delay.store(Int(limiter.auAudioUnit.latency * graphSampleRate), ordering: .relaxed)
            stage.link.rampFrames.store(smoothingFrames(graphSampleRate), ordering: .relaxed)
        } else {
            try engine.connectNodes(eq, to: limiter, format: format)
            try engine.connectNodes(limiter, to: engine.mainMixerNode, format: format)
        }
    }

    private func connect(_ deck: Deck, format: AVAudioFormat) throws {
        if let connected = deck.connectedFormat, Self.sameFormat(connected, format) { return }
        try engine.connectNodes(deck.player, to: deck.gain, format: format)
        try engine.connectNodes(deck.gain, to: deck.mixer, format: format)
        deck.connectedFormat = format
        deck.awaitsRenderSince = engine.isRunning ? settledHostTime(deck) : nil
    }

    /// A host time only audio rendered after now can be due at. A render's host time is when it
    /// is heard, so what was rendered before a connection is already due after it: the old
    /// clock's last word would pass for the new one's, and a song timed by it starts seconds off
    /// (silent until then, or at once).
    private func settledHostTime(_ deck: Deck) -> UInt64 {
        let rendered = [deck.player.lastRenderTime, isLive ? engine.outputNode.lastRenderTime : nil]
            .compactMap { $0 }.filter(\.isHostTimeValid).map(\.hostTime)
        // And past a render under way meanwhile.
        return max(mach_absolute_time(), rendered.max() ?? 0) + AVAudioTime.hostTime(forSeconds: 0.05)
    }

    /// The graph's format is part of its connections: another output rate means connecting it
    /// again with the engine stopped.
    private func rebuildGraph(rate: Double) throws {
        engine.stop()
        if !isLive { engine.disableManualRenderingMode() }
        graphSampleRate = rate
        try connectGraph()
        if isLive { try engine.connectNodes(engine.mainMixerNode, to: engine.outputNode, format: graphFormat()) }
        applyEqualizer()
        if !isLive { try engine.enableManualRenderingMode(.offline, format: graphFormat(), maximumFrameCount: 4096) }
        installSpectrumTap()
        Self.log("RATE graph rebuilt at \(Int(rate)) Hz")
    }

    private func outputSampleRate() -> Double {
        if let rate = outputRate?.currentRate { return rate }
        if isLive { return engine.outputNode.outputFormat(forBus: 0).sampleRate }
        return graphSampleRate
    }

    private func needsOutputSwitch(rate: Double) -> Bool {
        matchesSampleRate && outputRate?.target(trackRate: Int(rate.rounded())) != nil
    }

    /// Before a track starts: switches the output to its rate if matching asks for it, and
    /// builds the graph for the output's rate.
    private func prepareOutput(for request: MusicTrackRequest, token: Int) async throws {
        if let outputRate {
            await outputRate.settle()
            var rate = request.track.samplingRate
            if request.route == .native, let url = request.fileURL, let file = try? AVAudioFile(forReading: url) {
                rate = Int(file.processingFormat.sampleRate.rounded())
            }
            guard token == playToken else { throw CancellationError() }
            if matchesSampleRate, outputRate.needsChange(trackRate: rate) {
                engine.stop()
                await outputRate.match(trackRate: rate)
            }
        }
        guard token == playToken else { throw CancellationError() }
        let rate = outputSampleRate()
        if rate > 0, abs(rate - graphSampleRate) > 0.5 { try rebuildGraph(rate: rate) }
    }

    private func restoreOutputRate() {
        guard let outputRate, !outputRate.changedDevices.isEmpty else { return }
        engine.stop()
        outputRate.restoreAll()
    }

    /// At the end of the queue (or after a failure), unless the owner starts something else
    /// first: no point switching there and back.
    private func restoreOutputRateUnlessReplaced() {
        let token = playToken
        Task { @MainActor in
            guard token == self.playToken, self.status != .playing, self.status != .loading else { return }
            self.restoreOutputRate()
        }
    }

    private func sampleRateSettingChanged() {
        guard let outputRate else { return }
        if matchesSampleRate {
            // From the next track that starts: a follower that needs another rate comes off.
            if slots.count > 1, needsOutputSwitch(rate: slots[1].sampleRate) { removeFollower() }
            scheduleUpcomingIfPossible()
            stateChanged()
            return
        }
        guard !outputRate.changedDevices.isEmpty else {
            scheduleUpcomingIfPossible()
            stateChanged()
            return
        }
        if activeRoute == .native, status == .playing || status == .paused, !slots.isEmpty {
            let at = position
            let playing = status == .playing
            restoreOutputRate()
            restart(at: at, playing: playing)
        } else if status != .loading {
            restoreOutputRate()
        }
    }

    /// The output device changed (route, rate): the engine stopped itself. Restart it and put
    /// the track back where it was.
    private func handleConfigurationChange() {
        outputRate?.restoreInactive()
        let rate = outputSampleRate()
        // Our own rate switch announces itself too.
        if engine.isRunning, abs(rate - graphSampleRate) < 0.5 { return }
        // A track that is loading builds the graph itself.
        guard status != .loading, activeRoute == .native, let slot = slots.first,
              status == .playing || status == .paused else { return }
        let playing = status == .playing
        let at = position
        do {
            if rate > 0, abs(rate - graphSampleRate) >= 0.5 { try rebuildGraph(rate: rate) }
        } catch {
            fail(slot.request, error)
            return
        }
        needsReschedule = false
        reschedule(at: at, playing: playing, keepFades: true)
    }

    // MARK: Plumbing

    private func startEngineIfNeeded() throws {
        guard !engine.isRunning else { return }
        limiterSwitch?.link.clear()
        engine.prepare()
        try engine.start()
    }

    private func applyVolume() {
        engine.mainMixerNode.outputVolume = isMuted ? 0 : volume
        if let request = current { engineDeck?.volume = engineVolume(for: request) }
    }

    private func applyEqualizer() {
        for (index, band) in eq.bands.enumerated() {
            band.filterType = .parametric
            band.frequency = Float(EqualizerSettings.frequencies[index])
            band.bandwidth = 1
            band.gain = Float(equalizer.gains[index])
            band.bypass = isComparingEqualizer
        }
        eq.globalGain = Float(equalizer.headroomPreampDB)
        eq.bypass = !equalizer.isAudible
        stateChanged()
    }

    private func fail(_ request: MusicTrackRequest, _ error: Error) {
        let message = String(describing: error)
        status = .failed(message)
        stateChanged()
        restoreOutputRateUnlessReplaced()
        onEvent?(.failed(request.track, message))
    }

    private func measureFirstAudio(since began: ContinuousClock.Instant) {
        firstAudioLatency = nil
        guard activeRoute == .native, status == .playing, let slot = slots.first else { return }
        let deck = slot.deck
        firstAudioTask = Task { @MainActor [weak self] in
            for _ in 0..<600 {
                // The nodes are only valid while the engine that owns them is.
                guard let self, !Task.isCancelled else { return }
                if self.decks[deck].player.lastRenderTime != nil {
                    self.firstAudioLatency = ContinuousClock.now - began
                    return
                }
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
    }

    private static func log(_ message: @autoclosure () -> String) {
        #if DEBUG
        print(message())
        #endif
    }

    private static func format(_ seconds: Double) -> String { String(format: "%.2f", seconds) }

    // MARK: Offline rendering (tests, Lab)

    /// Renders the next `frames` (at most 4096) of the graph (offline mode only), then applies
    /// whatever that audio reached, so the engine plays through as it is pulled. Empty while
    /// the graph is being rebuilt.
    public func renderOffline(frames: AVAudioFrameCount) throws -> AVAudioPCMBuffer {
        let buffer = try pull(frames: frames)
        advanceState()
        retryIfNeeded()
        return buffer
    }

    private func pull(frames: AVAudioFrameCount) throws -> AVAudioPCMBuffer {
        guard case .offline = mode else { throw MusicEngineError.cannotOpen("not an offline engine") }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: frames) else {
            throw MusicEngineError.cannotOpen("buffer")
        }
        guard engine.isRunning else { return buffer }
        let status = try engine.renderOffline(frames, to: buffer)
        if status == .error { throw MusicEngineError.cannotOpen("render failed") }
        for deck in decks { deck.awaitsRenderSince = nil }
        return buffer
    }

    /// Renders any number of frames while the engine reacts to nothing, as when the main thread
    /// is busy: for tests of what the audio does on its own.
    func renderUnattended(frames: Int) throws -> (left: [Float], right: [Float]) {
        var left: [Float] = [], right: [Float] = []
        while left.count < frames {
            let buffer = try pull(frames: AVAudioFrameCount(min(4_096, frames - left.count)))
            guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
            left += UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength))
            right += UnsafeBufferPointer(start: data[1], count: Int(buffer.frameLength))
        }
        return (left, right)
    }

    public var offlineSampleRate: Double { graphSampleRate }

    /// How many frames the output runs behind the decks (the limiter's look-ahead).
    public var outputLatencyFrames: Int { limiterSwitch?.link.delay.load(ordering: .relaxed) ?? 0 }
}

/// Carries the main-actor spectrum handler into the tap's block, which only hops back to the
/// main actor to call it.
private struct UncheckedSendable<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
