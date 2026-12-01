import AVFoundation
import Foundation
import Observation
import MezzanineKit

/// Plays 30-second previews (Deezer clips Aurral hands out) for Discover. Music pauses while a
/// preview plays and resumes after it, so two sounds never overlap. Previews never report plays.
@MainActor @Observable
final class PreviewPlayer {
    private(set) var current: PreviewTrack?
    /// 0…1 through the clip.
    private(set) var progress: Double = 0
    private(set) var isLoading = false

    @ObservationIgnored weak var music: MusicSession?
    /// Turns an Aurral preview path into the clip's address (Aurral answers with a redirect to Deezer).
    @ObservationIgnored var resolve: ((URL) async -> URL?)?
    @ObservationIgnored private var starting: Task<Void, Never>?
    /// Set when a clip couldn't be had; the row says so.
    private(set) var failed: String?
    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var resumeMusicAfter = false

    func isPlaying(_ track: PreviewTrack) -> Bool { current?.id == track.id }

    /// Plays the clip, or stops it when it's the one playing.
    func toggle(_ track: PreviewTrack) {
        if isPlaying(track) { stop() } else { play(track) }
    }

    func play(_ track: PreviewTrack) {
        guard let given = track.preview else { return }
        stopPlayer()
        starting?.cancel()
        if let music, music.isPlayingOrStarting {
            resumeMusicAfter = true
            music.pause()
        }
        current = track
        progress = 0
        isLoading = true
        failed = nil
        starting = Task {
            let url = given.host() != nil ? given : await resolve?(given)
            guard !Task.isCancelled, current?.id == track.id else { return }
            guard let url else {
                failed = "No preview for “\(track.title)”"
                stop()
                return
            }
            start(url, track)
        }
    }

    private func start(_ url: URL, _ track: PreviewTrack) {
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.volume = 0.9
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "PreviewMuted") { player.volume = 0 }
        #endif
        self.player = player
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, let duration = self.player?.currentItem?.duration.seconds, duration.isFinite, duration > 0 else { return }
                self.isLoading = false
                self.progress = min(1, time.seconds / duration)
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        player.play()
        #if DEBUG
        print("PREVIEW play \(track.artist) — \(track.title)")
        #endif
    }

    /// Stops the clip and gives the music back.
    func stop() {
        starting?.cancel()
        starting = nil
        stopPlayer()
        current = nil
        progress = 0
        isLoading = false
        if resumeMusicAfter {
            resumeMusicAfter = false
            music?.resume()
        }
    }

    /// The music was started by hand while a clip played: the clip ends without resuming anything.
    func yieldToMusic() {
        resumeMusicAfter = false
        stop()
    }

    private func stopPlayer() {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        player?.pause()
        player = nil
    }
}
