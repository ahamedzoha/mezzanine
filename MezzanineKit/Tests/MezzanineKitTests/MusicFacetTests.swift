import Foundation
import Testing
@testable import MezzanineKit

@Suite struct MusicFacetTests {
    let base = MusicIndexTests()

    func index(detail: Bool = false) throws -> LibraryIndex {
        let index = try LibraryIndex()
        try index.upsert(try base.rows("music-listing"), section: "6")
        if detail { try index.storeMusicDetail(try base.rows("music-detail")) }
        return index
    }

    func keys(_ index: LibraryIndex, _ kinds: [String], _ change: (inout LibraryQuery) -> Void) throws -> [String] {
        var q = LibraryQuery(section: "6", kinds: kinds)
        change(&q)
        #expect(q.hasFilters)
        return try index.items(q).map(\.ratingKey)
    }

    @Test func facetsCountTheirKind() throws {
        let index = try index()
        let albums = try index.musicFacets(section: "6", kind: "album")
        #expect(albums.genres == [FacetValue("Indie", 1)])
        #expect(albums.labels == [FacetValue("Sample Records", 1)])
        #expect(albums.decades == [FacetValue("2010", 1)])
        // The album's only song is FLAC (16-bit until the detail pass says otherwise).
        #expect(albums.qualities == [FacetValue("lossless", 1)])
        #expect(albums.plays == [FacetValue("played", 1)])
        let artists = try index.musicFacets(section: "6", kind: "artist")
        #expect(artists.countries == [FacetValue("Exampleland", 1)])
        #expect(artists.labels.isEmpty)
    }

    @Test func qualityFollowsTheSongs() throws {
        let index = try index(detail: true)
        // The detail pass says 24-bit / 96 kHz: hi-res, for the song, its album and its artist.
        #expect(try keys(index, ["track"]) { $0.quality = .hiRes } == ["9003"])
        #expect(try keys(index, ["album"]) { $0.quality = .hiRes } == ["9002"])
        #expect(try keys(index, ["artist"]) { $0.quality = .hiRes } == ["9001"])
        #expect(try keys(index, ["album"]) { $0.quality = .lossless }.isEmpty)
        #expect(try keys(index, ["track"]) { $0.quality = .lossy }.isEmpty)
    }

    @Test func playsAndTagsFilter() throws {
        let index = try index()
        #expect(try keys(index, ["album"]) { $0.plays = .played } == ["9002"])
        #expect(try keys(index, ["album"]) { $0.plays = .never }.isEmpty)
        #expect(try keys(index, ["artist"]) { $0.country = "Exampleland" } == ["9001"])
        #expect(try keys(index, ["album"]) { $0.label = "Sample Records" } == ["9002"])
        #expect(try keys(index, ["album"]) { $0.label = "Other" }.isEmpty)
    }

    @Test func trackTierSQLMatchesAudioQuality() throws {
        let index = try LibraryIndex()
        try index.upsert(try base.rows("music-listing"), section: "6")
        for (codec, depth, rate) in [("mp3", 16, 44_100), ("flac", 16, 44_100), ("flac", 24, 44_100), ("alac", 16, 96_000), ("pcm_s24le", 24, 48_000)] {
            let tier = AudioQuality(codec: codec, bitDepth: depth, samplingRate: rate).tier
            try index.pool.write { db in
                try db.execute(sql: "UPDATE item SET audioCodec = ?, bitDepth = ?, samplingRate = ? WHERE ratingKey = '9003'",
                               arguments: [codec, depth, rate])
            }
            #expect(try keys(index, ["track"]) { $0.quality = tier } == ["9003"], "\(codec) \(depth) \(rate)")
        }
    }
}
