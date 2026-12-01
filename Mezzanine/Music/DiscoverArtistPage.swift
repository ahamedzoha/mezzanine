import SwiftUI
import MezzanineKit

/// An artist through Aurral, whether or not you have them: picture, who they are, their tags (each
/// one explores), top songs with previews, the discography with Request per album, and similar
/// artists to keep walking. When Plex has them, Open in Library leads to their Plex page.
struct DiscoverArtistPage: View {
    let route: DetailRoute
    var contentFocus: FocusState<Bool>.Binding

    @Environment(DiscoverStore.self) private var store
    @Environment(AppCommandCenter.self) private var commands
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(PreviewPlayer.self) private var preview
    @Environment(MusicActions.self) private var actions
    @Environment(LibraryStore.self) private var library

    @State private var artist: AurralArtist?
    @State private var failed = false
    @State private var bioExpanded = false
    @State private var albumKind: AlbumKind = .albums

    enum AlbumKind: String, CaseIterable, Identifiable {
        case albums = "Albums", eps = "EPs & Singles", other = "Live & More"
        var id: String { rawValue }
    }

    private var mbid: String { route.ratingKey }

    var body: some View {
        ScrollView {
            if let artist {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    hero(artist)
                    if !artist.topTracks.isEmpty { topSongs(artist) }
                    discography(artist)
                    if !artist.similar.isEmpty {
                        DiscoverShelf(title: "Similar Artists", subtitle: "Keep walking") {
                            ForEach(artist.similar.prefix(30)) { DiscoverArtistTile(similar: $0) }
                        }
                    }
                }
                .padding(.top, Theme.Space.l)
                .padding(.bottom, 120)
            } else if failed {
                Text("Aurral couldn’t open this artist.")
                    .font(Theme.Typeface.reading)
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(Theme.Space.gutter)
            } else {
                ProgressView().padding(Theme.Space.xxl)
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused(contentFocus)
        .navigationTitle(artist?.name ?? "Artist")
        .navigationSubtitle("Discover")
        .onAppear { playback.roomPalette = .dark }
        .onDisappear { preview.stop() }
        .onKeyPress(.escape) { guard preview.current != nil else { return .ignored }; preview.stop(); return .handled }
        .task(id: mbid) {
            artist = nil
            failed = false
            let answer = await store.artist(mbid)
            guard !Task.isCancelled else { return }
            artist = answer
            failed = answer == nil
            if let answer, !answer.albums.contains(where: { $0.primaryType == "Album" && $0.secondaryTypes.isEmpty }) { albumKind = .eps }
        }
    }

    // MARK: Hero

    private func hero(_ a: AurralArtist) -> some View {
        let plexKey = store.plexArtist(mbid: a.id, name: a.name)
        let suggestion = store.recommendations.first { $0.id == a.id }
        return HStack(alignment: .top, spacing: Theme.Space.xl) {
            DiscoverArt(url: a.images.first, round: true, pixelWidth: 440)
                .frame(width: 200, height: 200)
                .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text(a.name)
                    .font(TitleFont.font(size: 56, weight: 700))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                Text([a.disambiguation, a.country, a.activeFrom.map { "since \($0)" }, DiscoverFormat.listeners(a.listeners)]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.Typeface.caption)
                    .foregroundStyle(Theme.inkSecondary)
                if let suggestion {
                    Text(whyLine(suggestion))
                        .font(Theme.Typeface.cardMeta)
                        .foregroundStyle(Theme.lilac)
                }
                let tags = Array((a.tags.isEmpty ? a.genres : a.tags).prefix(10))
                if !tags.isEmpty {
                    TagChips(tags: tags) { tag in exploreTag(tag) }
                        .padding(.vertical, 2)
                }
                if let bio = a.bio {
                    Text(bio)
                        .font(Theme.Typeface.body)
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(bioExpanded ? nil : 4)
                        .frame(maxWidth: 720, alignment: .leading)
                    if bio.count > 320 {
                        Button(bioExpanded ? "Less" : "More") { bioExpanded.toggle() }.buttonStyle(.link)
                    }
                }
                HStack(spacing: Theme.Space.s) {
                    if let plexKey {
                        Button("Open in Library", systemImage: "music.note.house") { commands.openMusic(plexKey, .artist) }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.lilac)
                        if let item = try? library.index?.musicDetail(plexKey) {
                            Button("Start Radio", systemImage: "dot.radiowaves.left.and.right") { actions.startRadio(from: item) }
                        }
                    }
                    if a.topTracks.contains(where: { $0.preview != nil }) {
                        Button("Preview Top Songs", systemImage: "play.circle") { playTop(a) }
                    }
                    Menu("Feedback") {
                        Button("More Like This") { store.sendFeedback(.moreLikeThis, artistID: a.id, name: a.name, tags: a.tags) }
                        Button("Less Like This") { store.sendFeedback(.lessLikeThis, artistID: a.id, name: a.name, tags: a.tags) }
                        Button("Never Suggest \(a.name)") { store.sendFeedback(.blockArtist, artistID: a.id, name: a.name, tags: a.tags) }
                    }
                    .fixedSize()
                }
                .padding(.top, Theme.Space.xs)
            }
        }
        .padding(.horizontal, Theme.Space.gutter)
    }

    private func whyLine(_ s: DiscoveryArtist) -> String {
        var parts: [String] = []
        if let m = s.matchPercent { parts.append("\(m)% match") }
        if !s.sourceArtists.isEmpty { parts.append("because you like " + ListFormatter.localizedString(byJoining: Array(s.sourceArtists.prefix(3)))) }
        if !s.matchedTags.isEmpty { parts.append(s.matchedTags.prefix(3).joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }

    private func exploreTag(_ tag: String) {
        UserDefaults.standard.set(tag, forKey: "discover.pendingTag")
        commands.go(to: .musicSlice(commands.musicSections.first?.key ?? "", .discover))
    }

    /// Plays the top songs' previews one after another is too long: the first one plays; the rest
    /// are a click away.
    private func playTop(_ a: AurralArtist) {
        if let first = a.topTracks.first(where: { $0.preview != nil }) { preview.play(first.with(artist: a.name)) }
    }

    // MARK: Songs and albums

    private func topSongs(_ a: AurralArtist) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Top Songs")
                .font(Theme.Typeface.shelfTitle)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: Theme.Space.xl, alignment: .leading)],
                      alignment: .leading, spacing: 2) {
                ForEach(Array(a.topTracks.prefix(10).enumerated()), id: \.element.id) { offset, track in
                    PreviewRow(track: track.with(artist: a.name), number: offset + 1)
                }
            }
        }
        .padding(.horizontal, Theme.Space.gutter)
    }

    @ViewBuilder private func discography(_ a: AurralArtist) -> some View {
        let groups = grouped(a.albums)
        let kinds = AlbumKind.allCases.filter { !(groups[$0] ?? []).isEmpty }
        if !kinds.isEmpty {
            DiscoverShelf(title: "Discography", subtitle: "\(a.albums.count) releases. Request one and Aurral fetches it.",
                          trailing: kinds.count > 1 ? AnyView(
                            Picker("Kind", selection: $albumKind) { ForEach(kinds) { Text($0.rawValue).tag($0) } }
                                .pickerStyle(.segmented).labelsHidden().fixedSize()) : nil) {
                ForEach(groups[kinds.contains(albumKind) ? albumKind : kinds[0]] ?? []) { album in
                    DiscoverAlbumTile(album: album, artistMbid: a.id, artistName: a.name)
                }
            }
        }
    }

    /// Newest first within each kind.
    private func grouped(_ albums: [AurralAlbum]) -> [AlbumKind: [AurralAlbum]] {
        var out: [AlbumKind: [AurralAlbum]] = [:]
        for album in albums {
            let kind: AlbumKind = !album.secondaryTypes.isEmpty ? .other
                : (album.primaryType == "Album" ? .albums : .eps)
            out[kind, default: []].append(album)
        }
        return out.mapValues { $0.sorted { ($0.year ?? 0) > ($1.year ?? 0) } }
    }
}

extension PreviewTrack {
    /// The same song with the artist named (an artist page's top songs leave it out).
    func with(artist name: String) -> PreviewTrack {
        artist.isEmpty ? PreviewTrack(id: id, title: title, artist: name, album: album, artwork: artwork, preview: preview,
                                      durationMs: durationMs, albumMbid: albumMbid, trackMbid: trackMbid, artistMbid: artistMbid,
                                      position: position, movement: movement, owned: owned) : self
    }
}

/// One of Aurral's mixes: its songs, each with a preview; Play in Mezzanine for the ones you own.
struct DiscoverPlaylistPage: View {
    let route: DetailRoute
    var contentFocus: FocusState<Bool>.Binding

    @Environment(DiscoverStore.self) private var store
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(PreviewPlayer.self) private var preview
    @Environment(MusicActions.self) private var actions
    @State private var list: AurralPlaylist?
    @State private var owned: [PlexMetadata] = []

    var body: some View {
        ScrollView {
            if let list {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    HStack(alignment: .top, spacing: Theme.Space.xl) {
                        DiscoverArt(url: list.artwork, pixelWidth: 400).frame(width: 180, height: 180)
                        VStack(alignment: .leading, spacing: Theme.Space.s) {
                            Text(list.name)
                                .font(TitleFont.font(size: 48, weight: 700))
                                .foregroundStyle(Theme.ink)
                                .accessibilityAddTraits(.isHeader)
                            Text([list.curator, MusicFormat.songs(list.tracks.count)].compactMap { $0 }.joined(separator: " · "))
                                .font(Theme.Typeface.caption).foregroundStyle(Theme.inkSecondary)
                            if let summary = list.summary {
                                Text(summary).foregroundStyle(Theme.inkSecondary).frame(maxWidth: 640, alignment: .leading)
                            }
                            if !owned.isEmpty {
                                HStack(spacing: Theme.Space.s) {
                                    Button("Play", systemImage: "play.fill") { play(shuffled: false) }
                                        .buttonStyle(.borderedProminent)
                                        .tint(Theme.lilac)
                                    Button("Shuffle", systemImage: "shuffle") { play(shuffled: true) }
                                    Text(owned.count == list.tracks.count ? "All in your library"
                                         : "\(owned.count) of \(list.tracks.count) in your library")
                                        .font(Theme.Typeface.cardMeta)
                                        .foregroundStyle(Theme.inkTertiary)
                                }
                                .padding(.top, Theme.Space.xs)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(list.tracks.enumerated()), id: \.offset) { offset, track in
                            PreviewRow(track: track, number: offset + 1)
                        }
                    }
                }
                .padding(.horizontal, Theme.Space.gutter)
                .padding(.top, Theme.Space.l)
                .padding(.bottom, 120)
            } else {
                ProgressView().padding(Theme.Space.xxl)
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused(contentFocus)
        .navigationTitle(list?.name ?? "Mix")
        .navigationSubtitle("Discover")
        .onAppear { playback.roomPalette = .dark }
        .onDisappear { preview.stop() }
        .onKeyPress(.escape) { guard preview.current != nil else { return .ignored }; preview.stop(); return .handled }
        .task(id: route.ratingKey) {
            let all = (store.madeForYou?.discovery ?? []) + (store.madeForYou?.mixes ?? [])
            guard let base = all.first(where: { $0.key == route.ratingKey }) else { return }
            let full = await store.playlist(base)
            list = full
            owned = store.plexTracks(full.tracks)
        }
    }

    /// Plays the mix's songs you have, from Plex, in Mezzanine (gapless, leveled, scrobbled).
    private func play(shuffled: Bool) {
        guard let list, !owned.isEmpty else { return }
        preview.stop()
        let order = shuffled ? owned.shuffled() : owned
        actions.play(song: order[0], in: order, title: list.name, kind: .mix, ratingKey: nil)
    }
}
