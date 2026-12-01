import SwiftUI
import MezzanineKit

// MARK: - Words

enum DiscoverFormat {
    static func match(_ percent: Int?) -> String? { percent.map { "\($0)% match" } }

    static func source(_ type: String?) -> String? {
        switch type {
        case "library": "From your library"
        case "spotify": "From your Spotify likes"
        case "local": "From what you play"
        case "blended": "From several of your artists"
        case "feedback": "From your “more like this”"
        case "lastfm_related": "From Last.fm"
        default: nil
        }
    }

    static func bucket(_ bucket: String?) -> String? {
        switch bucket {
        case "recent_additions": "Added lately"
        case "library_sample": "From your library"
        case "liked": "Liked"
        default: nil
        }
    }

    static func listeners(_ n: Int?) -> String? {
        guard let n, n > 0 else { return nil }
        return n >= 1_000_000 ? String(format: "%.1fM listeners", Double(n) / 1_000_000)
            : n >= 1_000 ? "\(n / 1_000)K listeners" : "\(n) listeners"
    }

    static func movement(_ m: Int?) -> (symbol: String, label: String)? {
        guard let m, m != 0 else { return nil }
        return m > 0 ? ("arrow.up", "Up \(m)") : ("arrow.down", "Down \(-m)")
    }

    static func ago(_ date: Date?) -> String? {
        date.map { "updated " + $0.formatted(.relative(presentation: .named)) }
    }
}

// MARK: - Art

/// A picture from outside Plex (Deezer, fanart.tv), square or round, with the Music placeholder.
struct DiscoverArt: View {
    let url: URL?
    var round = false
    var pixelWidth = 320
    var radius: CGFloat = Theme.Radius.poster

    @Environment(DiscoverStore.self) private var store
    @State private var source: URL?

    var body: some View {
        // A square first, the picture filling it: photos that aren't square never spill out.
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { RemoteImage(url: source, pixelWidth: pixelWidth) }
            .task(id: url) { source = await store.displayURL(url) }
            .overlay {
                if url == nil {
                    Image(systemName: round ? "music.mic" : "music.note")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(Theme.inkTertiary)
                        .accessibilityHidden(true)
                }
            }
            .clipShape(round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous)))
    }
}

// MARK: - Artist tile

/// An artist anywhere in Discover: round picture, name, one line of why. A click opens its page;
/// the menu holds More / Less / Never and, when you have them, the Plex page.
struct DiscoverArtistTile: View {
    let id: String
    let name: String
    let image: URL?
    let line: String?
    var badge: String? = nil
    var tags: [String] = []
    var seeds: [String] = []
    var width: CGFloat = 150
    /// Feedback makes sense only for Aurral's own suggestions.
    var offersFeedback = true

    @Environment(DiscoverStore.self) private var store
    @Environment(AppCommandCenter.self) private var commands
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var plexKey: String? { store.plexArtist(mbid: id, name: name) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            picture
            caption
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { open() }
        .help(helpText)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .accessibilityAction(named: "More like this") { feedback(.moreLikeThis) }
        .accessibilityAction(named: "Less like this") { feedback(.lessLikeThis) }
        .contextMenu { menu }
    }

    private var helpText: String {
        [name, line ?? "", tags.prefix(4).joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var spoken: String {
        [name, badge ?? line, plexKey != nil ? "in your library" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    private var picture: some View {
        DiscoverArt(url: image, round: true, pixelWidth: Int(width * 2))
            .overlay(alignment: .bottomTrailing) { mark }
            .shadow(color: .black.opacity(hovering ? 0.6 : 0.3), radius: hovering ? 22 : 8, y: hovering ? 14 : 4)
            .scaleEffect(hovering && !reduceMotion ? 1.04 : 1, anchor: .bottom)
            .animation(reduceMotion ? .easeOut(duration: 0.15) : Theme.Motion.lift, value: hovering)
    }

    @ViewBuilder private var mark: some View {
        if plexKey != nil {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 20))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Theme.onLilac, Theme.lilac)
                .padding(6)
                .help("In your library")
                .accessibilityHidden(true)
        } else if store.boosted.contains(id) {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(Theme.lilac)
                .padding(6)
                .accessibilityHidden(true)
        }
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name)
                .font(.system(.callout, weight: .semibold))
                .foregroundStyle(hovering ? Theme.lilac : Theme.inkSecondary)
                .lineLimit(1)
            Text(badge ?? line ?? " ")
                .font(Theme.Typeface.cardMeta)
                .foregroundStyle(Theme.inkTertiary)
                .lineLimit(1)
        }
    }

    @ViewBuilder private var menu: some View {
        Button("Open \(name)", action: open)
        if let plexKey {
            Button("Open in Library") { commands.openMusic(plexKey, .artist) }
        }
        if offersFeedback {
            Divider()
            Button("More Like This") { feedback(.moreLikeThis) }
            Button("Less Like This") { feedback(.lessLikeThis) }
            Button("Never Suggest \(name)") { feedback(.blockArtist) }
        }
    }

    private func open() { commands.openMusic(id, .discoverArtist) }

    private func feedback(_ action: DiscoveryFeedbackAction) {
        store.sendFeedback(action, artistID: id, name: name, tags: tags, seeds: seeds)
        AccessibilityNotification.Announcement(action == .moreLikeThis ? "More like \(name)" : "\(name) hidden").post()
    }
}

extension DiscoverArtistTile {
    init(_ artist: DiscoveryArtist, width: CGFloat = 150) {
        let why = [DiscoverFormat.match(artist.matchPercent), artist.matchedTags.first].compactMap { $0 }.joined(separator: " · ")
        self.init(id: artist.id, name: artist.name, image: artist.image, line: why.isEmpty ? artist.popularityLabel : why,
                  tags: artist.tags, seeds: artist.sourceArtists, width: width)
    }

    init(similar: SimilarArtist, width: CGFloat = 130) {
        self.init(id: similar.id, name: similar.name, image: similar.image,
                  line: similar.match.map { "\($0)% alike" }, width: width, offersFeedback: false)
    }
}

/// A row of artist tiles under a heading.
struct DiscoverShelf<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var trailing: AnyView? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Theme.Typeface.shelfTitle)
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle).font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary)
                    }
                }
                Spacer()
                trailing
            }
            .padding(.horizontal, Theme.Space.gutter)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Theme.Space.l, content: content)
                    .padding(.horizontal, Theme.Space.gutter)
                    .padding(.vertical, Theme.Space.m)
            }
            .scrollIndicators(.never)
            .scrollClipDisabled()
            .padding(.vertical, -Theme.Space.m)
        }
    }
}

// MARK: - Album tile

/// An album from Aurral: cover, title, year and type, and Request (or where the request is).
struct DiscoverAlbumTile: View {
    let album: AurralAlbum
    let artistMbid: String?
    let artistName: String
    var width: CGFloat = 150

    @Environment(DiscoverStore.self) private var store
    @Environment(AppCommandCenter.self) private var commands
    @State private var hovering = false

    private var plexKey: String? { store.plexAlbum(mbid: album.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DiscoverArt(url: album.cover, pixelWidth: Int(width * 2))
                .shadow(color: .black.opacity(hovering ? 0.55 : 0.3), radius: hovering ? 18 : 8, y: hovering ? 10 : 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(album.title)
                    .font(.system(.callout, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
                Text([album.year.map(String.init), album.kindLabel.isEmpty ? nil : album.kindLabel].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.Typeface.cardMeta)
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
            }
            RequestControl(state: state, inLibrary: plexKey != nil || album.inLibrary,
                           open: plexKey.map { key in { commands.openMusic(key, .album) } },
                           request: artistMbid == nil ? nil : { store.request(album, artistMbid: artistMbid!, artistName: artistName) },
                           what: album.title)
        }
        .frame(width: width, alignment: .leading)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
    }

    private var state: DiscoverStore.RequestState? {
        if let mine = store.requestState(album: album.id) { return mine }
        if let line = store.activity(album: album.id) { return line.isActive ? .requested : nil }
        return nil
    }
}

/// "Request", "Requested", "In Library", or why it failed. One control for albums and songs.
struct RequestControl: View {
    let state: DiscoverStore.RequestState?
    let inLibrary: Bool
    let open: (() -> Void)?
    let request: (() -> Void)?
    let what: String

    var body: some View {
        Group {
            if inLibrary {
                if let open {
                    Button("In Library", systemImage: "checkmark", action: open)
                        .help("Open \(what) in your library")
                } else {
                    Label("In Library", systemImage: "checkmark").foregroundStyle(Theme.inkTertiary)
                }
            } else {
                switch state {
                case .sending?:
                    HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Requesting…") }
                        .foregroundStyle(Theme.inkTertiary)
                case .requested?:
                    Label("Requested", systemImage: "clock").foregroundStyle(Theme.lilac)
                case .alreadyThere?:
                    Label("Already in Aurral", systemImage: "checkmark").foregroundStyle(Theme.inkTertiary)
                case .failed(let reason)?:
                    Button("Try Again", systemImage: "exclamationmark.triangle") { request?() }
                        .help(reason)
                case nil:
                    if let request {
                        Button("Request", systemImage: "arrow.down.circle", action: request)
                            .help("Ask Aurral to get \(what)")
                    }
                }
            }
        }
        .font(Theme.Typeface.cardMeta)
        .buttonStyle(.borderless)
        .labelStyle(.titleAndIcon)
        .controlSize(.small)
    }
}

// MARK: - Song row

/// A song with a 30-second preview: number or rank, cover, title and artist, preview and request.
struct PreviewRow: View {
    let track: PreviewTrack
    var number: Int? = nil
    var showsMovement = false
    var offersRequest = true

    @Environment(PreviewPlayer.self) private var preview
    @Environment(DiscoverStore.self) private var store
    @State private var hovering = false

    private var playing: Bool { preview.isPlaying(track) }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            if let number {
                Text("\(number)")
                    .font(Theme.Typeface.caption)
                    .foregroundStyle(playing ? Theme.lilac : Theme.inkTertiary)
                    .frame(width: 24, alignment: .trailing)
            }
            ZStack {
                DiscoverArt(url: track.artwork, pixelWidth: 96, radius: 4)
                if hovering || playing, track.preview != nil {
                    RoundedRectangle(cornerRadius: 4).fill(.black.opacity(0.45))
                    Image(systemName: playing ? "stop.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 40, height: 40)
            .overlay(alignment: .bottom) {
                if playing {
                    GeometryReader { g in
                        Capsule().fill(Theme.lilac).frame(width: g.size.width * preview.progress, height: 2)
                    }
                    .frame(height: 2)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(.system(.body, weight: .medium))
                    .foregroundStyle(playing ? Theme.lilac : Theme.ink)
                    .lineLimit(1)
                Text([track.artist, track.album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Theme.Typeface.cardMeta)
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.s)
            if showsMovement, let move = DiscoverFormat.movement(track.movement) {
                Image(systemName: move.symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.inkTertiary)
                    .help(move.label)
                    .accessibilityLabel(move.label)
            }
            if let ms = track.durationMs, ms > 0 {
                Text(MusicFormat.clock(ms: ms)).font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary)
            }
            if offersRequest {
                RequestControl(state: store.requestState(track: track), inLibrary: track.owned, open: nil,
                               request: { store.request(track) }, what: track.title)
                    .opacity(hovering || store.requestState(track: track) != nil ? 1 : 0)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(hovering ? Theme.raised : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if track.preview != nil { preview.toggle(track) } }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(track.title), by \(track.artist)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(track.preview == nil ? "No preview" : (playing ? "Stops the preview" : "Plays a 30-second preview"))
        .accessibilityAction(named: "Request") { store.request(track) }
        .help(track.preview == nil ? "No preview for this song" : "Click to hear 30 seconds")
    }
}

// MARK: - Tag chips

/// Tags as small capsules that wrap; the selected one is lilac.
struct TagChips: View {
    let tags: [String]
    var selected: String? = nil
    var counts: [String: Int] = [:]
    let choose: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(tags, id: \.self) { tag in
                let on = selected?.caseInsensitiveCompare(tag) == .orderedSame
                Button { choose(tag) } label: {
                    HStack(spacing: 4) {
                        Text(tag.capitalized)
                        if let n = counts[tag] { Text("\(n)").foregroundStyle(on ? Theme.onLilac.opacity(0.7) : Theme.inkTertiary) }
                    }
                    .font(.system(.callout, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .foregroundStyle(on ? Theme.onLilac : Theme.inkSecondary)
                    .background(Capsule().fill(on ? Theme.lilac : Theme.raised))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// Lays children left to right, wrapping to new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            line = max(line, size.height)
        }
        return CGSize(width: min(widest, width), height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += line + spacing; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}
