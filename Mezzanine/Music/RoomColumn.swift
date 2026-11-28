import SwiftUI
import AVKit
import MezzanineKit

/// The room's side column: the song, its transport and the next two songs, or with a panel open a
/// compact header over Lyrics, Up Next or History. The floor row switches panels.
struct RoomColumn: View {
    let track: QueuedTrack
    let data: RoomData
    let compactHeight: Bool
    @Environment(MusicSession.self) private var music

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let panel = music.roomPanel {
                RoomHeader(track: track)
                RoomTransport(compact: true).padding(.top, 14)
                Group {
                    switch panel {
                    case .lyrics: LyricsPanel(data: data)
                    case .upNext: UpNextPanel()
                    case .history: HistoryPanel()
                    }
                }
                .padding(.top, 20)
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                RoomTitle(track: track)
                RoomTransport(compact: false).padding(.top, 44)
                if !compactHeight { NextTwo().padding(.top, 48) }
                Spacer(minLength: 16)
            }
            RoomFloor().padding(.top, 16)
        }
    }
}

// MARK: - Song

private struct RoomTitle: View {
    let track: QueuedTrack
    @Environment(MusicSession.self) private var music
    @Environment(MusicActions.self) private var actions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let context = music.queue.context, !context.title.isEmpty {
                Text("Playing from \(context.title)")
                    .font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkSecondary).lineLimit(1)
            }
            Text(MusicFormat.songTitle(track.title))
                .font(.system(size: 34, weight: .bold)).tracking(-0.3)
                .foregroundStyle(Theme.ink).lineLimit(2)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
            RoomLinks(track: track).font(.system(.title3)).padding(.top, 8)
            Rectangle().fill(Theme.rule).frame(width: 48, height: 1).padding(.top, 16)
            Text(caption).font(Theme.Typeface.caption).foregroundStyle(Theme.inkSecondary).padding(.top, 10)
        }
    }

    private var caption: String {
        let total = music.queue.history.count + 1 + music.queue.upNext.count
        let position = total > 1 ? "\(music.queue.history.count + 1) of \(total)" : nil
        return [position, track.quality?.caption].compactMap { $0 }.joined(separator: " · ")
    }
}

/// "Artist · Album", each a link to its page (the room steps aside).
private struct RoomLinks: View {
    let track: QueuedTrack
    @Environment(MusicActions.self) private var actions

    var body: some View {
        HStack(spacing: 0) {
            link(track.artist, enabled: track.artistKey != nil) { actions.goToPlayingArtist() }
                .accessibilityHint("Opens the artist")
            if !track.artist.isEmpty, !track.album.isEmpty { Text(" · ").foregroundStyle(Theme.inkSecondary) }
            link(track.album, enabled: track.albumKey != nil) { actions.goToPlayingAlbum() }
                .accessibilityHint("Opens the album")
        }
        .lineLimit(1)
    }

    @ViewBuilder
    private func link(_ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        if !title.isEmpty {
            Button(action: action) { Text(title).foregroundStyle(Theme.inkSecondary) }
                .buttonStyle(RoomLinkStyle())
                .disabled(!enabled)
        }
    }
}

private struct RoomLinkStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .underline(hovering)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onHover { hovering = $0 }
    }
}

/// With a panel open: the song in one line and who it's by.
private struct RoomHeader: View {
    let track: QueuedTrack

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(MusicFormat.songTitle(track.title))
                .font(Theme.Typeface.shelfTitle).foregroundStyle(Theme.ink).lineLimit(1)
            RoomLinks(track: track).font(Theme.Typeface.cardMeta)
        }
    }
}

// MARK: - Transport

struct RoomTransport: View {
    let compact: Bool
    @Environment(MusicSession.self) private var music
    @State private var scrub: Double?

    private func key(_ action: MusicKey) -> String { MusicShortcuts.shared.display(action) }
    private var shown: Double { scrub.map { $0 * music.duration } ?? music.position }
    private var fraction: Double { music.duration > 0 ? min(1, max(0, shown / music.duration)) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            scrubLine
            HStack {
                Text(Format.clock(shown))
                Spacer()
                Text("−" + Format.clock(max(0, music.duration - shown)))
            }
            .font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkSecondary)
            .padding(.top, 8)
            .accessibilityHidden(true)
            buttons.padding(.top, compact ? 10 : 22)
            if !compact { volume.padding(.top, 22) }
        }
    }

    private var scrubLine: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.ink.opacity(0.2)).frame(height: 3)
                Capsule().fill(Theme.ink).frame(width: geo.size.width * fraction, height: 3)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { scrub = min(1, max(0, $0.location.x / max(1, geo.size.width))) }
                .onEnded { _ in
                    guard let target = scrub else { return }
                    Task {
                        await music.seek(to: target * music.duration)
                        scrub = nil
                    }
                })
        }
        .frame(height: 20)
        .padding(.vertical, -8.5)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(MusicFormat.spoken(seconds: music.position)) of \(MusicFormat.spoken(seconds: music.duration))")
        .accessibilityAdjustableAction { music.skip(by: $0 == .increment ? 10 : -10) }
    }

    private var buttons: some View {
        HStack(spacing: compact ? 22 : 30) {
            toggleButton("shuffle", on: music.queue.isShuffled, label: "Shuffle", help: "Shuffle (S or \(key(.shuffle)))") {
                music.setShuffle(!music.queue.isShuffled)
            }
            plainButton("backward.fill", label: "Previous Track", help: "Previous (\(key(.previousTrack)))") { music.previous() }
            Button { music.togglePlayPause() } label: {
                let size: CGFloat = compact ? 34 : 52
                Group {
                    if music.status == .loading {
                        ProgressView().controlSize(.small).tint(Theme.graphite)
                    } else {
                        Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: compact ? 13 : 19, weight: .bold))
                    }
                }
                .foregroundStyle(Theme.graphite)
                .frame(width: size, height: size)
                .background(Circle().fill(Theme.ink))
                .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("\(music.isPlaying ? "Pause" : "Play") (Space or \(key(.playPause)))")
            .accessibilityLabel(music.isPlaying ? "Pause" : "Play")
            plainButton("forward.fill", label: "Next Track", help: "Next (\(key(.nextTrack)))") { music.next() }
                .disabled(music.queue.peekNext == nil)
            toggleButton(music.queue.repeatMode == .one ? "repeat.1" : "repeat", on: music.queue.repeatMode != .off,
                         label: "Repeat", value: music.queue.repeatMode.rawValue.capitalized,
                         help: "Repeat (R or \(key(.repeatMode)))") { music.cycleRepeat() }
        }
        .font(.system(size: compact ? 15 : 19))
        .foregroundStyle(Theme.ink)
    }

    private func plainButton(_ symbol: String, label: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 30, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
    }

    /// Shuffle and Repeat: ink with a dot under it when on, secondary when off; never lilac.
    private func toggleButton(_ symbol: String, on: Bool, label: String, value: String? = nil, help: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(on ? Theme.ink : Theme.inkSecondary)
                .frame(width: 30, height: 30)
                .overlay(alignment: .bottom) {
                    if on { Circle().fill(Theme.ink).frame(width: 4, height: 4).offset(y: 4) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .font(.system(size: compact ? 13 : 15, weight: .semibold))
        .help(help)
        .accessibilityLabel(label)
        .accessibilityValue(value ?? (on ? "On" : "Off"))
    }

    private var volume: some View {
        HStack(spacing: 10) {
            Image(systemName: music.volume == 0 ? "speaker.fill" : "speaker.wave.2.fill")
                .foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
            Slider(value: Binding(get: { Double(music.volume) }, set: { music.volume = Float($0) }), in: 0...1)
                .controlSize(.small)
                .tint(Theme.ink)
                .frame(width: 160)
                .accessibilityLabel("Volume")
                .help("Volume (↑ ↓, \(key(.volumeUp)) \(key(.volumeDown)))")
        }
    }
}

// MARK: - Next two

private struct NextTwo: View {
    @Environment(MusicSession.self) private var music

    var body: some View {
        let next = music.queue.upNext
        VStack(alignment: .leading, spacing: 12) {
            Text("Up Next").font(.system(.callout, weight: .semibold)).foregroundStyle(Theme.inkSecondary)
            if next.isEmpty {
                Text("Nothing up next").font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkSecondary)
            } else {
                ForEach(next.prefix(2)) { track in
                    QueueRow(track: track, artSize: 36)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { music.playFromUpNext(track.id) }
                }
                if next.count > 2 {
                    Button("\(next.count - 2) more") { music.roomPanel = .upNext }
                        .buttonStyle(.plain)
                        .font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkSecondary)
                        .help("Show Up Next (Q)")
                }
            }
        }
    }
}

/// One song in Up Next or History: art, title, "Artist · 3:52".
struct QueueRow: View {
    let track: QueuedTrack
    var artSize: CGFloat = 36

    var body: some View {
        HStack(spacing: 12) {
            MusicArt(path: track.thumb, pixelWidth: 96, radius: 6).frame(width: artSize, height: artSize)
            VStack(alignment: .leading, spacing: 1) {
                Text(MusicFormat.songTitle(track.title))
                    .font(.system(.body, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Text([track.artist, Format.clock(track.duration)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([MusicFormat.songTitle(track.title), track.artist, MusicFormat.spoken(seconds: track.duration)]
            .filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

// MARK: - Floor

/// Lyrics, Up Next, History, Sleep and AirPlay as quiet text buttons; the open panel's is ink.
private struct RoomFloor: View {
    @Environment(MusicSession.self) private var music
    @Environment(MusicActions.self) private var actions

    var body: some View {
        HStack(spacing: 18) {
            ForEach(RoomPanel.allCases) { panel in
                let open = music.roomPanel == panel
                Button { actions.togglePanel(panel) } label: {
                    Label(panel.title, systemImage: panel.symbol)
                        .foregroundStyle(open ? Theme.ink : Theme.inkSecondary)
                }
                .buttonStyle(.plain)
                .help("\(open ? "Hide" : "Show") \(panel.title) (\(hint(panel)))")
                .accessibilityAddTraits(open ? .isSelected : [])
            }
            Menu {
                ForEach(MusicSleepWords.choices, id: \.self) { choice in
                    Toggle(MusicSleepWords.label(choice), isOn: Binding(get: { music.sleep.choice == choice },
                                                                       set: { _ in music.setSleep(choice) }))
                }
            } label: {
                Label(music.sleepLabel ?? "Sleep", systemImage: "moon")
                    .foregroundStyle(music.sleepLabel == nil ? Theme.inkSecondary : Theme.ink)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Sleep Timer")
            .accessibilityLabel("Sleep Timer")
            .accessibilityValue(music.sleepLabel ?? "Off")
            RoomAirPlay().frame(width: 22, height: 22).help("AirPlay").accessibilityLabel("AirPlay")
        }
        .font(Theme.Typeface.cardMeta)
        .labelStyle(RoomFloorLabel())
    }

    private func hint(_ panel: RoomPanel) -> String {
        switch panel {
        case .lyrics: "Y or \(MusicShortcuts.shared.display(.lyrics))"
        case .upNext: "Q or \(MusicShortcuts.shared.display(.upNext))"
        case .history: "H"
        }
    }
}

private struct RoomFloorLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
        .contentShape(Rectangle())
    }
}

private struct RoomAirPlay: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.isRoutePickerButtonBordered = false
        return view
    }

    func updateNSView(_ view: AVRoutePickerView, context: Context) {}
}
