import SwiftUI
import MezzanineKit

/// An audio playlist: its cover, name and facts on the left, its songs in order on the right.
/// A playlist the owner made takes edits here: ⌫ takes the song in hand out, ⌥↑/⌥↓ or a drag
/// moves it, ⌘Z undoes either. Smart playlists stay read-only; nothing here deletes a playlist.
///
/// Keys: ↑/↓ move, Return plays the song in hand (else the playlist), Space pauses or resumes,
/// ⌘[ or Esc goes back.
struct PlaylistPage: View {
    let route: DetailRoute
    var contentFocus: FocusState<Bool>.Binding

    @Environment(SessionStore.self) private var session
    @Environment(AppCommandCenter.self) private var commands
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(MusicActions.self) private var actions
    @Environment(MusicSession.self) private var music
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.undoManager) private var undoManager
    @State private var playlist: PlexMetadata?
    @State private var songs: [PlexMetadata] = []
    @State private var loaded = false
    @State private var failure: String?
    @State private var focused: String?
    @State private var keyboardMoved = false
    @State private var attempt = 0

    private var isTop: Bool { commands.path.last == route }
    /// A playlist can hold one song twice: rows are its entries (`playlistItemID`), else the song.
    private func entryID(_ song: PlexMetadata) -> String { song.entryKey }
    private var focusedIndex: Int? { focused.flatMap { key in songs.firstIndex { entryID($0) == key } } }
    private var focusedSong: PlexMetadata? { focusedIndex.map { songs[$0] } }
    private var isEditable: Bool { playlist.map { !$0.isSmart } ?? false }
    private var editor: PlaylistEditor { actions.playlists }

    var body: some View {
        SleevePage { art in
            if let playlist { sleeve(playlist, art: art) }
        } right: { width in
            ScrollViewReader { proxy in
                list(width: width)
                    .onChange(of: focused) { _, key in
                        guard keyboardMoved, let key else { return }
                        withAnimation(Theme.Motion.object(reduceMotion)) { proxy.scrollTo(key) }
                    }
            }
        }
        .overlay { state }
        .focusable()
        .focusEffectDisabled()
        .focused(contentFocus)
        .onMoveCommand(perform: move)
        .onKeyPress(.return) { playFocused() }
        .onKeyPress(.space) { spacePressed() }
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard isEditable, let i = focusedIndex else { return .ignored }
            remove(at: i)
            return .handled
        }
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            guard press.modifiers == .option, isEditable, let i = focusedIndex else { return .ignored }
            move(from: i, to: press.key == .upArrow ? i - 1 : i + 1)
            return .handled
        }
        .onKeyPress(.escape) {
            guard commands.canGoBack else { return .ignored }
            commands.goBack()
            return .handled
        }
        .navigationTitle(playlist?.title ?? "")
        .navigationSubtitle("Playlist")
        .task(id: "\(route.ratingKey)|\(attempt)") { await load() }
        // Another page added songs here: read the list again.
        .onChange(of: editor.revision) { _, _ in if !isTop { attempt += 1 } }
        #if DEBUG
        .task { await debugEdits() }
        #endif
        .onChange(of: reportedItem, initial: true) { _, _ in report() }
        .onChange(of: isTop) { _, top in if top { report() } }
        .onChange(of: commands.playFocusedRequests) { _, _ in
            if isTop { _ = playFocused() }
        }
        .onDisappear { if commands.detailFocusedItem?.ratingKey == reportedItem?.ratingKey { commands.detailFocusedItem = nil } }
    }

    private func sleeve(_ playlist: PlexMetadata, art: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SleeveArt(path: playlist.posterPath, size: art)
            Text(playlist.title)
                .font(.system(.title, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Space.l)
                .accessibilityAddTraits(.isHeader)
            MusicCaption(lines: [[playlist.leafCount.map(MusicFormat.songs), playlist.duration.map(Format.duration),
                                  playlist.isSmart ? "Smart playlist" : nil].compactMap { $0 }])
                .padding(.top, Theme.Space.m)
                .frame(width: art, alignment: .leading)
            MusicPageButtons(item: playlist, width: art)
                .padding(.top, Theme.Space.m)
        }
    }

    private func list(width: CGFloat) -> some View {
        let columns = SongColumns.table(width: width)
        return LazyVStack(alignment: .leading, spacing: 0) {
            SongHeader(columns: columns).padding(.bottom, 4)
            ForEach(Array(songs.enumerated()), id: \.element.entryKey) { i, song in
                let id = entryID(song)
                SongRowView(song: song, number: i + 1, columns: columns, height: 40, isFocused: focused == id,
                            onSelect: { focused = id }, editMenu: edits(at: i)) { play(song) }
                    .id(id)
                    .modifier(PlaylistRowDrag(enabled: isEditable, id: id) { dragged in
                        guard let from = songs.firstIndex(where: { entryID($0) == dragged }) else { return false }
                        move(from: from, to: i)
                        return true
                    })
            }
        }
    }

    @ViewBuilder private var state: some View {
        if playlist == nil, !loaded {
            if let failure { RoomMessage(title: "Couldn’t open this playlist", detail: failure, retry: { attempt += 1 }) }
        } else if loaded, songs.isEmpty {
            RoomMessage(title: failure == nil ? "Nothing in This Playlist" : "Couldn’t read the songs", detail: failure,
                        retry: failure == nil ? nil : { attempt += 1 })
                .padding(.leading, 380)
        }
    }

    // MARK: Editing

    private func edits(at i: Int) -> [SongRowEdit] {
        guard isEditable else { return [] }
        var out: [SongRowEdit] = []
        if i > 0 { out.append(SongRowEdit(title: "Move Up") { move(from: i, to: i - 1) }) }
        if i < songs.count - 1 { out.append(SongRowEdit(title: "Move Down") { move(from: i, to: i + 1) }) }
        out.append(SongRowEdit(title: "Remove from Playlist", destructive: true) { remove(at: i) })
        return out
    }

    /// Takes an entry out at once; the server follows, and the list comes back if it refuses.
    private func remove(at i: Int) {
        guard let playlist, songs.indices.contains(i) else { return }
        let before = songs
        let entry = songs.remove(at: i)
        let neighbour = i > 0 ? before[i - 1] : nil
        if songs.indices.contains(i) { focused = entryID(songs[i]) } else { focused = songs.last.map(entryID) }
        AccessibilityNotification.Announcement("Removed \(MusicFormat.songTitle(entry.title))").post()
        Task {
            if await !editor.remove(entry, from: playlist) { songs = before; return }
            undoManager?.registerUndo(withTarget: editor) { _ in
                Task { @MainActor in
                    if let items = await editor.restore(entry, after: neighbour, in: playlist) {
                        songs = items.filter { $0.kind == .track }
                    } else {
                        var list = songs
                        list.insert(entry, at: min(i, list.count))
                        songs = list
                    }
                }
            }
            undoManager?.setActionName("Remove from Playlist")
        }
    }

    /// Moves an entry to another place (a key, a drag or the menu); the server follows.
    private func move(from: Int, to: Int) {
        guard let playlist, songs.indices.contains(from), songs.indices.contains(to), from != to else { return }
        let before = songs
        var list = songs
        let entry = list.remove(at: from)
        list.insert(entry, at: to)
        songs = list
        focused = entryID(entry)
        keyboardMoved = true
        let after = to > 0 ? list[to - 1] : nil
        Task {
            if await !editor.move(entry, after: after, in: playlist) { songs = before; return }
            undoManager?.registerUndo(withTarget: editor) { _ in
                Task { @MainActor in
                    guard let now = songs.firstIndex(where: { entryID($0) == entryID(entry) }) else { return }
                    move(from: now, to: from)
                }
            }
            undoManager?.setActionName("Move in Playlist")
        }
    }

    #if DEBUG
    /// -PlaylistEdits "remove:0,move:0:2": edits once the songs are in (with -MezzanineNoActivity they print ACTION).
    private func debugEdits() async {
        guard let script = UserDefaults.standard.string(forKey: "PlaylistEdits") else { return }
        while songs.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
        for step in script.split(separator: ",") {
            let parts = step.split(separator: ":").compactMap { Int($0) }
            if step.hasPrefix("remove"), let i = parts.first { remove(at: i) }
            if step.hasPrefix("move"), parts.count == 2 { move(from: parts[0], to: parts[1]) }
            try? await Task.sleep(for: .milliseconds(500))
            print("PLAYLIST order \(songs.map(\.ratingKey).joined(separator: ","))")
        }
    }
    #endif

    private func play(_ song: PlexMetadata) {
        guard let playlist else { return }
        focused = entryID(song)
        actions.play(song: song, in: songs, title: playlist.title, kind: .playlist, ratingKey: playlist.ratingKey)
    }

    private func playFocused() -> KeyPress.Result {
        if let song = focusedSong { play(song) } else if let playlist { actions.play(playlist) } else { return .ignored }
        return .handled
    }

    /// Space pauses or resumes what plays; with nothing loaded it starts the chosen song, else the
    /// playlist.
    private func spacePressed() -> KeyPress.Result {
        if !music.isActive, let song = focusedSong { play(song); return .handled }
        return actions.space(selection: nil, page: playlist)
    }

    private func move(_ direction: MoveCommandDirection) {
        guard !songs.isEmpty else { return }
        let current = focusedIndex
        keyboardMoved = true
        switch direction {
        case .down: focused = entryID(songs[min(songs.count - 1, (current ?? -1) + 1)])
        case .up: focused = entryID(songs[max(0, (current ?? songs.count) - 1)])
        case .left: commands.focusSidebar()
        default: break
        }
    }

    private var reportedItem: PlexMetadata? { focusedSong ?? playlist }

    private func report() {
        guard isTop else { return }
        commands.detailFocusedItem = reportedItem
    }

    private func load() async {
        guard let client = session.client else { return }
        let key = route.ratingKey
        do {
            if playlist == nil { playlist = try await client.audioPlaylists().first { $0.ratingKey == key } }
            guard !Task.isCancelled else { return }
            if let palette = playlist.flatMap({ RoomPalette($0.ultraBlur) }) { playback.roomPalette = palette }
            songs = try await client.playlistItems(key).filter { $0.kind == .track }
            guard !Task.isCancelled else { return }
            loaded = true
            failure = nil
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            failure = (error as? PlexError)?.userMessage ?? "Plex didn’t answer."
            loaded = true
        }
    }
}

/// A playlist row can be dragged onto another row to take its place.
private struct PlaylistRowDrag: ViewModifier {
    let enabled: Bool
    let id: String
    let onDrop: (String) -> Bool
    @State private var targeted = false

    func body(content: Content) -> some View {
        if enabled {
            content
                .draggable(id)
                .dropDestination(for: String.self) { ids, _ in
                    guard let dragged = ids.first, dragged != id else { return false }
                    return onDrop(dragged)
                } isTargeted: { targeted = $0 }
                .overlay(alignment: .top) {
                    if targeted { Rectangle().fill(Theme.lilac).frame(height: 2).allowsHitTesting(false) }
                }
        } else {
            content
        }
    }
}

extension PlexMetadata {
    /// A playlist entry's own identity (its `playlistItemID`), else the song's.
    var entryKey: String { playlistItemID.map { "e\($0)" } ?? ratingKey }
}
