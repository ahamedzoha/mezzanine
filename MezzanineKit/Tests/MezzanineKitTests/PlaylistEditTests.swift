import Foundation
import Testing
@testable import MezzanineKit

@Suite struct PlaylistEditTests {
    let client = PlexServerClient(baseURL: URL(string: "http://127.0.0.1:32400")!, token: "T",
                                  machineIdentifier: "m1", identity: PlexIdentity(clientIdentifier: "c"))

    func query(_ r: URLRequest) -> [String: String] {
        let items = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(items.map { ($0.name, ($0.value ?? "").removingPercentEncoding ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    @Test func createSendsAnAudioPlaylistWithItsSongs() async {
        let r = await client.createPlaylistRequest(title: "Late & Loud", ratingKeys: ["11", "12"])
        #expect(r.httpMethod == "POST")
        #expect(r.url!.path == "/playlists")
        let q = query(r)
        #expect(q["type"] == "audio")
        #expect(q["smart"] == "0")
        #expect(q["title"] == "Late & Loud")
        #expect(q["uri"] == "server://m1/com.plexapp.plugins.library/library/metadata/11,12")
        #expect(r.value(forHTTPHeaderField: "X-Plex-Token") == "T")
        #expect(!r.url!.absoluteString.contains("T&") && !r.url!.absoluteString.contains("X-Plex-Token"))
    }

    @Test func addRemoveAndMove() async {
        let add = await client.addToPlaylistRequest("70", ratingKeys: ["11"])
        #expect(add.httpMethod == "PUT" && add.url!.path == "/playlists/70/items")
        #expect(query(add)["uri"] == "server://m1/com.plexapp.plugins.library/library/metadata/11")
        let remove = await client.removeFromPlaylistRequest("70", itemID: 5)
        #expect(remove.httpMethod == "DELETE" && remove.url!.path == "/playlists/70/items/5")
        let move = await client.movePlaylistItemRequest("70", itemID: 5, after: 9)
        #expect(move.httpMethod == "PUT" && move.url!.path == "/playlists/70/items/5/move" && query(move)["after"] == "9")
        let top = await client.movePlaylistItemRequest("70", itemID: 5, after: nil)
        #expect(query(top)["after"] == nil)
    }

    @Test func entriesDecodeTheirPlaylistItemID() throws {
        let json = #"{"ratingKey":"11","type":"track","title":"Song","playlistItemID":"5"}"#
        let item = try JSONDecoder().decode(PlexMetadata.self, from: Data(json.utf8))
        #expect(item.playlistItemID == 5)
    }
}
