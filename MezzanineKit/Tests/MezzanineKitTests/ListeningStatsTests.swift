import Foundation
import Testing
@testable import MezzanineKit

/// Invented artists, albums and songs only (public repo).
@Suite struct ListeningStatsTests {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }()

    /// 2026-06-15 (a Monday) at `hour`, plus `day` days.
    static func date(_ day: Int, hour: Int = 20, month: Int = 6, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: 15 + day, hour: hour))!
    }

    static func play(_ song: String, _ artist: String = "The Harbour Lights", album: String = "Low Tide Hours",
                     at date: Date, seconds: TimeInterval = 200) -> ListeningPlay {
        ListeningPlay(ratingKey: "k-" + song, title: song, artist: artist, album: album,
                      artistKey: "a-" + artist, albumKey: "al-" + album, startedAt: date, seconds: seconds)
    }

    @Test func ranksByPlaysThenTime() {
        let plays = [
            Self.play("One", at: Self.date(0)), Self.play("One", at: Self.date(1)),
            Self.play("Two", "Quiet Orbit", album: "Static Bloom", at: Self.date(0), seconds: 900),
            Self.play("Three", "Quiet Orbit", album: "Static Bloom", at: Self.date(0), seconds: 100),
        ]
        let songs = ListeningStats.topSongs(plays)
        #expect(songs.map(\.name) == ["One", "Two", "Three"])
        #expect(songs[0].plays == 2 && songs[0].seconds == 400)
        let artists = ListeningStats.topArtists(plays)
        // Both have two plays; Quiet Orbit has more time.
        #expect(artists.map(\.name) == ["Quiet Orbit", "The Harbour Lights"])
        #expect(ListeningStats.topAlbums(plays).first?.detail == "Quiet Orbit")
    }

    @Test func summaryKeepsToThePeriod() {
        let now = Self.date(2, hour: 12)   // Wednesday
        let plays = [
            Self.play("This week", at: Self.date(0, hour: 8)),
            Self.play("This week too", at: Self.date(2, hour: 8), seconds: 100),
            Self.play("Last week", at: Self.date(-7, hour: 9), seconds: 50),
            Self.play("Later last week", at: Self.date(-3), seconds: 70),
            Self.play("Last year", at: Self.date(0, year: 2025)),
        ]
        let week = ListeningStats.summary(plays, period: .week, now: now, calendar: Self.calendar)
        #expect(week.plays == 2 && week.seconds == 300)
        #expect(week.previousSeconds == 50)
        #expect(week.daysListened == 2)
        #expect(week.byHour[8] == 300)
        #expect(week.diary.first?.date == Self.calendar.startOfDay(for: Self.date(2)))
        let all = ListeningStats.summary(plays, period: .allTime, now: now, calendar: Self.calendar)
        #expect(all.plays == 5 && all.previousSeconds == nil)
        #expect(ListeningStats.summary([], period: .month, now: now, calendar: Self.calendar).isEmpty)
    }

    @Test func streaks() {
        let days = [0, 1, 2, 5, 6, 9, 10, 11]
        let plays = days.map { Self.play("S\($0)", at: Self.date($0)) } + [Self.play("again", at: Self.date(1, hour: 9))]
        let runs = ListeningStats.streaks(plays, calendar: Self.calendar)
        // Two runs of three: the later one first.
        #expect(runs.map(\.days) == [3, 3, 2])
        #expect(runs[0].start == Self.calendar.startOfDay(for: Self.date(9)))
        let current = ListeningStats.currentStreak(plays, now: Self.date(12, hour: 10), calendar: Self.calendar)
        #expect(current?.days == 3)
        #expect(ListeningStats.currentStreak(plays, now: Self.date(14), calendar: Self.calendar) == nil)
    }

    @Test func yearInReview() {
        let plays = [
            Self.play("Old", "Quiet Orbit", at: Self.date(0, year: 2025)),
            Self.play("A", "Quiet Orbit", at: Self.date(0, month: 3)),
            Self.play("B", "Paper Comets", album: "Night Ferry", at: Self.date(0, month: 6), seconds: 600),
            Self.play("C", "Paper Comets", album: "Night Ferry", at: Self.date(0, hour: 21, month: 6), seconds: 600),
            Self.play("D", "Paper Comets", album: "Night Ferry", at: Self.date(1, month: 6)),
        ]
        let review = ListeningStats.yearInReview(plays, year: 2026, calendar: Self.calendar)
        #expect(review.plays == 4)
        #expect(review.topArtists.first?.name == "Paper Comets")
        #expect(review.newArtists.map(\.name) == ["Paper Comets"])
        #expect(review.topMonth == 6)
        #expect(review.biggestDay?.seconds == 1200)
        #expect(review.longestStreak?.days == 2)
        #expect(review.firstPlay?.title == "A")
        #expect(ListeningStats.years(plays, calendar: Self.calendar) == [2026, 2025])
    }

    @Test func missingKeysGroupByName() {
        let plays = [
            ListeningPlay(ratingKey: "", title: "Gone", artist: "Lost Signal", album: "Ether", startedAt: Self.date(0), seconds: 10),
            ListeningPlay(ratingKey: "", title: "gone", artist: "lost signal", album: "ether", startedAt: Self.date(1), seconds: 10),
        ]
        #expect(ListeningStats.topSongs(plays).first?.plays == 2)
        #expect(ListeningStats.topAlbums(plays).count == 1)
        // The newest play names it.
        #expect(ListeningStats.topArtists(plays).first?.name == "lost signal")
    }
}

extension ListeningStatsTests {
    @Test func joinsSeveralArtists() {
        let play = ListeningPlay(ratingKey: "1", title: "T", artist: "North Wind;South Sea; East Hill", album: "A",
                                 startedAt: Self.date(0), seconds: 1)
        #expect(play.artist == "North Wind, South Sea, East Hill")
    }

    @Test func leavesOutCompilationArtist() {
        let plays = [Self.play("X", "Various Artists", album: "Harbour Mixtape", at: Self.date(0)), Self.play("Y", at: Self.date(0))]
        #expect(ListeningStats.topArtists(plays).map(\.name) == ["The Harbour Lights"])
        #expect(ListeningStats.topAlbums(plays).count == 2)
    }
}
