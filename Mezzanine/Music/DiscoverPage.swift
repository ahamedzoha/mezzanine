import SwiftUI
import MezzanineKit

/// Music ▸ Discover (with Aurral): new music from your taste.
///
/// - Header: where it comes from, how fresh, the mode (Familiar · Balanced · Adventurous), Taste…
/// - Top picks, then "Because you like …" rows grouped by the artist each suggestion grew from.
/// - Explore by sound: your taste's tags; choosing one fills a row with artists carrying it.
/// - Search Aurral for anything (artists, albums, songs), including what isn't in Plex.
/// - Charts (Deezer): songs with 30-second previews, albums, artists.
/// - Made for You: Aurral's mixes. Rediscover: suggestions you already have in Plex.
/// - Requests: what's on its way and what arrived lately.
struct DiscoverPage: View {
    let section: PlexLibrarySection
    var contentFocus: FocusState<Bool>.Binding

    @Environment(DiscoverStore.self) private var store
    @Environment(ServiceRegistry.self) private var services
    @Environment(AppCommandCenter.self) private var commands
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(PreviewPlayer.self) private var preview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var tag: String?
    @State private var tagArtists: [DiscoveryArtist] = []
    @State private var tagLoading = false
    @State private var query = ""
    @State private var results: AurralSearchResults?
    @State private var searching = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                header
                switch store.phase {
                case .failed(let reason) where store.feed == nil:
                    message(reason, retry: true)
                case .idle, .loading where store.feed == nil:
                    HStack(spacing: Theme.Space.s) {
                        ProgressView().controlSize(.small)
                        Text("Asking Aurral…").foregroundStyle(Theme.inkSecondary)
                    }
                    .padding(.horizontal, Theme.Space.gutter)
                default:
                    content
                }
            }
            .padding(.top, Theme.Space.l)
            .padding(.bottom, 120)
        }
        #if DEBUG
        .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "DiscoverScrollBottom") ? .bottom : .top)
        #endif
        .focusable()
        .focusEffectDisabled()
        .focused(contentFocus)
        .navigationTitle("Discover")
        .navigationSubtitle(section.title)
        .onAppear { playback.roomPalette = .dark }
        .onDisappear { preview.stop() }
        .onKeyPress(.escape) { guard preview.current != nil else { return .ignored }; preview.stop(); return .handled }
        .task(id: services.discovery?.config.id) { await store.load(section: section.key) }
        .task {
            // A tag chosen on an artist page opens here.
            if let pending = UserDefaults.standard.string(forKey: "discover.pendingTag") {
                UserDefaults.standard.removeObject(forKey: "discover.pendingTag")
                await choose(pending)
            }
        }
        #if DEBUG
        .task {
            if let t = UserDefaults.standard.string(forKey: "DiscoverTag") { await choose(t) }
            if let q = UserDefaults.standard.string(forKey: "DiscoverSearch") { query = q; await search() }
            // -DiscoverActions YES: every write path once (under -MezzanineNoActivity they only print ACTION).
            // Never without -MezzanineNoActivity: it would send feedback and request an album for real.
            if UserDefaults.standard.bool(forKey: "DiscoverActions"), DiscoverStore.noActivity {
                for _ in 0..<30 where store.feed == nil { try? await Task.sleep(for: .seconds(1)) }
                if let pick = store.newToYou.first {
                    store.sendFeedback(.moreLikeThis, artistID: pick.id, name: pick.name, tags: pick.tags, seeds: pick.sourceArtists)
                    if let a = await store.artist(pick.id), let top = a.topTracks.first(where: { $0.preview != nil }) {
                        print("DISCOVER artist preview path \(top.preview?.relativeString.prefix(40) ?? "")")
                        preview.play(top.with(artist: a.name))
                        try? await Task.sleep(for: .seconds(5))
                        print("DISCOVER artist preview playing=\(preview.isPlaying(top)) progress=\(String(format: "%.2f", preview.progress)) failed=\(preview.failed ?? "-")")
                        preview.stop()
                        let covers = a.albums.compactMap(\.cover).prefix(10)
                        let t0 = Date()
                        var proxied = 0
                        for cover in covers { if let u = await store.displayURL(cover), u.host() != cover.host() { proxied += 1 } }
                        print("DISCOVER covers \(covers.count) proxied=\(proxied) in \(String(format: "%.1f", Date().timeIntervalSince(t0)))s")
                    }
                    if let a = await store.artist(pick.id), let album = a.albums.first {
                        store.request(album, artistMbid: a.id, artistName: a.name)
                        print("DISCOVER request state \(String(describing: store.requestState(album: album.id)))")
                    }
                }
                if let song = store.charts?.songs.first {
                    preview.play(song)
                    store.request(song)
                    try? await Task.sleep(for: .seconds(4))
                    print("DISCOVER preview playing=\(preview.isPlaying(song)) progress=\(String(format: "%.2f", preview.progress))")
                    preview.stop()
                }
                if let mfy = store.madeForYou {
                    for base in (mfy.discovery + mfy.mixes).prefix(4) {
                        let full = await store.playlist(base)
                        print("DISCOVER mix \(base.name) songs=\(full.tracks.count) inPlex=\(store.plexTracks(full.tracks).count)")
                    }
                }
                for m in DiscoveryMode.allCases {
                    print("DISCOVER mode \(m.rawValue): \(DiscoverStore.ordered(store.newToYou, for: m).prefix(5).map { "\($0.name)(\($0.tier ?? "-") \($0.matchPercent ?? 0))" })")
                }
                store.setMode(store.mode == .balanced ? .deeper : .balanced)
                store.blockTag("test-tag")
                store.unblockTag("test-tag")
                print("DISCOVER recs=\(store.recommendations.count) newToYou=\(store.newToYou.count) groups=\(store.becauseYouLike().count) tags=\(store.tasteTags.count) seeds=\(store.seedArtists.count) charts=\(store.charts?.songs.count ?? 0) mixes=\((store.madeForYou?.mixes.count ?? 0)) queue=\(store.queue.count) history=\(store.history.count)")
            }
        }
        #endif
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Discover")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(sourceLine)
                        .font(Theme.Typeface.caption)
                        .foregroundStyle(Theme.inkSecondary)
                    if let notice = store.notice {
                        Text(notice).font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary)
                    }
                }
                Spacer(minLength: Theme.Space.l)
                Button("Taste…") { commands.openMusic("taste", .discoverTaste) }
                    .help("What your recommendations are built on, and your feedback")
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await store.load(section: section.key, force: true) } }
                    .labelStyle(.iconOnly)
                    .help("Ask Aurral again")
            }
            HStack(spacing: Theme.Space.m) {
                Picker("Suggestions", selection: Binding(get: { store.mode }, set: { store.setMode($0) })) {
                    ForEach(DiscoveryMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .help("How far from what you know: reorders suggestions now, and Aurral uses it for its next rebuild.")
                .accessibilityHint(store.modeLine)
                searchField
            }
            Text(store.modeLine)
                .font(Theme.Typeface.cardMeta)
                .foregroundStyle(Theme.inkTertiary)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, Theme.Space.gutter)
    }

    private var sourceLine: String {
        var parts = ["From Aurral"]
        if let feed = store.feed {
            parts.append("\(store.recommendations.count) artists from \(store.seedArtists.count) of yours")
            if let ago = DiscoverFormat.ago(feed.lastUpdated) { parts.append(ago) }
            if feed.isEnriching { parts.append("still finding more") }
        }
        return parts.joined(separator: " · ")
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkTertiary)
            TextField("Search Aurral for artists, albums, songs", text: $query)
                .textFieldStyle(.plain)
                .onSubmit { Task { await search() } }
            if searching { ProgressView().controlSize(.mini) }
            if !query.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { query = ""; results = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.inkTertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.raised))
        .frame(maxWidth: 380)
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2 else { results = nil; return }
        searching = true
        let answer = await store.search(text)
        // A newer search started while this one ran: its answer wins.
        guard text == query.trimmingCharacters(in: .whitespaces) else { return }
        searching = false
        results = answer
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if let results { searchResults(results) }

        let picks = Array(store.newToYou.prefix(24))
        if !picks.isEmpty {
            DiscoverShelf(title: "Top Picks", subtitle: store.mode == .deeper ? "New to you, furthest out first"
                          : store.mode == .safer ? "New to you, closest matches first" : "New to you") {
                ForEach(picks) { DiscoverArtistTile($0) }
            }
            .animation(Theme.Motion.object(reduceMotion), value: store.mode)
        }

        ForEach(store.becauseYouLike()) { group in
            DiscoverShelf(title: "Because You Like \(group.seed)", subtitle: "\(group.artists.count) artists") {
                ForEach(group.artists.prefix(20)) { DiscoverArtistTile($0, width: 140) }
            }
        }

        explore

        if let charts = store.charts { chartSections(charts) }

        if let mfy = store.madeForYou, !(mfy.discovery + mfy.mixes).isEmpty {
            DiscoverShelf(title: "Made for You", subtitle: "Mixes from Aurral") {
                ForEach(mfy.discovery + mfy.mixes) { MixTile(list: $0) }
            }
        }

        let owned = store.owned
        if !owned.isEmpty {
            DiscoverShelf(title: "Rediscover", subtitle: "Suggested to you, and already in your library") {
                ForEach(owned.prefix(20)) { DiscoverArtistTile($0, width: 130) }
            }
        }

        RequestsSection()
    }

    // MARK: Explore by sound

    @ViewBuilder private var explore: some View {
        let taste = store.tasteTags.prefix(18).map(\.tag)
        let genres = (store.feed?.topGenres ?? []).filter { g in !taste.contains { $0.caseInsensitiveCompare(g) == .orderedSame } }
        let tags = Array(taste) + genres.prefix(max(0, 24 - taste.count))
        if !tags.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("Explore by Sound")
                    .font(Theme.Typeface.shelfTitle)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("The sounds your suggestions share. Pick one to wander.")
                    .font(Theme.Typeface.cardMeta)
                    .foregroundStyle(Theme.inkTertiary)
                TagChips(tags: tags, selected: tag) { chosen in Task { await choose(chosen) } }
                    .padding(.top, 4)
            }
            .padding(.horizontal, Theme.Space.gutter)
            if let tag {
                if tagLoading && tagArtists.isEmpty {
                    ProgressView().controlSize(.small).padding(.horizontal, Theme.Space.gutter)
                } else if tagArtists.isEmpty {
                    Text("Nothing more for “\(tag)” right now.")
                        .foregroundStyle(Theme.inkSecondary)
                        .padding(.horizontal, Theme.Space.gutter)
                } else {
                    DiscoverShelf(title: tag.capitalized, subtitle: "Artists tagged \(tag)") {
                        ForEach(tagArtists) { DiscoverArtistTile($0, width: 140) }
                    }
                }
            }
        }
    }

    private func choose(_ chosen: String) async {
        if tag?.caseInsensitiveCompare(chosen) == .orderedSame { tag = nil; tagArtists = []; return }
        tag = chosen
        tagLoading = true
        let answer = await store.artists(tagged: chosen)
        guard tag == chosen else { return }
        tagArtists = answer
        tagLoading = false
    }

    // MARK: Charts

    @ViewBuilder private func chartSections(_ charts: TrendingCharts) -> some View {
        if !charts.songs.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("Top Songs Now")
                    .font(Theme.Typeface.shelfTitle)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Deezer’s chart\(charts.region.map { " · \($0)" } ?? ""). Click a song to hear 30 seconds.")
                    .font(Theme.Typeface.cardMeta)
                    .foregroundStyle(Theme.inkTertiary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: Theme.Space.xl, alignment: .leading)],
                          alignment: .leading, spacing: 2) {
                    ForEach(Array(charts.songs.prefix(20).enumerated()), id: \.element.id) { offset, song in
                        PreviewRow(track: song, number: song.position ?? offset + 1, showsMovement: true)
                    }
                }
            }
            .padding(.horizontal, Theme.Space.gutter)
        }
        if !charts.artists.isEmpty {
            DiscoverShelf(title: "Chart Artists") {
                ForEach(charts.artists.filter { $0.mbid != nil }) { artist in
                    DiscoverArtistTile(id: artist.mbid!, name: artist.name, image: artist.image,
                                       line: artist.position.map { "No. \($0)" }, width: 130, offersFeedback: false)
                }
            }
        }
        if !charts.albums.isEmpty {
            DiscoverShelf(title: "Chart Albums") {
                ForEach(charts.albums) { album in ChartAlbumTile(album: album) }
            }
        }
    }

    // MARK: Search results

    @ViewBuilder private func searchResults(_ r: AurralSearchResults) -> some View {
        if r.artists.isEmpty && r.albums.isEmpty && r.tracks.isEmpty {
            message("Aurral found nothing for “\(query)”.", retry: false)
        } else {
            if !r.artists.isEmpty {
                DiscoverShelf(title: "Artists", subtitle: "For “\(query)”") {
                    ForEach(r.artists) { a in
                        DiscoverArtistTile(id: a.id, name: a.name, image: a.image, line: a.disambiguation, width: 130, offersFeedback: false)
                    }
                }
            }
            if !r.albums.isEmpty {
                DiscoverShelf(title: "Albums") {
                    ForEach(r.albums) { album in
                        DiscoverAlbumTile(album: album, artistMbid: album.artistMbid, artistName: album.artist ?? "")
                    }
                }
            }
            if !r.tracks.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Songs").font(Theme.Typeface.shelfTitle).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    ForEach(r.tracks) { PreviewRow(track: $0) }
                }
                .padding(.horizontal, Theme.Space.gutter)
            }
            Divider().overlay(Theme.rule).padding(.horizontal, Theme.Space.gutter)
        }
    }

    private func message(_ text: String, retry: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(text).font(Theme.Typeface.reading).foregroundStyle(Theme.inkSecondary)
            if retry { Button("Try Again") { Task { await store.load(section: section.key, force: true) } } }
        }
        .padding(.horizontal, Theme.Space.gutter)
    }
}

/// A chart album (Deezer: no MusicBrainz id), opened through search.
private struct ChartAlbumTile: View {
    let album: AurralAlbum
    @Environment(DiscoverStore.self) private var store
    @Environment(AppCommandCenter.self) private var commands

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DiscoverArt(url: album.cover, pixelWidth: 280)
            VStack(alignment: .leading, spacing: 1) {
                Text(album.title).font(.system(.callout, weight: .semibold)).foregroundStyle(Theme.inkSecondary).lineLimit(1)
                Text([album.artist, album.position.map { "No. \($0)" }].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary).lineLimit(1)
            }
        }
        .frame(width: 140, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .help("Open \(album.artist ?? album.title)")
    }

    /// Charts name albums, not MusicBrainz ids: find the artist and open their page.
    private func open() {
        guard let name = album.artist else { return }
        Task {
            if let hit = await store.search(name)?.artists.first { commands.openMusic(hit.id, .discoverArtist) }
        }
    }
}

/// A mix from Aurral: its cover, name and how many songs; opens its page.
private struct MixTile: View {
    let list: AurralPlaylist
    @Environment(AppCommandCenter.self) private var commands
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DiscoverArt(url: list.artwork, pixelWidth: 300)
                .shadow(color: .black.opacity(hovering ? 0.55 : 0.3), radius: hovering ? 18 : 8, y: hovering ? 10 : 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(list.name).font(.system(.callout, weight: .semibold)).foregroundStyle(hovering ? Theme.lilac : Theme.inkSecondary).lineLimit(1)
                Text([list.trackCount.map { MusicFormat.songs($0) }, list.curator].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary).lineLimit(1)
            }
        }
        .frame(width: 150, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { commands.openMusic(list.key, .discoverPlaylist) }
        .help(list.summary ?? list.name)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { commands.openMusic(list.key, .discoverPlaylist) }
    }
}

/// Requests and downloads: what's on its way, what arrived lately.
struct RequestsSection: View {
    @Environment(DiscoverStore.self) private var store

    var body: some View {
        let active = store.queue.filter(\.isActive)
        let recent = Array(store.history.prefix(8))
        if !active.isEmpty || !recent.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("Requests")
                    .font(Theme.Typeface.shelfTitle)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                ForEach(active + recent) { line in
                    HStack(spacing: Theme.Space.m) {
                        Image(systemName: line.isActive ? "arrow.down.circle" : line.isFailed ? "exclamationmark.triangle" : "checkmark.circle")
                            .foregroundStyle(line.isActive ? Theme.lilac : Theme.inkTertiary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(line.name).foregroundStyle(Theme.ink).lineLimit(1)
                            Text([line.subtitle, line.requestedAt?.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: " · "))
                                .font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary).lineLimit(1)
                        }
                        Spacer()
                        Text(line.statusLabel).font(Theme.Typeface.cardMeta).foregroundStyle(line.isActive ? Theme.lilac : Theme.inkSecondary)
                    }
                    .padding(.vertical, 3)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, Theme.Space.gutter)
        }
    }
}
