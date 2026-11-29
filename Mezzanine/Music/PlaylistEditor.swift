import SwiftUI
import MezzanineKit

/// Edits the owner's music playlists on the server: make one, add to one, take entries out and
/// reorder them. Smart playlists stay read-only and nothing here deletes a playlist. With
/// `-MezzanineNoActivity` every edit prints `ACTION playlist …` and sends nothing.
@MainActor
@Observable
final class PlaylistEditor {
    /// Audio playlists that take edits (not smart), by title.
    private(set) var editable: [PlexMetadata] = []
    /// Bumped after every edit that landed; playlist pages reload on it.
    private(set) var revision = 0
    /// Songs (or albums, artists) waiting for a new playlist's name.
    var pendingNew: [PlexMetadata]?

    @ObservationIgnored private weak var session: SessionStore?
    @ObservationIgnored private var loadedFor: String?

    func configure(session: SessionStore) {
        self.session = session
    }

    /// Reads the playlist list once per server (and after edits).
    func refresh(force: Bool = false) async {
        guard let client = session?.client else { return }
        guard force || loadedFor != client.machineIdentifier else { return }
        guard let lists = try? await client.audioPlaylists() else { return }
        editable = lists.filter { !$0.isSmart }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        loadedFor = client.machineIdentifier
    }

    private var isDryRun: Bool { ActivityReporter.isDisabled }

    private func landed(_ message: String) {
        revision += 1
        AccessibilityNotification.Announcement(message).post()
    }

    private func failed(_ error: Error) {
        let message = (error as? PlexError)?.userMessage ?? "Plex didn’t answer."
        AccessibilityNotification.Announcement("Couldn’t change the playlist. \(message)").post()
        print("PLAYLIST failed: \(message)")
    }

    // MARK: Edits

    func add(_ items: [PlexMetadata], to playlist: PlexMetadata) {
        guard let client = session?.client, !items.isEmpty else { return }
        let keys = items.map(\.ratingKey)
        if isDryRun {
            print("ACTION playlist add \(keys.joined(separator: ",")) to \(playlist.ratingKey) not sent")
            landed("Added to \(playlist.title)")
            return
        }
        Task {
            do {
                try await client.addToPlaylist(playlist.ratingKey, ratingKeys: keys)
                landed("Added to \(playlist.title)")
            } catch { failed(error) }
        }
    }

    func create(title: String, with items: [PlexMetadata]) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client = session?.client, !name.isEmpty, !items.isEmpty else { return }
        let keys = items.map(\.ratingKey)
        if isDryRun {
            print("ACTION playlist create \"\(name)\" with \(keys.joined(separator: ",")) not sent")
            landed("Made \(name)")
            return
        }
        Task {
            do {
                try await client.createAudioPlaylist(title: name, ratingKeys: keys)
                await refresh(force: true)
                landed("Made \(name)")
            } catch { failed(error) }
        }
    }

    /// Takes an entry out. Returns false when it couldn't be sent (no id, no server).
    func remove(_ entry: PlexMetadata, from playlist: PlexMetadata) async -> Bool {
        guard let client = session?.client, let id = entry.playlistItemID else { return false }
        if isDryRun {
            print("ACTION playlist remove item \(id) (\(entry.ratingKey)) from \(playlist.ratingKey) not sent")
            return true
        }
        do {
            try await client.removeFromPlaylist(playlist.ratingKey, itemID: id)
            revision += 1
            return true
        } catch { failed(error); return false }
    }

    /// Moves an entry to just after `after` (nil: the top).
    func move(_ entry: PlexMetadata, after: PlexMetadata?, in playlist: PlexMetadata) async -> Bool {
        guard let client = session?.client, let id = entry.playlistItemID else { return false }
        if isDryRun {
            print("ACTION playlist move item \(id) after \(after?.playlistItemID.map(String.init) ?? "top") in \(playlist.ratingKey) not sent")
            return true
        }
        do {
            try await client.movePlaylistItem(playlist.ratingKey, itemID: id, after: after?.playlistItemID)
            return true
        } catch { failed(error); return false }
    }

    /// Puts a removed song back where it was: added at the end, then moved after its old neighbour.
    func restore(_ entry: PlexMetadata, after: PlexMetadata?, in playlist: PlexMetadata) async -> [PlexMetadata]? {
        guard let client = session?.client else { return nil }
        if isDryRun {
            print("ACTION playlist restore \(entry.ratingKey) after \(after?.playlistItemID.map(String.init) ?? "top") in \(playlist.ratingKey) not sent")
            return nil
        }
        do {
            try await client.addToPlaylist(playlist.ratingKey, ratingKeys: [entry.ratingKey])
            var items = try await client.playlistItems(playlist.ratingKey)
            if let added = items.last, added.ratingKey == entry.ratingKey {
                try await client.movePlaylistItem(playlist.ratingKey, itemID: added.playlistItemID ?? 0, after: after?.playlistItemID)
                items = try await client.playlistItems(playlist.ratingKey)
            }
            revision += 1
            return items
        } catch { failed(error); return nil }
    }
}

/// Add to Playlist ▸ the owner's playlists, then New Playlist…. For songs, albums and artists.
struct AddToPlaylistMenu: View {
    let items: [PlexMetadata]
    @Environment(MusicActions.self) private var actions

    var body: some View {
        let editor = actions.playlists
        Menu("Add to Playlist") {
            Button("New Playlist…") { editor.pendingNew = items }
            if !editor.editable.isEmpty { Divider() }
            ForEach(editor.editable, id: \.ratingKey) { playlist in
                Button(playlist.title) { editor.add(items, to: playlist) }
            }
        }
        .disabled(items.isEmpty || items.contains { $0.kind == .playlist })
        .task { await editor.refresh() }
    }
}

/// The name prompt for a new playlist, on the main window.
struct NewPlaylistPrompt: ViewModifier {
    @Environment(MusicActions.self) private var actions
    @State private var name = ""

    func body(content: Content) -> some View {
        let editor = actions.playlists
        content.alert("New Playlist", isPresented: Binding(get: { editor.pendingNew != nil }, set: { if !$0 { editor.pendingNew = nil } })) {
            TextField("Name", text: $name)
            Button("Make Playlist") {
                if let items = editor.pendingNew { editor.create(title: name, with: items) }
                editor.pendingNew = nil
                name = ""
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) { editor.pendingNew = nil; name = "" }
        } message: {
            let n = editor.pendingNew?.count ?? 0
            Text(n == 1 ? "It starts with \(editor.pendingNew?.first?.title ?? "this")." : "It starts with these \(n) items.")
        }
    }
}
