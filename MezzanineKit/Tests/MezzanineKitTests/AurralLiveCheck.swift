import Foundation
import Testing
@testable import MezzanineKit

/// Opt-in: decodes saved real Aurral answers (`MEZZANINE_AURRAL_SAMPLES=<dir>`), never committed data.
@Suite struct AurralLiveCheck {
    static let dir = ProcessInfo.processInfo.environment["MEZZANINE_AURRAL_SAMPLES"]

    @Test(.enabled(if: dir != nil)) func decodesSavedAnswers() throws {
        let d = URL(fileURLWithPath: Self.dir!)
        func load<T: Decodable>(_ name: String, _ t: T.Type) throws -> T {
            try JSONDecoder().decode(T.self, from: Data(contentsOf: d.appendingPathComponent(name + ".json")))
        }
        let feed = try load("discover", DiscoveryFeed.self)
        print("AURRAL discover recs=\(feed.recommendations.count) seeds=\(feed.basedOn.count) genres=\(feed.topGenres.count) mode=\(String(describing: feed.mode))")
        #expect(feed.recommendations.count > 100)
        let charts = try load("trending", TrendingCharts.self)
        print("AURRAL trending songs=\(charts.songs.count) previews=\(charts.songs.filter { $0.preview != nil }.count) albums=\(charts.albums.count) artists=\(charts.artists.count) genres=\(charts.genres.count)")
        let artist = try load("artist", AurralArtist.self)
        print("AURRAL artist albums=\(artist.albums.count) top=\(artist.topTracks.count) previews=\(artist.topTracks.filter { $0.preview != nil }.count) similar=\(artist.similar.count) images=\(artist.images.count) tags=\(artist.tags.count) active=\(artist.activeFrom ?? "-")")
        let mfy = try load("madeforyou", MadeForYou.self)
        print("AURRAL made-for-you discovery=\(mfy.discovery.count) mixes=\(mfy.mixes.count)")
        let mix = try load("mfplaylist", AurralPlaylist.self)
        print("AURRAL mix tracks=\(mix.tracks.count) owned=\(mix.tracks.filter(\.owned).count)")
        let tracks = try load("rgtracks", [PreviewTrack].self)
        print("AURRAL album tracks=\(tracks.count) previews=\(tracks.filter { $0.preview != nil }.count)")
        let search = try load("search", AurralSearchResults.self)
        print("AURRAL search artists=\(search.artists.count) albums=\(search.albums.count) tracks=\(search.tracks.count)")
        let history = try load("history", AurralActivityPage.self)
        print("AURRAL history items=\(history.items.count) labels=\(Set(history.items.map(\.statusLabel)))")
        let fb = try JSONDecoder().decode([String: [DiscoveryFeedback]].self, from: Data(contentsOf: d.appendingPathComponent("feedback.json")))
        print("AURRAL feedback=\(fb["feedback"]?.count ?? 0) actions=\(Set(fb["feedback"]?.compactMap(\.action?.rawValue) ?? []))")
    }
}
