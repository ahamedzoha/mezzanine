import Foundation

/// Music playlist edits: make one, add songs, take entries out, move them. A playlist itself is
/// never deleted from here (Mezzanine never offers delete), and smart playlists are read-only.
extension PlexServerClient {
    /// The `uri` Plex wants for library items on this server.
    public nonisolated func libraryURI(_ ratingKeys: [String]) -> String {
        "server://\(machineIdentifier)/com.plexapp.plugins.library/library/metadata/\(ratingKeys.joined(separator: ","))"
    }

    /// The request that makes an audio playlist holding these songs (in order).
    func createPlaylistRequest(title: String, ratingKeys: [String]) -> URLRequest {
        makeRequest("POST", "/playlists", query: [
            URLQueryItem(name: "type", value: "audio"),
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "smart", value: "0"),
            URLQueryItem(name: "uri", value: libraryURI(ratingKeys)),
        ])
    }

    /// Makes an audio playlist and returns it.
    @discardableResult
    public func createAudioPlaylist(title: String, ratingKeys: [String]) async throws -> PlexMetadata? {
        let data = try await perform(createPlaylistRequest(title: title, ratingKeys: ratingKeys))
        return try? JSONDecoder().decode(MediaContainerEnvelope<MetadataContainer>.self, from: data).container.metadata.first
    }

    func addToPlaylistRequest(_ playlist: String, ratingKeys: [String]) -> URLRequest {
        makeRequest("PUT", "/playlists/\(playlist)/items", query: [URLQueryItem(name: "uri", value: libraryURI(ratingKeys))])
    }

    /// Adds songs (or an album's or artist's songs) to the end of a playlist.
    public func addToPlaylist(_ playlist: String, ratingKeys: [String]) async throws {
        _ = try await perform(addToPlaylistRequest(playlist, ratingKeys: ratingKeys))
    }

    func removeFromPlaylistRequest(_ playlist: String, itemID: Int) -> URLRequest {
        makeRequest("DELETE", "/playlists/\(playlist)/items/\(itemID)", query: [])
    }

    /// Takes one entry out of a playlist (by its `playlistItemID`).
    public func removeFromPlaylist(_ playlist: String, itemID: Int) async throws {
        _ = try await perform(removeFromPlaylistRequest(playlist, itemID: itemID))
    }

    func movePlaylistItemRequest(_ playlist: String, itemID: Int, after: Int?) -> URLRequest {
        makeRequest("PUT", "/playlists/\(playlist)/items/\(itemID)/move",
                    query: after.map { [URLQueryItem(name: "after", value: String($0))] } ?? [])
    }

    /// Moves an entry to just after another (nil: to the top).
    public func movePlaylistItem(_ playlist: String, itemID: Int, after: Int?) async throws {
        _ = try await perform(movePlaylistItemRequest(playlist, itemID: itemID, after: after))
    }
}
