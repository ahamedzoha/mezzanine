import Foundation
import Testing
@testable import MezzanineKit

@Suite struct RadioPlannerTests {
    func c(_ key: String, _ artist: String, album: String? = nil, weight: Double = 1, distance: Double? = nil) -> RadioCandidate {
        RadioCandidate(ratingKey: key, artist: artist, album: album, weight: weight, distance: distance)
    }
    func r(_ key: String, _ artist: String, album: String? = nil) -> RadioPlanner.Recent {
        RadioPlanner.Recent(ratingKey: key, artist: artist, album: album)
    }

    @Test func dropsHistoryDuplicatesAndFarSongs() {
        let planner = RadioPlanner(maxDistance: 0.5)
        let pool = [c("1", "a"), c("2", "b"), c("2", "b"), c("3", "c", distance: 0.9), c("4", "d", distance: 0.2)]
        let left = planner.eligible(pool, recent: [r("1", "a")])
        #expect(left.map(\.ratingKey) == ["2", "4"])
    }

    @Test func historyWindowOnlyLooksBackSoFar() {
        let planner = RadioPlanner(historyWindow: 2)
        let recent = [r("1", "a"), r("2", "b"), r("3", "c")]
        #expect(planner.eligible([c("1", "a"), c("2", "b")], recent: recent).map(\.ratingKey) == ["1"])
    }

    @Test func spacesTheSameArtist() {
        let planner = RadioPlanner(artistSeparation: 3, albumSeparation: 1)
        let pool = (0..<6).map { c("a\($0)", "a") } + (0..<6).map { c("b\($0)", "b") } + (0..<6).map { c("c\($0)", "c") }
        var gen = SeededGenerator(state: 5)
        let picks = planner.pick(12, from: pool, recent: [], using: &gen)
        #expect(picks.count == 12)
        // Every window of three in a row has three different artists.
        for i in 0..<(picks.count - 2) {
            #expect(Set(picks[i...(i + 2)].map(\.artist)).count == 3)
        }
    }

    @Test func separationCountsTheSongsBefore() {
        let planner = RadioPlanner(artistSeparation: 2, albumSeparation: 1)
        var gen = SeededGenerator(state: 1)
        let picks = planner.pick(1, from: [c("1", "a"), c("2", "b")], recent: [r("0", "a")], using: &gen)
        #expect(picks.map(\.ratingKey) == ["2"])
    }

    @Test func oneArtistStillPlays() {
        let planner = RadioPlanner(artistSeparation: 4)
        var gen = SeededGenerator(state: 9)
        let picks = planner.pick(5, from: (0..<5).map { c("\($0)", "solo") }, recent: [], using: &gen)
        #expect(picks.count == 5)
        #expect(Set(picks.map(\.ratingKey)).count == 5)
    }

    @Test func albumSpacingGivesWayToArtistSpacing() {
        let planner = RadioPlanner(artistSeparation: 2, albumSeparation: 3)
        // The only song by another artist is on the album that just played: artist spacing wins.
        let picks = planner.ordered(1, from: [c("1", "a", album: "x"), c("2", "b", album: "y")],
                                    recent: [r("0", "a", album: "y")])
        #expect(picks.map(\.ratingKey) == ["2"])
    }

    @Test func weightsLeanThePick() {
        let planner = RadioPlanner(artistSeparation: 1, albumSeparation: 1)
        var gen = SeededGenerator(state: 42)
        var heavy = 0
        for _ in 0..<400 {
            let pick = planner.pick(1, from: [c("light", "a", weight: 1), c("heavy", "b", weight: 9)], recent: [], using: &gen)
            if pick.first?.ratingKey == "heavy" { heavy += 1 }
        }
        #expect(heavy > 320 && heavy < 390)
    }

    @Test func zeroWeightsStillPick() {
        var gen = SeededGenerator(state: 2)
        let picks = RadioPlanner().pick(2, from: [c("1", "a", weight: 0), c("2", "b", weight: 0)], recent: [], using: &gen)
        #expect(picks.count == 2)
    }

    @Test func orderedKeepsTheOrderButMovesARepeatArtistBack() {
        let planner = RadioPlanner(artistSeparation: 2, albumSeparation: 1)
        let picks = planner.ordered(4, from: [c("1", "a"), c("2", "a"), c("3", "b"), c("4", "c")], recent: [])
        #expect(picks.map(\.ratingKey) == ["1", "3", "2", "4"])
        let plain = planner.ordered(4, from: [c("1", "a"), c("2", "a"), c("3", "b")], recent: [], spacing: false)
        #expect(plain.map(\.ratingKey) == ["1", "2", "3"])
    }

    @Test func libraryWeights() {
        let base = RadioPlanner.libraryWeight(viewCount: 0, userRating: nil, skipCount: nil)
        #expect(base == 1)
        #expect(RadioPlanner.libraryWeight(viewCount: 7, userRating: nil, skipCount: nil) > base)
        #expect(RadioPlanner.libraryWeight(viewCount: 0, userRating: 10, skipCount: nil) == 2)
        #expect(RadioPlanner.libraryWeight(viewCount: 0, userRating: 2, skipCount: nil) == 0.25)
        #expect(RadioPlanner.libraryWeight(viewCount: 1, userRating: nil, skipCount: 9) < 0.5)
    }

    @Test func distanceWeights() {
        #expect(RadioPlanner.distanceWeight(nil, limit: 0.5) == 1)
        #expect(RadioPlanner.distanceWeight(0, limit: 0.5) == 1)
        #expect(abs(RadioPlanner.distanceWeight(0.5, limit: 0.5) - 0.34) < 0.001)
        #expect(RadioPlanner.distanceWeight(0.25, limit: 0.5) > RadioPlanner.distanceWeight(0.4, limit: 0.5))
    }

    @Test func yearsWrap() {
        #expect(RadioPlanner.nextYear(after: 1990, oldest: 1960, newest: 2024) == 1991)
        #expect(RadioPlanner.nextYear(after: 2024, oldest: 1960, newest: 2024) == 1960)
    }
}

@Suite struct RadioQueueTests {
    func track(_ n: Int, artist: String = "Invented") -> QueuedTrack {
        QueuedTrack(ratingKey: "\(n)", title: "Song \(n)", artist: artist, album: "Album", artistKey: artist, duration: 180, index: n)
    }

    @Test func stationRefillsWhenLow() {
        var q = MusicQueue()
        let ctx = QueueContext(kind: .radio, title: "Radio", station: .library)
        q.start(context: ctx, tracks: (1...5).map { track($0) }, shuffled: false)
        #expect(q.station == .library)
        #expect(!q.needsRadioRefill)          // 4 left
        q.advance()
        #expect(q.needsRadioRefill)           // 3 left
        q.append(contextTracks: (6...17).map { track($0) })
        #expect(!q.needsRadioRefill)
        q.repeatMode = .all
        q.advance(); q.advance(); q.advance(); q.advance(); q.advance(); q.advance(); q.advance(); q.advance(); q.advance(); q.advance()
        #expect(!q.needsRadioRefill)          // repeat stops refills
    }

    @Test func pathAndEchoDontRefill() {
        var q = MusicQueue()
        q.start(context: QueueContext(kind: .radio, title: "Path", station: .path(from: "1", to: "2")), tracks: [track(1)], shuffled: false)
        #expect(!q.needsRadioRefill)
        q.start(context: QueueContext(kind: .album, ratingKey: "A", title: "Album"), tracks: [track(1)], shuffled: false)
        #expect(!q.needsRadioRefill)
        #expect(q.station == nil)
    }

    @Test func continueAsKeepsHistoryAndCurrent() {
        var q = MusicQueue()
        q.start(context: QueueContext(kind: .album, ratingKey: "A", title: "Album"), tracks: (1...2).map { track($0) })
        q.advance()
        #expect(q.needsMoreSimilar)
        let seed = q.current!.ratingKey
        q.continueAs(QueueContext(kind: .radio, title: "More", station: .continuation(seed: seed)), tracks: (3...5).map { track($0) })
        #expect(q.current?.ratingKey == "2")
        #expect(q.history.map(\.ratingKey) == ["1"])
        #expect(q.upNext.map(\.ratingKey) == ["3", "4", "5"])
        #expect(!q.needsMoreSimilar)
        #expect(!q.isPlayingContextInOrder)
        #expect(q.radioRecent.map(\.ratingKey) == ["1", "2", "3", "4", "5"])
    }

    @Test func continueAsOnAnEmptyQueueStartsTheFirst() {
        var q = MusicQueue()
        q.continueAs(QueueContext(kind: .radio, title: "R", station: .library), tracks: [track(1), track(2)])
        #expect(q.current?.ratingKey == "1")
        #expect(q.upNext.map(\.ratingKey) == ["2"])
    }

    @Test func savedQueuesWithoutStationsStillLoad() throws {
        var q = MusicQueue()
        q.start(context: QueueContext(kind: .album, ratingKey: "A", title: "Album"), tracks: [track(1)])
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(q)) as! [String: Any]
        var ctx = json["context"] as! [String: Any]
        ctx.removeValue(forKey: "station")
        json["context"] = ctx
        let old = try JSONDecoder().decode(MusicQueue.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.context?.title == "Album")
        #expect(old.station == nil)
    }

    @Test func stationsRoundTrip() throws {
        let all: [RadioStation] = [.library, .deepCuts, .years(from: 1984), .randomAlbum, .artist(key: "1", name: "A"),
                                   .album(key: "2", name: "B"), .track(key: "3", name: "C"), .drift(seed: "4"), .echo,
                                   .path(from: "5", to: "6"), .continuation(seed: "7")]
        let back = try JSONDecoder().decode([RadioStation].self, from: JSONEncoder().encode(all))
        #expect(back == all)
    }
}

@Suite struct RadioIndexTests {
    func row(_ key: String, kind: String = "track", artistKey: String? = "ar1", album: String? = "al1", year: Int? = nil,
             plays: Int = 0, disc: Int = 1, n: Int = 1) throws -> (PlexMetadata, Data) {
        var object: [String: Any] = ["ratingKey": key, "key": "/library/metadata/\(key)", "type": kind, "title": "T\(key)",
                                     "grandparentTitle": "Artist", "parentTitle": "Album", "viewCount": plays,
                                     "parentIndex": disc, "index": n, "updatedAt": 1]
        if let artistKey { object["grandparentRatingKey"] = artistKey }
        if let album { object["parentRatingKey"] = album }
        if let year { object["parentYear"] = year }
        let json = try JSONSerialization.data(withJSONObject: object)
        return (try JSONDecoder().decode(PlexMetadata.self, from: json), json)
    }

    func index() throws -> LibraryIndex {
        let index = try LibraryIndex()
        try index.upsert([
            try row("100", kind: "album", artistKey: nil, album: nil, year: 1990),
            try row("200", kind: "album", artistKey: nil, album: nil, year: 2005),
            try row("1", album: "100", year: 1990, plays: 3, n: 2),
            try row("2", album: "100", year: 1990, n: 1),
            try row("3", artistKey: "ar2", album: "200", year: 2005, disc: 2, n: 1),
            try row("4", artistKey: nil, album: "200", year: 2005, disc: 1, n: 5),
        ], section: "6")
        return index
    }

    @Test func rowsCarryTheSpacingKeys() throws {
        let rows = try index().radioRows(section: "6").sorted { $0.ratingKey < $1.ratingKey }
        #expect(rows.map(\.ratingKey) == ["1", "2", "3", "4"])
        #expect(rows[0].artist == "ar1" && rows[0].albumKey == "100" && rows[0].viewCount == 3 && rows[0].year == 1990)
        #expect(rows[3].artist == "artist")    // no key: the name, lowercased
        #expect(try index().radioRows(keys: ["3", "100", "9"]).map(\.ratingKey) == ["3"])
    }

    @Test func yearsAndAlbums() throws {
        let idx = try index()
        #expect(try idx.trackYears(section: "6") == 1990...2005)
        #expect(try idx.tracks(section: "6", fromYear: 1995)?.year == 2005)
        #expect(Set(try idx.tracks(section: "6", fromYear: 2006)?.keys ?? []) == ["1", "2"])   // wraps
        #expect(try idx.albumTrackKeys("100") == ["2", "1"])
        #expect(try idx.albumTrackKeys("200") == ["4", "3"])
        #expect(try idx.randomAlbum(section: "6", excluding: ["100"]) == "200")
        #expect(try idx.trackMetadata(["2", "x", "1"]).map(\.ratingKey) == ["2", "1"])
    }
}
