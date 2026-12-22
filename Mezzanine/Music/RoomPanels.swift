import SwiftUI
import MezzanineKit

// MARK: - Lyrics

/// Every line, the current one in ink; it keeps the current line a third of the way down. A
/// click on a timed line goes there. Plain lyrics scroll freely. The source is credited last.
/// Lyrics timed for another recording show plain, with a line saying why.
struct LyricsPanel: View {
    let data: RoomData
    @Environment(MusicSession.self) private var music
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var userScrolled = false

    var body: some View {
        switch data.lyrics {
        case .idle, .looking: message("Looking for lyrics…")
        case .none: message("No lyrics for this song.")
        case .instrumental: message("Instrumental.")
        case .off: message("Lyrics lookups are off. Turn them on in Settings ▸ Music.")
        case .found(let lyrics): list(lyrics)
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(.title3, weight: .medium))
            .foregroundStyle(Theme.inkSecondary)
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func list(_ lyrics: Lyrics) -> some View {
        let current = lyrics.lineIndex(at: music.position + 0.15)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if data.timedForAnotherVersion {
                        Text("These lyrics were timed for another version of this song, so they don’t follow along.")
                            .font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 6)
                    }
                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                        LyricRow(line: line, isCurrent: index == current, timed: lyrics.isTimed) {
                            if let start = line.start { Task { await music.seek(to: start) } }
                        }
                        .id(index)
                    }
                    Text("Lyrics from \(lyrics.provider ?? "the internet")")
                        .font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary)
                        .padding(.top, 14)
                }
                .padding(.bottom, 120)
            }
            .scrollIndicators(.never)
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .id(data.trackID)
            .onChange(of: current) { _, index in
                guard let index else { return }
                if reduceMotion {
                    proxy.scrollTo(index, anchor: UnitPoint(x: 0, y: 0.33))
                } else {
                    withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo(index, anchor: UnitPoint(x: 0, y: 0.33)) }
                }
            }
            .onAppear { if let current { proxy.scrollTo(current, anchor: UnitPoint(x: 0, y: 0.33)) } }
        }
    }
}

private struct LyricRow: View {
    let line: LyricLine
    let isCurrent: Bool
    let timed: Bool
    let seek: () -> Void
    @State private var hovering = false

    var body: some View {
        let text = line.text.isEmpty ? "♪" : line.text
        Group {
            if timed, line.start != nil {
                Button(action: seek) { label(text) }
                    .buttonStyle(.plain)
                    .onHover { hovering = $0 }
                    .accessibilityLabel(text)
                    .accessibilityHint("Goes to \(MusicFormat.spoken(seconds: line.start ?? 0))")
            } else {
                label(text)
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(isCurrent || hovering ? Theme.ink : Theme.inkSecondary)
            .opacity(isCurrent || !timed ? 1 : 0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }
}

// MARK: - Up Next

/// What was queued by hand, then the rest of the album or playlist. Drag within a part, ⌫ or
/// the row's menu removes, a double-click plays it now.
struct UpNextPanel: View {
    @Environment(MusicSession.self) private var music
    @State private var selection: UUID?

    var body: some View {
        let manual = music.queue.playingNext, rest = music.queue.remaining
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(music.queue.upNext.isEmpty ? "Nothing up next" : "\(music.queue.upNext.count) up next")
                    .font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkSecondary)
                Spacer()
                if !music.queue.upNext.isEmpty {
                    Button("Clear") { music.clearUpNext() }
                        .buttonStyle(.plain)
                        .font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkSecondary)
                        .help("Clear Up Next (the song plays on)")
                }
            }
            if !music.queue.upNext.isEmpty {
                List(selection: $selection) {
                    if !manual.isEmpty {
                        Section("Playing Next") {
                            ForEach(manual) { row($0) }
                                .onMove { from, to in move(from, to, in: manual, manual: true) }
                        }
                    }
                    if !rest.isEmpty {
                        Section(music.queue.context.flatMap { $0.title.isEmpty ? nil : "From \($0.title)" } ?? "From the queue") {
                            ForEach(rest) { row($0) }
                                .onMove { from, to in move(from, to, in: rest, manual: false) }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .onDeleteCommand { if let selection { remove(selection) } }
                .contextMenu(forSelectionType: UUID.self) { ids in
                    Button("Play Now") { if let id = ids.first { music.playFromUpNext(id) } }
                    Button("Remove from Up Next") { ids.forEach(remove) }
                } primaryAction: { ids in
                    if let id = ids.first { music.playFromUpNext(id) }
                }
            }
        }
    }

    private func row(_ track: QueuedTrack) -> some View {
        QueueRow(track: track)
            .padding(.vertical, 4)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .tag(track.id)
            .accessibilityActions {
                Button("Play Now") { music.playFromUpNext(track.id) }
                Button("Remove from Up Next") { remove(track.id) }
            }
    }

    private func move(_ from: IndexSet, _ to: Int, in list: [QueuedTrack], manual: Bool) {
        guard let source = from.first, list.indices.contains(source) else { return }
        music.moveUpNext(list[source].id, to: to, manual: manual)
    }

    private func remove(_ id: UUID) {
        let next = music.queue.upNext
        if let i = next.firstIndex(where: { $0.id == id }) {
            selection = i + 1 < next.count ? next[i + 1].id : (i > 0 ? next[i - 1].id : nil)
        }
        music.removeFromUpNext(id)
        AccessibilityNotification.Announcement("Removed from Up Next").post()
    }
}

// MARK: - History

/// What played, newest first; a double-click plays it again.
struct HistoryPanel: View {
    @Environment(MusicSession.self) private var music
    @State private var selection: UUID?

    var body: some View {
        let played = Array(music.queue.history.reversed())
        if played.isEmpty {
            Text("Nothing played yet.")
                .font(.system(.title3, weight: .medium)).foregroundStyle(Theme.inkSecondary)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        } else {
            List(played, selection: $selection) { track in
                QueueRow(track: track)
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .tag(track.id)
                    .accessibilityAction(named: "Play Again") { music.playAgain(track) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: UUID.self) { ids in
                Button("Play Again") { play(ids.first, in: played) }
            } primaryAction: { ids in
                play(ids.first, in: played)
            }
        }
    }

    private func play(_ id: UUID?, in played: [QueuedTrack]) {
        guard let track = played.first(where: { $0.id == id }) else { return }
        music.playAgain(track)
    }
}
