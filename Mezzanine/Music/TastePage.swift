import SwiftUI
import MezzanineKit

/// Your taste as Aurral sees it, and what you've told it: the sounds your suggestions share, the
/// artists they grow from (and where each came from), how adventurous it is, what you asked for
/// more or less of (each undoable), and the tags it never suggests.
struct TastePage: View {
    let route: DetailRoute
    var contentFocus: FocusState<Bool>.Binding

    @Environment(DiscoverStore.self) private var store
    @Environment(ListeningStatsStore.self) private var stats
    @Environment(AppCommandCenter.self) private var commands
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(SessionStore.self) private var session
    @Environment(ServiceRegistry.self) private var services
    @State private var newTag = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your Taste")
                        .font(TitleFont.font(size: 56, weight: 700))
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("What Aurral builds your suggestions from, and how to steer it.")
                        .font(Theme.Typeface.reading)
                        .foregroundStyle(Theme.inkSecondary)
                }
                .padding(.horizontal, Theme.Space.gutter)

                sounds
                mode
                seeds
                listening
                feedback
                blocked
            }
            .padding(.top, Theme.Space.l)
            .padding(.bottom, 120)
        }
        .focusable()
        .focusEffectDisabled()
        .focused(contentFocus)
        .navigationTitle("Your Taste")
        .navigationSubtitle("Discover")
        .onAppear { playback.roomPalette = .dark }
        .task {
            // What You Actually Play comes from Music ▸ Stats' history.
            if stats.plays.isEmpty, let section = commands.musicSections.first?.key {
                await stats.load(section: section, session: session, library: library, services: services)
            }
        }
    }

    private func heading(_ title: String, _ line: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.Typeface.shelfTitle).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text(line).font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary)
        }
    }

    // MARK: Sounds

    @ViewBuilder private var sounds: some View {
        let tags = Array(store.tasteTags.prefix(30))
        if !tags.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                heading("Your Sounds", "Tags your suggestions share, with how many carry each. Bars are relative to the most common.")
                let top = Double(tags.first?.count ?? 1)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: Theme.Space.xl, alignment: .leading)],
                          alignment: .leading, spacing: 6) {
                    ForEach(tags, id: \.tag) { entry in
                        HStack(spacing: Theme.Space.s) {
                            Text(entry.tag.capitalized)
                                .foregroundStyle(Theme.ink)
                                .frame(width: 130, alignment: .leading)
                                .lineLimit(1)
                            GeometryReader { g in
                                Capsule().fill(Theme.raised)
                                    .overlay(alignment: .leading) {
                                        Capsule().fill(Theme.lilac.opacity(0.8)).frame(width: g.size.width * Double(entry.count) / top)
                                    }
                            }
                            .frame(height: 6)
                            Text("\(entry.count)").font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary).frame(width: 30, alignment: .trailing)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(entry.tag), \(entry.count) artists")
                    }
                }
            }
            .padding(.horizontal, Theme.Space.gutter)
        }
    }

    // MARK: Mode

    private var mode: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            heading("How Far to Reach", "Familiar puts the closest matches first; Adventurous puts the furthest out first. Aurral also uses it when it rebuilds your suggestions.")
            Picker("Suggestions", selection: Binding(get: { store.mode }, set: { store.setMode($0) })) {
                ForEach(DiscoveryMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .padding(.horizontal, Theme.Space.gutter)
    }

    // MARK: Seeds

    @ViewBuilder private var seeds: some View {
        let based = store.seedArtists
        if !based.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                heading("Built From", "\(based.count) of your artists. Suggestions grow from these; open any to see them.")
                let groups = Dictionary(grouping: based) { DiscoverFormat.source($0.source) ?? "Other" }
                ForEach(groups.keys.sorted(), id: \.self) { key in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(key).font(.system(.callout, weight: .semibold)).foregroundStyle(Theme.inkSecondary)
                        FlowLayout(spacing: 6) {
                            ForEach(groups[key] ?? []) { seed in
                                Button { open(seed) } label: {
                                    Text(seed.name)
                                        .font(.callout)
                                        .padding(.horizontal, 10).padding(.vertical, 4)
                                        .foregroundStyle(Theme.ink)
                                        .background(Capsule().fill(Theme.raised))
                                }
                                .buttonStyle(.plain)
                                .help(DiscoverFormat.bucket(seed.bucket) ?? seed.name)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.Space.gutter)
        }
    }

    private func open(_ seed: DiscoverySeed) {
        if let key = store.plexArtist(mbid: seed.mbid, name: seed.name) { commands.openMusic(key, .artist) }
        else if let mbid = seed.mbid { commands.openMusic(mbid, .discoverArtist) }
    }

    // MARK: Listening (from Stats)

    @ViewBuilder private var listening: some View {
        let top = ListeningStats.topArtists(stats.plays, limit: 12)
        if !top.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                heading("What You Actually Play", "Your most played artists in Plex (Music ▸ Stats). Ask for more like any of them.")
                FlowLayout(spacing: 6) {
                    ForEach(top) { entry in
                        Menu {
                            if let key = entry.ratingKey { Button("Open in Library") { commands.openMusic(key, .artist) } }
                            if let mbid = mbid(entry) {
                                Button("Open in Discover") { commands.openMusic(mbid, .discoverArtist) }
                                Button("More Like \(entry.name)") { store.sendFeedback(.moreLikeThis, artistID: mbid, name: entry.name) }
                            }
                        } label: {
                            Text("\(entry.name) · \(entry.plays)")
                        }
                        .menuStyle(.button)
                        .fixedSize()
                    }
                }
            }
            .padding(.horizontal, Theme.Space.gutter)
        }
    }

    @Environment(LibraryStore.self) private var library
    private func mbid(_ entry: StatsEntry) -> String? {
        entry.ratingKey.flatMap { try? library.index?.item($0)?.mbid }
    }

    // MARK: Feedback

    @ViewBuilder private var feedback: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            heading("What You’ve Told It", store.feedback.isEmpty ? "Nothing yet. Use More, Less or Never on any suggestion." : "Remove any to take it back.")
            ForEach(store.feedback) { entry in
                HStack(spacing: Theme.Space.m) {
                    Image(systemName: symbol(entry.action))
                        .foregroundStyle(entry.action == .moreLikeThis ? Theme.lilac : Theme.inkTertiary)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    Text(entry.artistName).foregroundStyle(Theme.ink)
                    Text(label(entry.action)).font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary)
                    if let date = entry.createdAt {
                        Text(date.formatted(.relative(presentation: .named))).font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary)
                    }
                    Spacer()
                    Button("Remove") { store.undoFeedback(entry) }.buttonStyle(.borderless)
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, Theme.Space.gutter)
    }

    private func symbol(_ a: DiscoveryFeedbackAction?) -> String {
        switch a {
        case .moreLikeThis?: "plus.circle.fill"
        case .lessLikeThis?: "minus.circle"
        case .blockArtist?: "nosign"
        case nil: "circle"
        }
    }

    private func label(_ a: DiscoveryFeedbackAction?) -> String {
        switch a {
        case .moreLikeThis?: "More like this"
        case .lessLikeThis?: "Less like this"
        case .blockArtist?: "Never suggest"
        case nil: ""
        }
    }

    // MARK: Blocked tags

    private var blocked: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            heading("Never Suggest", "Artists carrying any of these tags are left out of suggestions and mixes.")
            FlowLayout(spacing: 6) {
                ForEach(store.blockedTags, id: \.self) { tag in
                    HStack(spacing: 4) {
                        Text(tag)
                        Button("Remove \(tag)", systemImage: "xmark") { store.unblockTag(tag) }
                            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Theme.inkTertiary)
                    }
                    .font(.callout)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Theme.raised))
                }
            }
            HStack {
                TextField("Add a tag", text: $newTag)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                    .onSubmit(add)
                Button("Add", action: add).disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(.horizontal, Theme.Space.gutter)
    }

    private func add() {
        store.blockTag(newTag)
        newTag = ""
    }
}
