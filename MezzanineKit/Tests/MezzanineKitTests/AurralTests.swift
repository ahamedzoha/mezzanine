import Foundation
import Testing
@testable import MezzanineKit

/// Aurral: invented artists, ids and keys only (public repo).
@Suite struct AurralTests {
    typealias R = ServicesTests.Recorder
    static let base = URL(string: "https://aurral.example")!
    static func client(_ r: R) -> AurralClient { AurralClient(base: base, key: "invented-key", http: ServicesTests.http(r)) }

    @Test func checkNamesTheUserAndSendsTheKeyInAHeader() async throws {
        let r = R([ServicesTests.json(["user": ["id": 7, "username": "listener", "role": "user"]])])
        #expect(try await Self.client(r).check() == "listener")
        let request = try #require(r.requests.first)
        #expect(request.url?.absoluteString == "https://aurral.example/api/auth/me")
        #expect(request.value(forHTTPHeaderField: "X-Api-Key") == "invented-key")
        #expect(!(request.url?.absoluteString.contains("invented-key") ?? true))
    }

    /// The admin key (and a plugin's) signs in as user −1, which has no taste or feedback.
    @Test func checkRefusesTheAdminKey() async throws {
        for answer: [String: Any] in [["id": -1, "username": "api", "role": "admin"], ["id": "-1", "username": "plugin:lidarr"]] {
            let r = R([ServicesTests.json(["user": answer])])
            await #expect(throws: ServiceError.refused(AurralClient.sharedKeyMessage)) { try await Self.client(r).check() }
        }
        #expect(ServiceHealth(ServiceError.refused(AurralClient.sharedKeyMessage)).label == AurralClient.sharedKeyMessage)
    }

    @Test func readsDiscovery() async throws {
        let feed: [String: Any] = [
            "recommendations": [
                ["id": "a-1", "navigateTo": "a-1", "name": "Paper Comets", "type": "Artist", "image": "https://img.example/1.jpg",
                 "tags": ["dream pop", "shoegaze"], "matchedTags": ["dream pop"], "sourceArtist": "Quiet Orbit",
                 "sourceArtists": ["Quiet Orbit", "Low Tide"], "sourceType": "library", "discoveryTier": "deeper",
                 "matchPercent": 87, "popularityLabel": NSNull(), "firstDiscoveredAt": "2026-11-20T10:00:00.000Z"],
                ["id": "", "name": "No id"],
                ["id": "a-2", "name": "Night Ferry", "matchPercent": "64", "sourceArtist": "Quiet Orbit"],
            ],
            "globalTop": [["id": "g-1", "name": "Chart Act", "popularityLabel": "Trending on Deezer"]],
            "basedOn": [["id": "s-1", "name": "Quiet Orbit", "source": "library", "profileBucket": "recent_additions"]],
            "topGenres": ["dream pop", "indie"], "lastUpdated": "2026-12-01T13:19:41.768Z",
            "discoveryMode": "deeper", "isEnriching": false, "configured": true,
        ]
        let d = try await Self.client(R([ServicesTests.json(feed)])).discovery()
        #expect(d.recommendations.map(\.name) == ["Paper Comets", "Night Ferry"])
        #expect(d.recommendations[0].sourceArtists == ["Quiet Orbit", "Low Tide"])
        #expect(d.recommendations[0].matchPercent == 87 && d.recommendations[1].matchPercent == 64)
        #expect(d.recommendations[1].sourceArtists == ["Quiet Orbit"])
        #expect(d.recommendations[0].firstDiscoveredAt != nil)
        #expect(d.globalTop.first?.popularityLabel == "Trending on Deezer")
        #expect(d.basedOn.first?.bucket == "recent_additions")
        #expect(d.mode == .deeper && d.topGenres == ["dream pop", "indie"])
        #expect(d.lastUpdated != nil)
    }

    @Test func readsAnArtistPage() async throws {
        let artist: [String: Any] = [
            "id": "a-1", "name": "Paper Comets", "disambiguation": "", "country": "GB",
            "life-span": ["begin": "2009-04-01", "ended": false], "bio": "An invented band.",
            "images": [["image": "https://img.example/b.jpg", "front": false], ["image": "https://img.example/a.jpg", "front": true]],
            "genres": ["Dream Pop"], "tags": [["name": "shoegaze", "count": 0], "lo-fi"], "listeners": "1200",
            "topTracks": [["id": "t-1", "title": "Harbour Song", "duration_ms": 201000, "album": "Night Ferry",
                           "albumMbid": "rg-1", "trackMbid": "rec-1", "artworkUrl": "https://img.example/c.jpg",
                           "preview_url": "https://cdn.example/p.mp3"]],
            "similar": [["id": "a-2", "name": "Low Tide", "image": "https://img.example/d.jpg", "match": 90]],
            "release-groups": [["id": "rg-1", "title": "Night Ferry", "first-release-date": "2021-05-14", "primary-type": "Album",
                                "secondary-types": ["Live"], "coverUrl": "https://img.example/e.jpg",
                                "artist-credit": [["name": "Paper Comets", "joinphrase": ""]]]],
        ]
        let a = try await Self.client(R([ServicesTests.json(artist)])).artist("a-1")
        #expect(a.disambiguation == nil && a.activeFrom == "2009")
        #expect(a.images.first?.absoluteString == "https://img.example/a.jpg")
        #expect(a.tags == ["shoegaze", "lo-fi"] && a.listeners == 1200)
        #expect(a.topTracks.first?.preview?.absoluteString == "https://cdn.example/p.mp3")
        #expect(a.topTracks.first?.artist == "")
        #expect(a.similar.first?.match == 90)
        #expect(a.albums.first?.year == 2021 && a.albums.first?.kindLabel == "Album · Live")
        #expect(a.albums.first?.artist == "Paper Comets")
    }

    @Test func readsChartsAndMixes() async throws {
        let charts: [String: Any] = [
            "region": "GB",
            "songs": ["items": [["key": "k1", "trackName": "Harbour Song", "artistName": "Paper Comets", "albumName": "Night Ferry",
                                 "preview_url": "https://cdn.example/1.mp3", "position": 1, "movement": -2, "durationMs": 180000]]],
            "albums": [["key": "al1", "name": "Night Ferry", "artistName": "Paper Comets", "releaseDate": "2026-11-01", "position": 3]],
            "artists": [["key": "ar1", "name": "Paper Comets", "fans": 1000, "mbid": "", "position": 1]],
            "genres": [["id": 132, "name": "Pop", "covers": ["https://img.example/g.jpg"]]],
        ]
        let t = try await Self.client(R([ServicesTests.json(charts)])).trending()
        #expect(t.songs.first?.movement == -2 && t.songs.first?.title == "Harbour Song")
        #expect(t.albums.first?.title == "Night Ferry" && t.albums.first?.year == 2026)
        #expect(t.artists.first?.mbid == nil)
        #expect(t.genres.first?.name == "Pop")

        let mix: [String: Any] = ["provider": "aurral", "id": "mix-1", "name": "Late Night", "tracks": [
            ["artistName": "Paper Comets", "trackName": "Harbour Song", "preview_url": NSNull(), "owned": ["id": "x"]],
            ["artistName": "Low Tide", "trackName": "Shoreline", "owned": NSNull()],
        ]]
        let p = try await Self.client(R([ServicesTests.json(mix)])).playlist(provider: "aurral", id: "mix-1")
        #expect(p.tracks.map(\.owned) == [true, false])
        #expect(p.tracks.first?.preview == nil)
        #expect(p.key == "aurral/mix-1")
    }

    @Test func writesSendTheRightBodies() async throws {
        let r = R([ServicesTests.json(["success": true]), ServicesTests.json(["success": true]),
                   ServicesTests.json(["queued": true, "album": ["id": "lib-9"], "jobIds": ["j1"]], 201),
                   ServicesTests.json(["tags": []])])
        let c = Self.client(r)
        try await c.sendFeedback(.moreLikeThis, artistID: "a-1", artistName: "Paper Comets", tags: ["dream pop"], seeds: ["Quiet Orbit"])
        try await c.setMode(.deeper)
        let result = try await c.requestAlbum(releaseGroup: "rg-1", title: "Night Ferry", artistMbid: "a-1", artist: "Paper Comets")
        #expect(result.queued && result.albumId == "lib-9")
        try await c.unblockTag("hyper pop")
        func body(_ i: Int) throws -> [String: Any] {
            try JSONSerialization.jsonObject(with: try #require(r.requests[i].httpBody)) as! [String: Any]
        }
        #expect(r.requests[0].httpMethod == "POST" && r.requests[0].url?.path == "/api/discover/feedback")
        #expect(try body(0)["action"] as? String == "more_like_this")
        #expect(try body(0)["seedContext"] as? [String] == ["Quiet Orbit"])
        #expect(try body(1)["discoveryMode"] as? String == "deeper")
        #expect(r.requests[2].url?.path == "/api/library/albums/request")
        #expect(try body(2)["albumMbid"] as? String == "rg-1")
        #expect(r.requests[3].httpMethod == "DELETE")
        #expect(r.requests[3].url?.query == "tag=hyper%20pop")
    }

    @Test func errorsCarryAurralsReason() async {
        let r = R([ServicesTests.json(["error": "Invalid request", "message": "view: Invalid key"], 400)])
        await #expect(throws: ServiceError.refused("view: Invalid key")) { _ = try await Self.client(r).activity(.queue) }
        let refused = R([.init(data: Data("{}".utf8), status: 401, headers: [:])])
        await #expect(throws: ServiceError.keyRefused) { _ = try await Self.client(refused).discovery() }
    }

    @Test func activityStates() throws {
        let page = try JSONDecoder().decode(AurralActivityPage.self, from: JSONSerialization.data(withJSONObject: [
            "items": [["id": "1", "title": "Night Ferry", "status": "downloading", "statusLabel": "Downloading"],
                      ["id": "2", "title": "Shoreline", "status": "failed", "statusLabel": "Failed"],
                      ["id": "3", "title": "Harbour Song", "status": "completed", "statusLabel": "Completed"]],
            "total": 3, "paused": false]))
        #expect(page.items.map(\.isActive) == [true, false, false])
        #expect(page.items[1].isFailed)
        #expect(page.items[0].name == "Night Ferry")
        let named = try JSONDecoder().decode(AurralActivity.self, from: JSONSerialization.data(withJSONObject: [
            "title": "Downloaded Harbour Song", "statusLabel": "Downloaded", "trackName": "", "albumName": NSNull()]))
        #expect(named.name == "Harbour Song")
    }

    @Test func picturesAreMadeFastAndKeyless() {
        #expect(AurralImage.url("https://coverartarchive.org/release/r-1/123-1200.jpg")?.absoluteString
                == "https://coverartarchive.org/release/r-1/123-500.jpg")
        #expect(AurralImage.url("/api/artists/release-group/rg-9/cover/image")?.absoluteString
                == "https://coverartarchive.org/release-group/rg-9/front-500")
        #expect(AurralImage.url("/api/discover/playlists/x/cover?v=1")?.host() == nil)
        #expect(AurralImage.url("https://cdn.example/a.jpg")?.absoluteString == "https://cdn.example/a.jpg")
        #expect(AurralImage.url("") == nil)
    }

    @Test func seedsWithoutIDsStayDistinct() throws {
        let data = try JSONSerialization.data(withJSONObject: ["basedOn": [["id": "", "name": "Quiet Orbit", "source": "local"],
                                                                        ["name": "Low Tide", "source": "local"]]])
        let feed = try JSONDecoder().decode(DiscoveryFeed.self, from: data)
        #expect(Set(feed.basedOn.map(\.id)).count == 2)
        #expect(feed.basedOn.allSatisfy { $0.mbid == nil })
    }

    @Test func previewLocationFollowsTheRedirectWithoutSendingTheKeyOn() async throws {
        let r = R([.init(data: Data(), status: 302, headers: ["Location": "https://cdn.example/clip.mp3?sig=1"])])
        let target = try await Self.client(r).previewLocation(URL(string: "/api/deezer/preview?artist=A&track=B")!)
        #expect(target.absoluteString == "https://cdn.example/clip.mp3?sig=1")
        #expect(r.requests.first?.url?.absoluteString == "https://aurral.example/api/deezer/preview?artist=A&track=B")
        #expect(r.requests.first?.value(forHTTPHeaderField: "X-Api-Key") == "invented-key")
        let refused = R([.init(data: Data(), status: 401, headers: [:])])
        await #expect(throws: ServiceError.keyRefused) {
            _ = try await Self.client(refused).previewLocation(URL(string: "/api/deezer/preview?x=1")!)
        }
    }

    @Test func cachedImageAnswersAurralsCopy() async throws {
        let r = R([ServicesTests.json(["url": "/api/image-proxy/abc.webp"])])
        let url = try await Self.client(r).cachedImage(URL(string: "https://coverartarchive.org/release/r/1-500.jpg")!)
        #expect(url.absoluteString == "https://aurral.example/api/image-proxy/abc.webp")
        #expect(r.requests.first?.httpMethod == "POST")
    }
}
