import SwiftUI
import MezzanineKit

// MARK: - Words

extension MusicFormat {
    static func stationTitle(_ station: RadioStation, seedTitle: String?) -> String {
        switch station {
        case .library: "Whole Library"
        case .deepCuts: "Seldom Played"
        case .years: "Year by Year"
        case .randomAlbum: "One Album"
        case .drift: "Drift"
        case .echo: "Echo"
        case .path: "Bridge"
        case .continuation: "Similar Music"
        case .artist(_, let name), .album(_, let name), .track(_, let name): "\(seedTitle ?? name) Radio"
        }
    }

    static func stationLine(_ station: RadioStation) -> String {
        switch station {
        case .library: "Everything, leaning on what you play and rate"
        case .deepCuts: "Songs few people listen to"
        case .years: "Your library in year order"
        case .randomAlbum: "A random album, then another"
        case .drift: "Each song leads to the nearest next"
        case .echo: "A sound-alike after each song in Up Next"
        case .path: "From one song’s sound to another’s"
        case .continuation: "Songs like the last ones"
        case .artist: "The artist and artists like them"
        case .album: "Albums that sound like this one"
        case .track: "Songs that sound like this one"
        }
    }
}

// MARK: - Tiles

/// What a station tile shows: the station and up to four covers it would play.
struct StationTileModel: Identifiable, Hashable {
    let station: RadioStation
    var covers: [String?]
    var id: String { MusicRadio.tag(station) }
}

/// A station as a 2 × 2 of its covers, its name and one line. One click (or Return or Space) plays
/// it; there is no page to open. Lift and play disc as music cards; no hue of its own.
struct StationTile: View {
    let model: StationTileModel
    var width: CGFloat = 150
    var disabledReason: String?
    var menu: (() -> AnyView)?

    @Environment(MusicRadio.self) private var radio
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var enabled: Bool { disabledReason == nil }
    private var lifted: Bool { hovering && enabled }
    /// Same kind of station (a DJ tile carries no seed; the started one does).
    private var isStarting: Bool { radio.starting.map(MusicRadio.kind) == MusicRadio.kind(model.station) }
    private var title: String { MusicFormat.stationTitle(model.station, seedTitle: nil) }

    var body: some View {
        Button(action: play) {
            VStack(alignment: .leading, spacing: 10) {
                mosaic
                    .overlay(alignment: .bottomTrailing) {
                        if isStarting {
                            ProgressView().controlSize(.small).padding(14).transition(.opacity)
                        } else if lifted {
                            PlayDisc(action: play).padding(10).transition(.opacity)
                        }
                    }
                    .shadow(color: .black.opacity(lifted ? 0.6 : 0.3), radius: lifted ? 22 : 8, y: lifted ? 14 : 4)
                    // Unavailable: the covers dim, the words saying why stay readable.
                    .opacity(enabled ? 1 : 0.45)
                    .scaleEffect(lifted && !reduceMotion ? 1.04 : 1, anchor: .bottom)
                    .offset(y: lifted && !reduceMotion ? -4 : 0)
                    .animation(reduceMotion ? .easeOut(duration: 0.15) : Theme.Motion.lift, value: lifted)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(.callout, weight: .semibold))
                        .foregroundStyle(lifted ? Theme.lilac : Theme.inkSecondary)
                        .lineLimit(1)
                    Text(disabledReason ?? MusicFormat.stationLine(model.station))
                        .font(Theme.Typeface.cardMeta)
                        .foregroundStyle(Theme.inkTertiary)
                        .lineLimit(2, reservesSpace: true)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { inside in withAnimation(Theme.Motion.lift) { hovering = inside } }
        .help(disabledReason ?? "\(title): \(MusicFormat.stationLine(model.station))")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(disabledReason ?? MusicFormat.stationLine(model.station))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Plays")
        .contextMenu {
            Button("Play \(title)", action: play).disabled(!enabled)
            if let menu { menu() }
        }
    }

    private var mosaic: some View {
        let cell = (width - 1) / 2
        return VStack(spacing: 1) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 1) {
                    ForEach(0..<2, id: \.self) { column in
                        let i = row * 2 + column
                        let path = model.covers.indices.contains(i) ? model.covers[i] : nil
                        MusicArt(path: path, pixelWidth: Int(cell * 2), radius: 0)
                            .frame(width: cell, height: cell)
                            .background(Theme.raised)
                    }
                }
            }
        }
        .background(Theme.graphite)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.poster, style: .continuous))
    }

    private func play() {
        guard enabled else { return }
        if case .drift = model.station { radio.startDriftFromPlaying() }
        else if model.station == .echo { radio.echoQueue() }
        else { radio.start(model.station, title: title) }
    }
}

/// The stations as a row of tiles under a heading (the Radio page and the Music root).
struct StationShelf: View {
    let title: String
    let tiles: [StationTileModel]
    var disabledReason: (RadioStation) -> String? = { _ in nil }
    var heading: Font = Theme.Typeface.shelfTitle

    @Environment(MusicRadio.self) private var radio

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(title)
                .font(heading)
                .foregroundStyle(Theme.ink)
                .padding(.leading, Theme.Space.gutter)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Theme.Space.l) {
                    ForEach(tiles) { tile in
                        StationTile(model: tile, disabledReason: disabledReason(tile.station), menu: menu(for: tile.station))
                    }
                }
                .padding(.horizontal, Theme.Space.gutter)
                .padding(.vertical, Theme.Space.m)
            }
            .scrollIndicators(.never)
            .scrollClipDisabled()
            .padding(.vertical, -Theme.Space.m)
        }
    }

    /// Year by Year can start in any decade the library has.
    private func menu(for station: RadioStation) -> (() -> AnyView)? {
        guard case .years = station, let span = radio.yearSpan else { return nil }
        let decades = Array(stride(from: span.lowerBound / 10 * 10, through: span.upperBound, by: 10))
        return {
            AnyView(Menu("Start In") {
                ForEach(decades, id: \.self) { decade in
                    Button("The \(String(decade))s") {
                        radio.start(.years(from: decade), title: MusicFormat.stationTitle(.years(from: decade), seedTitle: nil))
                    }
                }
            })
        }
    }
}

// MARK: - Page

/// Music ▸ Radio: the stations, the DJs and Bridge. Everything is built on this Mac.
struct RadioPage: View {
    let section: PlexLibrarySection
    var contentFocus: FocusState<Bool>.Binding

    @Environment(LibraryStore.self) private var library
    @Environment(MusicRadio.self) private var radio
    @Environment(MusicSession.self) private var music
    @Environment(PlaybackCoordinator.self) private var playback

    @State private var stations: [StationTileModel] = MusicRadio.stations.map { StationTileModel(station: $0, covers: []) }
    @State private var djCovers: [String?] = []

    private var songCount: Int { ((try? library.index?.count(section: section.key, kinds: ["track"])) ?? 0) }
    private var playing: Bool { music.queue.current != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Radio")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(songCount > 0 ? "Built on this Mac from \(MusicFormat.songs(songCount))" : "Built on this Mac from your library")
                        .font(Theme.Typeface.caption)
                        .foregroundStyle(Theme.inkSecondary)
                    if let failure = radio.failure {
                        Text(failure).font(Theme.Typeface.body).foregroundStyle(Theme.inkSecondary)
                    }
                }
                .padding(.horizontal, Theme.Space.gutter)
                StationShelf(title: "Stations", tiles: stations)
                StationShelf(title: "DJs", tiles: [StationTileModel(station: .drift(seed: ""), covers: djCovers),
                                                   StationTileModel(station: .echo, covers: djCovers)],
                             disabledReason: { station in
                                 if !playing { return "Play a song first" }
                                 if station == .echo, music.queue.upNext.isEmpty { return "Queue some songs first" }
                                 return nil
                             })
                BridgeSection(section: section)
            }
            .padding(.top, Theme.Space.l)
            .padding(.bottom, 120)
        }
        .focusable()
        .focusEffectDisabled()
        .focused(contentFocus)
        .navigationTitle("Radio")
        .navigationSubtitle(section.title)
        .onAppear { playback.roomPalette = .dark }
        .task(id: library.revision) {
            let loaded = await radio.tiles(for: MusicRadio.stations)
            if !loaded.isEmpty { stations = loaded }
        }
        .task(id: music.queue.current?.albumKey) { djCovers = radio.playingCovers() }
    }
}

/// Bridge: two songs, and the path of songs between their sounds.
private struct BridgeSection: View {
    let section: PlexLibrarySection

    @Environment(MusicRadio.self) private var radio
    @Environment(MusicSession.self) private var music
    @State private var from: PlexMetadata?
    @State private var to: PlexMetadata?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Bridge")
                .font(Theme.Typeface.shelfTitle)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(MusicFormat.stationLine(.path(from: "", to: "")))
                .font(Theme.Typeface.cardMeta)
                .foregroundStyle(Theme.inkTertiary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Theme.Space.l) { fields; play.padding(.top, 22) }
                VStack(alignment: .leading, spacing: Theme.Space.m) { fields; play }
            }
            .padding(.top, Theme.Space.s)
        }
        .padding(.horizontal, Theme.Space.gutter)
        .onAppear { if from == nil { from = radio.playingSong() } }
    }

    @ViewBuilder private var fields: some View {
        SongPicker(label: "From", choice: $from)
        SongPicker(label: "To", choice: $to)
    }

    private var ready: Bool { from != nil && to != nil && from?.ratingKey != to?.ratingKey }

    private var play: some View {
        Button {
            guard let from, let to else { return }
            radio.start(.path(from: from.ratingKey, to: to.ratingKey), title: "Bridge")
        } label: {
            Label("Play Bridge", systemImage: "play.fill")
                .font(Theme.Typeface.button)
                // Until two songs are chosen it is a quiet raised capsule, not a faded lilac one.
                .foregroundStyle(ready ? Theme.onLilac : Theme.inkTertiary)
                .padding(.horizontal, 16)
                .frame(height: 34)
                .background(Capsule().fill(ready ? Theme.lilac : Theme.raised))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!ready)
        .help(ready ? "Play the path between the two songs" : "Choose two different songs")
    }
}

/// A song chosen by typing: the index answers as you type (newest request wins), a click picks.
private struct SongPicker: View {
    let label: String
    @Binding var choice: PlexMetadata?

    @Environment(LibraryStore.self) private var library
    @State private var text = ""
    @State private var results: [PlexMetadata] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(.callout, weight: .semibold))
                .foregroundStyle(Theme.inkSecondary)
            if let choice {
                HStack(spacing: 10) {
                    MusicArt(path: choice.parentThumb ?? choice.thumb, pixelWidth: 56, radius: 6).frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(MusicFormat.songTitle(choice.title)).font(.system(.body, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(choice.originalTitle ?? choice.grandparentTitle ?? "").font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button { self.choice = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.inkTertiary)
                        .help("Choose another song")
                        .accessibilityLabel("Clear \(label)")
                }
                .padding(.horizontal, 10)
                .frame(width: 300, height: 44)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.raised))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(label): \(choice.title)")
            } else {
                TextField("Song title or artist", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 300)
                    .accessibilityLabel("\(label) song")
                    .onSubmit { if let first = results.first { pick(first) } }
                if !results.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(results, id: \.ratingKey) { song in
                            Button { pick(song) } label: {
                                HStack(spacing: 8) {
                                    MusicArt(path: song.parentThumb ?? song.thumb, pixelWidth: 48, radius: 4).frame(width: 24, height: 24)
                                    Text(MusicFormat.songTitle(song.title)).foregroundStyle(Theme.ink).lineLimit(1)
                                    Text(song.grandparentTitle ?? "").foregroundStyle(Theme.inkTertiary).lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .font(.system(.callout))
                                .padding(.horizontal, 8)
                                .frame(height: 32)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(width: 300)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.raised))
                }
            }
        }
        .task(id: text) {
            let query = text.trimmingCharacters(in: .whitespaces)
            guard query.count >= 2 else { results = []; return }
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let found = await library.searchMusic(query, limit: 40).filter { $0.kind == .track }
            // A newer keystroke started its own search: this answer is stale.
            guard !Task.isCancelled, query == text.trimmingCharacters(in: .whitespaces) else { return }
            results = Array(found.prefix(6))
        }
    }

    private func pick(_ song: PlexMetadata) {
        choice = song
        text = ""
        results = []
    }
}
