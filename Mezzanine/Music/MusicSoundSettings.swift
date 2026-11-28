import Foundation
import Observation
import MezzanineKit

/// How music sounds: leveling, crossfade and what happens after a video, for every output;
/// the equalizer and "Match source sample rate" per output device (as `SoundSettings` keeps
/// the film sound). Changes are saved and apply at once through `onChange` (`MusicSession`
/// hands them to the engine).
///
/// It also answers what a settings page needs to know about the current output, and whether
/// what is playing reaches it bit-perfect.
@MainActor
@Observable
final class MusicSoundSettings {
    /// What music does when a video that interrupted it is closed.
    enum AfterVideo: String, Codable, CaseIterable, Identifiable {
        /// Resumes after a trailer, extra or clip under 10 minutes; stays paused after a film
        /// or an episode.
        case resumeShortVideos
        case alwaysResume
        case stayPaused

        var id: String { rawValue }

        var label: String {
            switch self {
            case .resumeShortVideos: "Resume after videos under 10 minutes"
            case .alwaysResume: "Always resume"
            case .stayPaused: "Stay paused"
            }
        }

        /// Whether music resumes after a video of `duration` seconds (0: unknown).
        func resumes(afterVideoLasting duration: TimeInterval) -> Bool {
            switch self {
            case .resumeShortVideos: duration > 0 && duration < 600
            case .alwaysResume: true
            case .stayPaused: false
            }
        }
    }

    /// What belongs to one output device.
    struct OutputSetup: Codable, Equatable {
        var equalizer = EqualizerSettings()
        var matchSampleRate = false
    }

    /// What the session knows about the playing song, for `bitPerfect`.
    struct PlayingSong: Equatable {
        var volume: Float = 1
        var isMuted = false
        /// Hz, from the library; nil when nothing plays or it isn't known.
        var sampleRate: Int?
        var isStreamingPath = false
    }

    /// The crossfade lengths offered, seconds.
    static let crossfadeLengths: ClosedRange<Double> = 2...12
    static let defaultCrossfadeLength: Double = 6

    private struct Stored: Codable, Equatable {
        var loudnessMode = LoudnessMode.auto
        var crossfadeOn = false
        var crossfadeLength = MusicSoundSettings.defaultCrossfadeLength
        var afterVideo = AfterVideo.resumeShortVideos
        var outputs: [String: OutputSetup] = [:]

        init() {}

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            // A value from a newer or older build falls back to its default, never all of them.
            loudnessMode = (try? values.decode(LoudnessMode.self, forKey: .loudnessMode)) ?? .auto
            crossfadeOn = (try? values.decode(Bool.self, forKey: .crossfadeOn)) ?? false
            crossfadeLength = MusicSoundSettings.clamped(
                (try? values.decode(Double.self, forKey: .crossfadeLength)) ?? MusicSoundSettings.defaultCrossfadeLength)
            afterVideo = (try? values.decode(AfterVideo.self, forKey: .afterVideo)) ?? .resumeShortVideos
            outputs = (try? values.decode([String: OutputSetup].self, forKey: .outputs)) ?? [:]
        }
    }

    let route: AudioRouteMonitor
    private var stored: Stored
    /// Hold to compare: the equalizer's bands are bypassed while this is true. Not saved.
    var isComparing = false {
        didSet { if isComparing != oldValue { onChange?() } }
    }
    /// Reported by `MusicSession`.
    private(set) var playingSong = PlayingSong()
    /// Called after any change that affects playback, including a change of output.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?
    #if DEBUG
    /// `-MusicCrossfade <seconds>` and `-MusicEQ <preset>`: for this run only, never saved.
    private var debugCrossfade: CrossfadeSetting?
    private var debugEqualizer: EqualizerSettings?
    #endif

    private static let storeKey = "musicSound.v1"
    @ObservationIgnored private let defaults: UserDefaults

    init(route: AudioRouteMonitor, defaults: UserDefaults = .standard) {
        self.route = route
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storeKey), let saved = try? JSONDecoder().decode(Stored.self, from: data) {
            stored = saved
        } else {
            stored = Stored()
        }
        #if DEBUG
        let seconds = defaults.double(forKey: "MusicCrossfade")
        if seconds > 0 { debugCrossfade = .seconds(min(12, max(1, seconds))) }
        if let name = defaults.string(forKey: "MusicEQ"),
           let preset = EqualizerSettings.Preset.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(name) == .orderedSame }) {
            var equalizer = EqualizerSettings(isEnabled: true)
            equalizer.apply(preset)
            debugEqualizer = equalizer
        }
        #endif
        observeRoute()
    }

    // MARK: Every output

    var loudnessMode: LoudnessMode {
        get { stored.loudnessMode }
        set { update { $0.loudnessMode = newValue } }
    }

    /// Off, or on at a length in `crossfadeLengths`; the length is remembered while it is off.
    var crossfade: CrossfadeSetting {
        get {
            #if DEBUG
            if let debugCrossfade { return debugCrossfade }
            #endif
            return stored.crossfadeOn ? .seconds(stored.crossfadeLength) : .off
        }
        set {
            #if DEBUG
            debugCrossfade = nil
            #endif
            update {
                $0.crossfadeOn = newValue.length != nil
                if let length = newValue.length { $0.crossfadeLength = Self.clamped(length) }
            }
        }
    }

    var isCrossfadeOn: Bool {
        get { crossfade.length != nil }
        set { crossfade = newValue ? .seconds(stored.crossfadeLength) : .off }
    }

    /// The length a crossfade has, or will have when switched on.
    var crossfadeLength: Double {
        get { crossfade.length ?? stored.crossfadeLength }
        set {
            if isCrossfadeOn {
                crossfade = .seconds(newValue)
            } else {
                update { $0.crossfadeLength = Self.clamped(newValue) }
            }
        }
    }

    var afterVideo: AfterVideo {
        get { stored.afterVideo }
        set { update { $0.afterVideo = newValue } }
    }

    // MARK: The current output

    /// The current output's setup; the defaults while there is no output.
    private var output: OutputSetup {
        route.device.flatMap { stored.outputs[$0.profileKey] } ?? OutputSetup()
    }

    var equalizer: EqualizerSettings {
        get {
            #if DEBUG
            if let debugEqualizer { return debugEqualizer }
            #endif
            return output.equalizer
        }
        set {
            #if DEBUG
            debugEqualizer = nil
            #endif
            updateOutput { $0.equalizer = newValue }
            endComparingIfOff()
        }
    }

    func setEqualizerEnabled(_ on: Bool) { equalizer.isEnabled = on }
    /// −12…12 dB on one of `EqualizerSettings.frequencies`.
    func setBandGain(_ db: Double, band: Int) { isComparing = false; equalizer.setGain(db, band: band) }
    func setPreamp(_ db: Double) { equalizer.setPreamp(db) }
    /// Sets the preset's bands (pre-amp 0) and switches the equalizer on.
    func applyPreset(_ preset: EqualizerSettings.Preset) {
        isComparing = false
        var next = equalizer
        next.apply(preset)
        next.isEnabled = true
        equalizer = next
    }
    func resetEqualizer() { applyPreset(.flat) }

    /// "Match source sample rate" on the current output.
    var matchSampleRate: Bool {
        get { output.matchSampleRate }
        set { updateOutput { $0.matchSampleRate = newValue } }
    }

    var hasOutput: Bool { route.device != nil }
    var deviceName: String { route.device?.name ?? "No output" }
    /// The nominal rates the output offers (a single rate is a range with equal bounds).
    var availableRates: [ClosedRange<Double>] { route.rates.available }
    /// The output offers more than one rate, so matching has something to do.
    var supportsRateSwitching: Bool {
        availableRates.count > 1 || availableRates.contains { $0.upperBound > $0.lowerBound }
    }
    /// The one rate of an output that can't switch.
    var fixedRate: Double? {
        supportsRateSwitching ? nil : availableRates.first?.lowerBound ?? route.rates.current
    }
    /// The rate the output runs at now.
    var deviceRate: Double? { route.rates.current }

    // MARK: What is playing

    /// The current song plays on the streaming path: the equalizer and crossfade don't apply.
    var streamingPathActive: Bool { playingSong.isStreamingPath }

    /// Whether the song reaches the output unchanged, and if not, every reason.
    var bitPerfect: BitPerfectStatus {
        BitPerfectStatus.evaluate(leveling: loudnessMode, equalizer: equalizer, crossfade: crossfade,
                                  volume: playingSong.volume, isMuted: playingSong.isMuted,
                                  trackRate: playingSong.sampleRate, deviceRate: deviceRate,
                                  isStreamingPath: playingSong.isStreamingPath)
    }

    func report(_ song: PlayingSong) {
        if song != playingSong { playingSong = song }
    }

    // MARK: Private

    nonisolated private static func clamped(_ length: Double) -> Double {
        guard length.isFinite else { return 6 }
        return min(12, max(2, length))
    }

    /// Comparing means nothing without the equalizer: switched off with it, or by moving to an
    /// output where it is off.
    private func endComparingIfOff() {
        if isComparing, !(hasOutput && equalizer.isEnabled) { isComparing = false }
    }

    private func updateOutput(_ change: (inout OutputSetup) -> Void) {
        guard let device = route.device else { return }
        var setup = output
        change(&setup)
        update { $0.outputs[device.profileKey] = setup }
    }

    private func update(_ change: (inout Stored) -> Void) {
        var next = stored
        change(&next)
        if next != stored {
            stored = next
            if let data = try? JSONEncoder().encode(next) { defaults.set(data, forKey: Self.storeKey) }
        }
        onChange?()
    }

    private func observeRoute() {
        withObservationTracking {
            _ = route.device
            _ = route.rates
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.endComparingIfOff()
                self?.onChange?()
                self?.observeRoute()
            }
        }
    }
}
