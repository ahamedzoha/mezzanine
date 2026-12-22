import SwiftUI
import MezzanineKit

/// The Now Playing room, "Lit screen" (owner's pick, 2026-11-29; brief in
/// `.impeccable/surfaces/mezzanine-music-nowplayingroom-swift.md`). The cover is the lit screen in
/// a graphite room and the music is its bias light: spectrum bars in the cover's own colours
/// rise off its top and bottom edges. One lyric line runs under it like a subtitle. Beside it a
/// column carries the song, the transport and the next two songs, or a panel (Lyrics, Up Next,
/// History). Esc or ⌘L closes it.
struct NowPlayingRoom: View {
    @Environment(MusicSession.self) private var music
    @Environment(MusicActions.self) private var actions
    @Environment(SessionStore.self) private var session
    @Environment(LibraryStore.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var data = RoomData()
    @State private var spectrum = SpectrumState()
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { geo in
            let layout = RoomLayout(size: geo.size)
            ZStack(alignment: .topLeading) {
                RoomWash(palette: data.palette, center: layout.coverCenter, size: geo.size)
                if let track = music.queue.current {
                    stage(track, layout)
                    if music.roomPanel != .lyrics, layout.showsLyricLine { lyricLine(layout) }
                    RoomColumn(track: track, data: data, compactHeight: geo.size.height < 640)
                        .frame(width: layout.column, height: geo.size.height - layout.top - 40, alignment: .topLeading)
                        .offset(x: layout.columnX, y: layout.top)
                }
                topButtons.frame(width: geo.size.width)
            }
        }
        .ignoresSafeArea()
        .background(Theme.graphite)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(phases: .down) { press in handle(press) }
        .onAppear {
            focused = true
            music.setSpectrumHandler { [spectrum] levels in
                spectrum.target = levels
                #if DEBUG
                spectrum.trace(levels)
                #endif
            }
        }
        .onDisappear { music.setSpectrumHandler(nil) }
        .task(id: music.queue.current?.id) {
            await data.load(music.queue.current, session: session, library: library, music: music)
        }
        .onChange(of: music.queue.current == nil) { _, ended in if ended { actions.setRoom(false) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Now Playing")
        .accessibilityAddTraits(.isModal)
    }

    // MARK: Stage

    private func stage(_ track: QueuedTrack, _ layout: RoomLayout) -> some View {
        ZStack {
            SpectrumBars(state: spectrum, palette: data.palette, playing: music.isPlaying, still: reduceMotion)
                .frame(width: layout.cover, height: layout.cover + 2 * SpectrumBars.reach)
                .accessibilityHidden(true)
            MusicArt(path: track.thumb, pixelWidth: 1200, radius: Theme.Radius.poster)
                .frame(width: layout.cover, height: layout.cover)
                .shadow(color: .black.opacity(0.6), radius: 22, y: 22)
                .shadow(color: .black.opacity(0.4), radius: 5, y: 4)
                .accessibilityLabel("Album art, \(track.album)")
        }
        .frame(width: layout.cover, height: layout.cover + 2 * SpectrumBars.reach)
        .offset(x: layout.coverX, y: layout.top - SpectrumBars.reach)
    }

    /// The current lyric and the next one, like a subtitle under the screen.
    @ViewBuilder
    private func lyricLine(_ layout: RoomLayout) -> some View {
        if let lyrics = data.timedLyrics, let index = lyrics.lineIndex(at: music.position + 0.15),
           !lyrics.lines[index].text.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(lyrics.lines[index].text)
                    .font(.system(.title, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                if index + 1 < lyrics.lines.count, !lyrics.lines[index + 1].text.isEmpty {
                    Text(lyrics.lines[index + 1].text)
                        .font(.system(.title3, weight: .medium))
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
            .lineLimit(2)
            .frame(width: layout.cover, alignment: .leading)
            .offset(x: layout.coverX, y: layout.top + layout.cover + 60)
            .id(index)
            .transition(.opacity)
            .animation(reduceMotion ? nil : Theme.Motion.quick, value: index)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Lyric")
            .accessibilityValue(lyrics.lines[index].text)
        }
    }

    private var topButtons: some View {
        HStack {
            Button { actions.setRoom(false) } label: { RoomCircle(symbol: "chevron.down") }
                .buttonStyle(.plain)
                .help("Close Now Playing (Esc or \(MusicShortcuts.shared.display(.nowPlaying)))")
                .accessibilityLabel("Close Now Playing")
            Spacer()
            RoomMoreMenu()
        }
        .padding(.horizontal, Theme.Space.gutter)
        .padding(.top, 52)
    }

    // MARK: Keys

    /// Bare keys while the room has focus. Each also has a Controls menu item with a rebindable key.
    private func handle(_ press: KeyPress) -> KeyPress.Result {
        let mods = press.modifiers.subtracting([.numericPad, .function, .capsLock])
        if press.key == .escape, mods.isEmpty {
            if music.roomPanel != nil { music.roomPanel = nil } else { actions.setRoom(false) }
            return .handled
        }
        guard mods.isEmpty || mods == .shift else { return .ignored }
        switch press.key {
        case .space: music.togglePlayPause()
        case .leftArrow: music.skip(by: mods == .shift ? -60 : -10)
        case .rightArrow: music.skip(by: mods == .shift ? 60 : 10)
        case .upArrow: music.adjustVolume(by: 0.1)
        case .downArrow: music.adjustVolume(by: -0.1)
        default:
            switch press.characters.lowercased() {
            case "y": actions.togglePanel(.lyrics)
            case "q": actions.togglePanel(.upNext)
            case "h": actions.togglePanel(.history)
            case "n": mods == .shift ? music.previous() : music.next()
            case "s": music.setShuffle(!music.queue.isShuffled)
            case "r": music.cycleRepeat()
            default: return .ignored
            }
        }
        return .handled
    }
}

// MARK: - Layout

/// Where the room's two columns go for a window size (the brief's measurements).
struct RoomLayout {
    let size: CGSize
    var top: CGFloat { 96 }
    var isWide: Bool { size.width >= 1180 }
    var column: CGFloat { isWide ? 400 : 320 }
    var gap: CGFloat { isWide ? 100 : 56 }
    var cover: CGFloat {
        max(220, min(600, size.height - 300, size.width - 80 - column - gap))
    }
    private var groupX: CGFloat { max(Theme.Space.gutter, (size.width - cover - gap - column) / 2) }
    var coverX: CGFloat { groupX }
    var columnX: CGFloat { groupX + cover + gap }
    var coverCenter: CGPoint { CGPoint(x: coverX + cover / 2, y: top + cover / 2) }
    var showsLyricLine: Bool { size.width >= 900 && size.height - (top + cover + 60) >= 70 }
}

// MARK: - Wash

/// The room's light: graphite, with a bloom from the cover's centre in its own colours and a
/// floor that darkens the bottom. With no colours known it stays graphite.
private struct RoomWash: View {
    let palette: RoomPalette
    let center: CGPoint
    let size: CGSize

    var body: some View {
        ZStack {
            Theme.graphite
            if let lamps = palette.lamps {
                RadialGradient(stops: [.init(color: lamps.first.opacity(0.34), location: 0),
                                       .init(color: lamps.second.opacity(0.12), location: 0.45),
                                       .init(color: .clear, location: 1)],
                               center: UnitPoint(x: center.x / max(1, size.width), y: center.y / max(1, size.height)),
                               startRadius: 0, endRadius: max(size.width, size.height) * 0.62)
            }
            LinearGradient(stops: [.init(color: .clear, location: 0.55), .init(color: Theme.graphite.opacity(0.7), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .animation(Theme.Motion.light, value: palette)
        .accessibilityHidden(true)
    }
}

private struct RoomCircle: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.inkSecondary)
            .frame(width: 30, height: 30)
            .background(Circle().fill(Theme.graphite.opacity(0.45)))
            .contentShape(Circle())
    }
}

// MARK: - Spectrum

/// The bars' levels between frames. Not observed: the canvas pulls a frame at a time, so a
/// new block from the tap never re-renders the room.
@MainActor
final class SpectrumState {
    var target = [Float](repeating: 0, count: 32)
    private var smoother = SpectrumSmoother(bandCount: 32)
    private var last: Date?

    #if DEBUG
    private var lastTrace = Date.distantPast
    /// `-SpectrumTrace YES`: once a second, the loudest band and the mean (no audio content).
    func trace(_ levels: [Float]) {
        guard UserDefaults.standard.bool(forKey: "SpectrumTrace"), Date().timeIntervalSince(lastTrace) >= 1 else { return }
        lastTrace = Date()
        let mean = levels.reduce(0, +) / Float(max(1, levels.count))
        print(String(format: "SPECTRUM max=%.2f mean=%.2f", levels.max() ?? 0, mean)); fflush(stdout)
    }
    #endif

    func step(_ now: Date, playing: Bool) -> [Float] {
        let elapsed = last.map { min(0.1, now.timeIntervalSince($0)) } ?? 0
        last = now
        smoother.update(playing ? target : target.map { _ in 0 }, elapsed: elapsed)
        return smoother.levels
    }
}

/// Twenty bars along the cover's top edge rising up, twenty along its bottom edge hanging down;
/// each fades to clear at its tip. Under Reduce Motion they hold a low, still curve.
private struct SpectrumBars: View {
    static let reach: CGFloat = 46
    static let bars = 20

    let state: SpectrumState
    let palette: RoomPalette
    let playing: Bool
    let still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: still)) { timeline in
            Canvas { context, size in
                let levels = still ? Self.stillCurve : state.step(timeline.date, playing: playing)
                draw(levels, in: context, size: size)
            }
        }
    }

    private static let stillCurve: [Float] = (0..<32).map { 0.12 + 0.3 * (1 - Float($0) / 32) }

    private var topColor: Color { palette.lamps?.first ?? Theme.ink.opacity(0.5) }
    private var bottomColor: Color { palette.lamps?.second ?? Theme.ink.opacity(0.35) }

    private func draw(_ levels: [Float], in context: GraphicsContext, size: CGSize) {
        let inset: CGFloat = 10, gap: CGFloat = 6
        let width = (size.width - 2 * inset - gap * CGFloat(Self.bars - 1)) / CGFloat(Self.bars)
        guard width > 1 else { return }
        for i in 0..<Self.bars {
            let band = min(levels.count - 1, i * levels.count / Self.bars)
            let level = CGFloat(levels.isEmpty ? 0 : levels[band])
            let x = inset + CGFloat(i) * (width + gap)
            let up = Self.reach * level
            if up > 0.5 {
                let rect = CGRect(x: x, y: Self.reach - up, width: width, height: up)
                context.fill(Path(roundedRect: rect, cornerRadii: .init(topLeading: 3, topTrailing: 3)),
                             with: .linearGradient(Gradient(colors: [topColor.opacity(0), topColor.opacity(0.85)]),
                                                   startPoint: rect.origin, endPoint: CGPoint(x: rect.minX, y: rect.maxY)))
            }
            let down = Self.reach * level * 0.75
            if down > 0.5 {
                let rect = CGRect(x: x, y: size.height - Self.reach, width: width, height: down)
                context.fill(Path(roundedRect: rect, cornerRadii: .init(bottomLeading: 3, bottomTrailing: 3)),
                             with: .linearGradient(Gradient(colors: [bottomColor.opacity(0.8), bottomColor.opacity(0)]),
                                                   startPoint: rect.origin, endPoint: CGPoint(x: rect.minX, y: rect.maxY)))
            }
        }
    }
}

// MARK: - The ⋯ menu

private struct RoomMoreMenu: View {
    @Environment(MusicSession.self) private var music
    @Environment(MusicActions.self) private var actions
    @AppStorage(LyricsService.lookupsKey) private var lookups = true

    var body: some View {
        Menu {
            Button("Go to Album") { actions.goToPlayingAlbum() }
                .disabled(music.queue.current?.albumKey == nil)
            Button("Go to Artist") { actions.goToPlayingArtist() }
                .disabled(music.queue.current?.artistKey == nil)
            Divider()
            Menu("Rate Song") {
                ForEach((1...5).reversed(), id: \.self) { stars in
                    Button(stars == 1 ? "1 Star" : "\(stars) Stars") { music.rateCurrent(stars) }
                }
                Divider()
                Button("Clear Rating") { music.rateCurrent(0) }
            }
            MusicSleepMenu(music: music)
            Divider()
            Toggle("Look Up Lyrics Online", isOn: $lookups)
        } label: {
            RoomCircle(symbol: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
        .accessibilityLabel("More")
    }
}

/// Sleep Timer ▸ choices: here, in the Controls menu and in the menu-bar player.
struct MusicSleepMenu: View {
    /// Passed in, not read from the environment: menu-bar commands have none.
    let music: MusicSession

    var body: some View {
        Menu("Sleep Timer") {
            ForEach(MusicSleepWords.choices, id: \.self) { choice in
                Toggle(MusicSleepWords.label(choice), isOn: Binding(get: { music.sleep.choice == choice },
                                                                   set: { _ in music.setSleep(choice) }))
            }
        }
    }
}
