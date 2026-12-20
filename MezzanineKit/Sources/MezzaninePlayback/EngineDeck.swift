import Foundation
import Combine
import AetherEngine
import MezzanineKit

/// The music engine's second deck: an AetherEngine instance of its own (never
/// `MezzaninePlayer.shared`, which belongs to films) that streams a file from the server.
///
/// It plays what the native deck decodes badly or not at all: WMA (will not open), E-AC-3 / 5.1,
/// anything `AVAudioFile` refuses, and a first track whose download is not ready in time (Vorbis
/// included: the native deck plays it from a decoded copy, `DecodedCopy`). Joins to and from this deck are not
/// gapless (the engine loads one source at a time).
///
/// It never touches system Now Playing: `ownsAudioNowPlaying` stays false, so the engine plans
/// no publisher for audio and registers no remote commands; `NowPlayingPublisher` owns the card.
@MainActor
final class EngineDeck {
    private let engine: AetherEngine
    private var bag = Set<AnyCancellable>()
    private var loadGeneration = 0
    /// True while a loaded source may still end or fail by itself. The engine's state is
    /// delivered a hop later, so an answer from an earlier source must not end this one.
    private var isArmed = false

    private(set) var status: MusicStatus = .idle
    private(set) var duration: TimeInterval = 0
    /// Called once when the loaded source plays to its end, or fails after loading (a failure
    /// to load is thrown by `load`).
    var onEnded: (@MainActor (_ failure: String?) -> Void)?

    init() throws {
        engine = try AetherEngine()
        engine.ownsAudioNowPlaying = false
        engine.ownsVideoNowPlayingSession = false
        engine.ownsVideoNowPlayingCommands = false
        engine.ownsSoftwareNowPlaying = false
        bind()
    }

    var position: TimeInterval { engine.clock.currentTime }

    /// Volume 0…1 (the engine's own volume, with leveling gain folded in and capped at 1).
    var volume: Float {
        get { engine.volume }
        set { engine.volume = newValue }
    }

    func load(url: URL, headers: [String: String], startAt: TimeInterval, autoplay: Bool, volume: Float) async throws {
        loadGeneration += 1
        let generation = loadGeneration
        isArmed = false
        status = .loading
        var options = LoadOptions(httpHeaders: headers)
        options.audioOnly = true
        options.autoplay = autoplay
        engine.volume = volume
        do {
            try await engine.load(url: url, startPosition: startAt > 0 ? startAt : nil, options: options)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if generation == loadGeneration { status = .failed(String(describing: error)) }
            throw error
        }
        guard generation == loadGeneration else { throw CancellationError() }
        duration = engine.duration
        isArmed = true
        // A very short source can be over before `load` returns.
        let state = engine.state
        Task { @MainActor [weak self] in self?.report(state, generation: generation) }
    }

    func play() { engine.play() }
    func pause() { engine.pause() }

    func seek(to seconds: TimeInterval) async {
        await engine.seek(to: max(0, seconds), exact: true)
    }

    func stop() {
        loadGeneration += 1
        isArmed = false
        engine.stop()
        status = .idle
        duration = 0
    }

    private func bind() {
        engine.$state.receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self else { return }
            switch state {
            case .idle: self.status = .idle
            case .loading, .seeking: self.status = .loading
            case .playing: self.status = .playing
            case .paused: self.status = .paused
            case .ended: self.status = .ended
            case .error(let message): self.status = .failed(message)
            }
            self.report(state, generation: self.loadGeneration)
        }.store(in: &bag)
        engine.$duration.receive(on: DispatchQueue.main).sink { [weak self] in self?.duration = $0 }.store(in: &bag)
    }

    private func report(_ state: PlaybackState, generation: Int) {
        // Only what the engine still says about the source loaded now.
        guard isArmed, generation == loadGeneration, engine.state == state else { return }
        switch state {
        case .ended:
            isArmed = false
            onEnded?(nil)
        case .error(let message):
            isArmed = false
            onEnded?(message)
        default:
            break
        }
    }
}
