import Foundation
import Observation

/// Coordinates who owns system Now Playing and media keys (`none | film | music`).
///
/// - When a video starts, music pauses and releases Now Playing / remote commands.
/// - When the video closes, `MusicSoundSettings.afterVideo` decides: by default clips and
///   trailers (< 10 min) resume music, films and episodes leave it paused with
///   `pausedMusicForTitle` so the user can resume with ⌥Space.
/// - When music starts, any active video pauses.
@MainActor
@Observable
final class MediaFocus {
    enum Owner: Equatable {
        case none
        case film
        case music
    }

    private(set) var owner: Owner = .none
    /// Set when a film or episode (>= 10 min) paused music and closed, so UI can offer "Paused for <title>".
    private(set) var pausedMusicForTitle: String?

    @ObservationIgnored private var musicWasPlayingBeforeVideo = false
    @ObservationIgnored private var pausedVideoDuration: TimeInterval = 0
    @ObservationIgnored private var pausedVideoTitle: String?

    @ObservationIgnored weak var music: MusicSession?
    @ObservationIgnored weak var playback: PlaybackCoordinator?
    @ObservationIgnored weak var sound: MusicSoundSettings?

    func videoWillStart(title: String, duration: TimeInterval) {
        // Another video in the same sitting (Up Next, a film after its trailer) keeps what the
        // first one interrupted.
        let followsAVideo = owner == .film
        owner = .film
        pausedMusicForTitle = nil
        if let music, music.isPlayingOrStarting {
            musicWasPlayingBeforeVideo = true
            pausedVideoDuration = duration
            pausedVideoTitle = title
        } else if followsAVideo, musicWasPlayingBeforeVideo {
            // The longest of them decides.
            pausedVideoDuration = max(pausedVideoDuration, duration)
            pausedVideoTitle = title
        } else {
            musicWasPlayingBeforeVideo = false
            pausedVideoDuration = 0
            pausedVideoTitle = nil
        }
        // Pauses what plays, and gives up Now Playing and a switched output rate.
        music?.pauseForVideo()
    }

    func videoDidClose() {
        guard owner == .film else { return }
        if musicWasPlayingBeforeVideo {
            musicWasPlayingBeforeVideo = false
            let resumes = (sound?.afterVideo ?? .resumeShortVideos).resumes(afterVideoLasting: pausedVideoDuration)
            let title = pausedVideoTitle
            pausedVideoDuration = 0
            pausedVideoTitle = nil
            if resumes {
                pausedMusicForTitle = nil
                owner = .music
                music?.resumeFromMediaFocus()
            } else {
                pausedMusicForTitle = title
                owner = (music?.isActive == true) ? .music : .none
                music?.reactivateNowPlaying()
            }
        } else {
            owner = (music?.isActive == true) ? .music : .none
            music?.reactivateNowPlaying()
        }
    }

    func musicWillStart() {
        pausedMusicForTitle = nil
        musicWasPlayingBeforeVideo = false
        pausedVideoDuration = 0
        pausedVideoTitle = nil
        if owner == .film || playback?.isVideoActive == true {
            playback?.pauseForMusic()
        }
        owner = .music
    }

    func musicDidStop() {
        if owner == .music {
            owner = (playback?.isVideoActive == true) ? .film : .none
        }
    }
}
