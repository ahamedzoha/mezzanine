import Foundation
import Testing
@testable import MezzanineKit

@Suite struct SmartMixTests {
    let base = MusicIndexTests()

    func songs(_ conditions: [SmartCondition], detail: Bool = true) throws -> [String] {
        let index = try LibraryIndex()
        try index.upsert(try base.rows("music-listing"), section: "6")
        if detail { try index.storeMusicDetail(try base.rows("music-detail")) }
        return try index.items(SmartRule(sections: ["6"], kinds: ["track"], conditions: conditions, limit: 0)).map(\.ratingKey)
    }

    @Test func artistLabelAndQuality() throws {
        #expect(try songs([.artist("the example band")]) == ["9003"])
        #expect(try songs([.artist("Guest Singer")]) == ["9003"])
        #expect(try songs([.artist("Nobody")]).isEmpty)
        #expect(try songs([.label("Sample Records"), .quality(.hiRes)]) == ["9003"])
        #expect(try songs([.quality(.lossy)]).isEmpty)
    }

    @Test func playsAndRecency() throws {
        // The song was last played in 2023 (fixture), three times.
        #expect(try songs([.plays(.played)]) == ["9003"])
        #expect(try songs([.playedWithin(days: 30)]).isEmpty)
        #expect(try songs([.notPlayedFor(days: 180)]) == ["9003"])
    }

    @Test func moodsAndTypesFallBackToTheAlbum() throws {
        #expect(try songs([.mood("Mellow"), .style("Dream Pop")]) == ["9003"])
        #expect(try songs([.albumType("live")]) == ["9003"])
        #expect(try songs([.albumType("single")]).isEmpty)
    }

    @Test func incompleteRulesMatchEverything() throws {
        #expect(try songs([.mood(""), .artist(" ")]) == ["9003"])
    }

    @Test func musicFieldsRoundTrip() throws {
        for field in SmartCondition.Field.music {
            let condition = field.defaultCondition
            #expect(condition.field == field)
            let data = try JSONEncoder().encode(condition)
            #expect(try JSONDecoder().decode(SmartCondition.self, from: data) == condition)
        }
        #expect(SmartCondition.minStars(4).label == "4 stars or more")
        #expect(SmartCondition.notPlayedFor(days: 365).label == "Not played in a year")
    }
}
