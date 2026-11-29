import SwiftUI
import MezzanineKit

/// Smart Mixes: song lists made from rules over the local index (the smart-shelf sheet in its mix
/// mode). They live on this Mac, not on the server, so removing one never touches Plex.
@MainActor
@Observable
final class SmartMixStore {
    private(set) var mixes: [ShelfSpec] = []
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key = "music.smartMixes.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key), let stored = try? JSONDecoder().decode([ShelfSpec].self, from: data) {
            mixes = stored
        }
        #if DEBUG
        // -MixSeed <section>: one Smart Mix to look at, kept in the Debug container only.
        if let section = defaults.string(forKey: "MixSeed"), mixes.isEmpty {
            mixes = [ShelfSpec(title: "Unplayed Hi-Res", source: .smart(SmartRule(
                sections: [section], kinds: ["track"], conditions: [.quality(.hiRes), .plays(.never)], sort: .addedNewest, limit: 100)))]
        }
        #endif
    }

    /// The mixes drawn from one music section.
    func mixes(in section: String) -> [ShelfSpec] {
        mixes.filter { $0.smartRule?.sections.contains(section) ?? false }
    }

    func save(_ mix: ShelfSpec) {
        var list = mixes
        if let i = list.firstIndex(where: { $0.id == mix.id }) { list[i] = mix } else { list.append(mix) }
        mixes = list
        persist()
    }

    func remove(_ mix: ShelfSpec) {
        mixes = mixes.filter { $0.id != mix.id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(mixes) { defaults.set(data, forKey: key) }
    }

    static func title(_ mix: ShelfSpec) -> String {
        mix.title.isEmpty ? (mix.smartRule?.summary ?? "Smart Mix") : mix.title
    }
}

/// The Smart Mixes row at the top of Playlists: each mix as a tile (one click plays it), and a
/// tile that makes a new one.
struct SmartMixShelf: View {
    let section: PlexLibrarySection

    @Environment(MusicActions.self) private var actions
    @Environment(LibraryStore.self) private var library
    @Environment(\.undoManager) private var undoManager
    @State private var editing: ShelfSpec?
    @State private var making = false

    private var store: SmartMixStore { actions.mixes }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Smart Mixes")
                .font(Theme.Typeface.shelfTitle)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Space.m) {
                    ForEach(store.mixes(in: section.key)) { mix in
                        SmartMixTile(title: SmartMixStore.title(mix), summary: mix.smartRule?.summary ?? "",
                                     play: { play(mix, shuffled: false) })
                            .contextMenu {
                                Button("Play Now") { play(mix, shuffled: false) }
                                Button("Play Shuffled") { play(mix, shuffled: true) }
                                Divider()
                                Button("Edit Smart Mix…") { editing = mix }
                                Button("Remove Smart Mix", role: .destructive) { remove(mix) }
                            }
                            .accessibilityAction(named: "Play Shuffled") { play(mix, shuffled: true) }
                            .accessibilityAction(named: "Edit") { editing = mix }
                    }
                    Button { making = true } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: "plus").font(.system(size: 18, weight: .semibold))
                            Text("New Smart Mix").font(.system(.callout, weight: .semibold))
                            Text("Songs chosen by rules").font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary)
                        }
                        .foregroundStyle(Theme.inkSecondary)
                        .padding(14)
                        .frame(width: 200, height: 96, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                            .strokeBorder(Theme.rule, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled(false)
                    .help("Make a mix from rules (genre, mood, plays, quality…)")
                }
            }
            .scrollIndicators(.never)
        }
        .sheet(item: $editing) { mix in sheet(mix) }
        .sheet(isPresented: $making) { sheet(nil) }
        #if DEBUG
        // -NewSmartMix YES: the sheet opens on the page, as a click on New Smart Mix would.
        .task {
            guard UserDefaults.standard.bool(forKey: "NewSmartMix") else { return }
            try? await Task.sleep(for: .seconds(2))
            making = true
        }
        #endif
    }

    private func sheet(_ mix: ShelfSpec?) -> some View {
        SmartShelfSheet(existing: mix, scope: section.key, sections: [section], isMix: true) { store.save($0) }
    }

    /// Removing is undoable (⌘Z), so it asks nothing first.
    private func remove(_ mix: ShelfSpec) {
        let store = store
        store.remove(mix)
        undoManager?.registerUndo(withTarget: store) { $0.save(mix) }
        undoManager?.setActionName("Remove Smart Mix")
        AccessibilityNotification.Announcement("Removed \(SmartMixStore.title(mix))").post()
    }

    private func play(_ mix: ShelfSpec, shuffled: Bool) {
        guard let rule = mix.smartRule else { return }
        Task {
            var songs = await library.items(rule)
            guard !songs.isEmpty else {
                AccessibilityNotification.Announcement("Nothing matches this mix yet").post()
                return
            }
            if shuffled { songs.shuffle() }
            actions.play(song: songs[0], in: songs, title: SmartMixStore.title(mix), kind: .mix, ratingKey: nil)
        }
    }
}

/// One mix: its name and rules on a raised card, the play disc at its corner.
private struct SmartMixTile: View {
    let title: String
    let summary: String
    let play: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: play) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "wand.and.stars").foregroundStyle(Theme.lilac)
                Text(title).font(.system(.callout, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(summary).font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary).lineLimit(2)
            }
            .padding(14)
            .frame(width: 200, height: 96, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .fill(hovering ? Theme.raised.opacity(1) : Theme.raised.opacity(0.7)))
            .overlay(alignment: .bottomTrailing) {
                if hovering { PlayDisc(action: play).padding(8).transition(.opacity) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled(false)
        .onHover { inside in withAnimation(Theme.Motion.lift) { hovering = inside } }
        .help("Play \(title)")
        .accessibilityLabel("\(title), smart mix. \(summary)")
    }
}
