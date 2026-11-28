import SwiftUI
import MezzanineKit

/// The menu-bar mini player (window style): the song, a progress line, previous / play / next,
/// the sleep timer when one runs, and Open Now Playing. Shown while music is queued and
/// Settings ▸ Music ▸ Show in menu bar is on (it is by default). Hueless: no lilac.
struct MusicMenuBar: View {
    static let settingKey = "musicMenuBar"

    @Environment(MusicSession.self) private var music
    @Environment(MusicActions.self) private var actions
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let track = music.queue.current {
                HStack(spacing: 12) {
                    MusicArt(path: track.thumb, pixelWidth: 112, radius: 6).frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(MusicFormat.songTitle(track.title)).font(.system(.body, weight: .semibold)).lineLimit(1)
                        Text([track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                progress
                transport
                if let sleep = music.sleepLabel {
                    Label("Sleep: \(sleep)", systemImage: "moon").font(.callout).foregroundStyle(.secondary)
                }
            } else {
                Text("Nothing playing").foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("Open Now Playing") {
                    openWindow(id: "main")
                    NSApp.activate()
                    actions.setRoom(true)
                    dismiss()
                }
                .disabled(music.queue.current == nil)
                Spacer()
                MusicSleepMenu(music: music).fixedSize()
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var progress: some View {
        VStack(spacing: 4) {
            ProgressView(value: music.duration > 0 ? min(1, music.position / music.duration) : 0)
                .progressViewStyle(.linear)
                .tint(.primary)
                .accessibilityLabel("Position")
                .accessibilityValue("\(MusicFormat.spoken(seconds: music.position)) of \(MusicFormat.spoken(seconds: music.duration))")
            HStack {
                Text(Format.clock(music.position))
                Spacer()
                Text("−" + Format.clock(max(0, music.duration - music.position)))
            }
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
    }

    private var transport: some View {
        HStack(spacing: 22) {
            Spacer()
            Button { music.previous() } label: { Image(systemName: "backward.fill").frame(width: 28, height: 28) }
                .accessibilityLabel("Previous Track")
            Button { music.togglePlayPause() } label: {
                Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(.primary))
                    .contentShape(Circle())
            }
            .accessibilityLabel(music.isPlaying ? "Pause" : "Play")
            Button { music.next() } label: { Image(systemName: "forward.fill").frame(width: 28, height: 28) }
                .disabled(music.queue.peekNext == nil)
                .accessibilityLabel("Next Track")
            Spacer()
        }
        .buttonStyle(.plain)
        .font(.system(size: 15))
    }
}
