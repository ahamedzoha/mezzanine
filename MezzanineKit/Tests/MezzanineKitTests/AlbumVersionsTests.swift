import Testing
@testable import MezzanineKit

@Suite struct AlbumVersionsTests {
    func album(_ key: String, _ title: String, artist: String = "a1", songs: Int = 10, lossless: Int = 0, added: Double = 0) -> AlbumVersions.Album {
        AlbumVersions.Album(ratingKey: key, artistKey: artist, title: title, songs: songs, losslessSongs: lossless, addedAt: added)
    }

    @Test func editionsOfOneAlbumGroup() {
        let v = AlbumVersions.grouping([
            album("1", "Invented Hours"),
            album("2", "Invented Hours (Deluxe Edition)", songs: 14),
            album("3", "Invented Hours [2019 Remaster]"),
            album("4", "Other Hours"),
            album("5", "Invented Hours", artist: "a2"),
        ])
        #expect(v.groups.count == 1)
        // The most songs leads.
        #expect(v.groups[0].first == "2")
        #expect(Set(v.groups[0]) == ["1", "2", "3"])
        #expect(v.hidden == ["1", "3"])
        #expect(v.group(of: "4") == nil)
    }

    @Test func tiesGoToLosslessThenTheFirstAdded() {
        let lossless = AlbumVersions.grouping([album("1", "Same"), album("2", "Same", lossless: 10)])
        #expect(lossless.groups == [["2", "1"]])
        let older = AlbumVersions.grouping([album("1", "Same", added: 200), album("2", "Same", added: 100)])
        #expect(older.groups == [["2", "1"]])
    }

    @Test func untitledAlbumsNeverGroup() {
        #expect(AlbumVersions.grouping([album("1", ""), album("2", "")]).groups.isEmpty)
    }
}
