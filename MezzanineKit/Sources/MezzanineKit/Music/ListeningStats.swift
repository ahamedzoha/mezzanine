import Foundation

/// One listen, as the Stats page counts it. Built from Tautulli's history (exact listened time)
/// or Plex's (the song's length stands in for it).
public struct ListeningPlay: Sendable, Hashable, Codable {
    public var ratingKey: String
    public var title: String
    public var artist: String
    public var album: String
    public var artistKey: String?
    public var albumKey: String?
    /// The album cover's path on the server.
    public var thumb: String?
    public var startedAt: Date
    /// Seconds listened (Tautulli) or the song's length (Plex); 0 when unknown.
    public var seconds: TimeInterval

    public init(ratingKey: String, title: String, artist: String, album: String, artistKey: String? = nil,
                albumKey: String? = nil, thumb: String? = nil, startedAt: Date, seconds: TimeInterval) {
        self.ratingKey = ratingKey
        self.title = title
        // Plex joins several artists with ";" ("A;B"); people write "A, B".
        self.artist = artist.contains(";")
            ? artist.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ")
            : artist
        self.album = album
        self.artistKey = artistKey
        self.albumKey = albumKey
        self.thumb = thumb
        self.startedAt = startedAt
        self.seconds = seconds
    }
}

/// The stretch of time the Stats page looks at.
public enum StatsPeriod: String, Sendable, Hashable, CaseIterable, Identifiable {
    case week, month, year, allTime

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        case .allTime: "All Time"
        }
    }

    /// This week, month or year so far (calendar units, in the Mac's calendar); nil for all time.
    public func interval(containing now: Date, calendar: Calendar = .current) -> DateInterval? {
        switch self {
        case .week: calendar.dateInterval(of: .weekOfYear, for: now)
        case .month: calendar.dateInterval(of: .month, for: now)
        case .year: calendar.dateInterval(of: .year, for: now)
        case .allTime: nil
        }
    }

    /// The span before, cut to as long as this one has run so far (the first 3 days of last
    /// month against the first 3 days of this one), for the comparison line.
    public func previousInterval(before now: Date, calendar: Calendar = .current) -> DateInterval? {
        guard let current = interval(containing: now, calendar: calendar) else { return nil }
        let unit: Calendar.Component = self == .week ? .weekOfYear : self == .month ? .month : .year
        guard let start = calendar.date(byAdding: unit, value: -1, to: current.start),
              let whole = calendar.dateInterval(of: unit, for: start) else { return nil }
        let elapsed = max(0, now.timeIntervalSince(current.start))
        return DateInterval(start: whole.start, duration: min(whole.duration, elapsed))
    }
}

/// An artist, album or song with its count, ranked.
public struct StatsEntry: Sendable, Hashable, Identifiable {
    /// The rating key, or the name when the history had none.
    public var id: String
    public var ratingKey: String?
    public var name: String
    /// The artist for albums and songs.
    public var detail: String?
    public var thumb: String?
    public var plays: Int
    public var seconds: TimeInterval
}

/// A run of days with at least one listen.
public struct ListeningStreak: Sendable, Hashable {
    public var start: Date
    public var end: Date
    public var days: Int
}

/// One day in the listening diary.
public struct DiaryDay: Sendable, Hashable, Identifiable {
    /// Start of the day.
    public var date: Date
    public var plays: Int
    public var seconds: TimeInterval
    /// The albums played that day, most played first.
    public var albums: [StatsEntry]

    public var id: Date { date }
}

/// Everything the Stats page shows for one period.
public struct ListeningSummary: Sendable, Hashable {
    public var plays: Int
    public var seconds: TimeInterval
    /// Listened time in the span before (nil for all time).
    public var previousSeconds: TimeInterval?
    public var daysListened: Int
    public var artistCount: Int
    public var topArtists: [StatsEntry]
    public var topAlbums: [StatsEntry]
    public var topSongs: [StatsEntry]
    /// Seconds per hour of the day, 0…23.
    public var byHour: [TimeInterval]
    /// Seconds per weekday, Sunday first (`Calendar` weekday − 1).
    public var byWeekday: [TimeInterval]
    /// Newest day first.
    public var diary: [DiaryDay]

    public var isEmpty: Bool { plays == 0 }
}

/// A year of listening in a few facts, for the Year in Review cards.
public struct YearInReview: Sendable, Hashable {
    public var year: Int
    public var plays: Int
    public var seconds: TimeInterval
    public var daysListened: Int
    public var topArtists: [StatsEntry]
    public var topAlbums: [StatsEntry]
    public var topSongs: [StatsEntry]
    /// The day with the most listening.
    public var biggestDay: DiaryDay?
    public var longestStreak: ListeningStreak?
    /// Artists whose first listen in the whole history falls in this year.
    public var newArtists: [StatsEntry]
    /// Month (1…12) with the most listening.
    public var topMonth: Int?
    public var firstPlay: ListeningPlay?
}

/// Pure counting over a list of plays (any order). Ties rank by the name, so the page is stable.
public enum ListeningStats {
    public static let topCount = 10

    public static func summary(_ plays: [ListeningPlay], period: StatsPeriod, now: Date = Date(),
                               calendar: Calendar = .current) -> ListeningSummary {
        let interval = period.interval(containing: now, calendar: calendar)
        let inPeriod = interval.map { span in plays.filter { span.contains($0.startedAt) } } ?? plays
        let previous = period.previousInterval(before: now, calendar: calendar).map { span in
            plays.filter { span.contains($0.startedAt) }.reduce(0) { $0 + $1.seconds }
        }
        var byHour = [TimeInterval](repeating: 0, count: 24)
        var byWeekday = [TimeInterval](repeating: 0, count: 7)
        for play in inPeriod {
            let parts = calendar.dateComponents([.hour, .weekday], from: play.startedAt)
            if let hour = parts.hour, (0..<24).contains(hour) { byHour[hour] += play.seconds }
            if let weekday = parts.weekday, (1...7).contains(weekday) { byWeekday[weekday - 1] += play.seconds }
        }
        let diary = self.diary(inPeriod, calendar: calendar)
        return ListeningSummary(
            plays: inPeriod.count,
            seconds: inPeriod.reduce(0) { $0 + $1.seconds },
            previousSeconds: previous,
            daysListened: diary.count,
            artistCount: Set(inPeriod.filter { !isPlaceholderArtist($0.artist) }.map(artistID)).count,
            topArtists: topArtists(inPeriod),
            topAlbums: topAlbums(inPeriod),
            topSongs: topSongs(inPeriod),
            byHour: byHour,
            byWeekday: byWeekday,
            diary: diary)
    }

    /// Compilations' album artist: a placeholder, not someone you listen to.
    static func isPlaceholderArtist(_ name: String) -> Bool {
        ["various artists", "various", "va"].contains(name.trimmingCharacters(in: .whitespaces).lowercased())
    }

    public static func topArtists(_ plays: [ListeningPlay], limit: Int = topCount) -> [StatsEntry] {
        rank(plays.filter { !isPlaceholderArtist($0.artist) }, limit: limit, key: artistID) { play in
            StatsEntry(id: artistID(play), ratingKey: play.artistKey, name: play.artist, detail: nil, thumb: nil, plays: 0, seconds: 0)
        }
    }

    public static func topAlbums(_ plays: [ListeningPlay], limit: Int = topCount) -> [StatsEntry] {
        rank(plays, limit: limit, key: albumID) { play in
            StatsEntry(id: albumID(play), ratingKey: play.albumKey, name: play.album, detail: play.artist, thumb: play.thumb, plays: 0, seconds: 0)
        }
    }

    public static func topSongs(_ plays: [ListeningPlay], limit: Int = topCount) -> [StatsEntry] {
        rank(plays, limit: limit, key: songID) { play in
            StatsEntry(id: songID(play), ratingKey: play.ratingKey.isEmpty ? nil : play.ratingKey, name: play.title,
                       detail: play.artist, thumb: play.thumb, plays: 0, seconds: 0)
        }
    }

    /// Days with listening, newest first.
    public static func diary(_ plays: [ListeningPlay], calendar: Calendar = .current) -> [DiaryDay] {
        let days = Dictionary(grouping: plays) { calendar.startOfDay(for: $0.startedAt) }
        return days.map { date, plays in
            DiaryDay(date: date, plays: plays.count, seconds: plays.reduce(0) { $0 + $1.seconds },
                     albums: topAlbums(plays, limit: .max))
        }
        .sorted { $0.date > $1.date }
    }

    /// Every run of consecutive days with a listen, longest first (the most recent wins a tie).
    public static func streaks(_ plays: [ListeningPlay], calendar: Calendar = .current) -> [ListeningStreak] {
        let days = Set(plays.map { calendar.startOfDay(for: $0.startedAt) }).sorted()
        var runs: [ListeningStreak] = []
        for day in days {
            if var last = runs.last, let next = calendar.date(byAdding: .day, value: 1, to: last.end),
               calendar.isDate(next, inSameDayAs: day) {
                last.end = day
                last.days += 1
                runs[runs.count - 1] = last
            } else {
                runs.append(ListeningStreak(start: day, end: day, days: 1))
            }
        }
        return runs.sorted { $0.days != $1.days ? $0.days > $1.days : $0.end > $1.end }
    }

    /// The run still going: it ends today, or yesterday (today may not have had a listen yet).
    public static func currentStreak(_ plays: [ListeningPlay], now: Date = Date(), calendar: Calendar = .current) -> ListeningStreak? {
        let today = calendar.startOfDay(for: now)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return nil }
        return streaks(plays, calendar: calendar)
            .filter { calendar.isDate($0.end, inSameDayAs: today) || calendar.isDate($0.end, inSameDayAs: yesterday) }
            .max { $0.end < $1.end }
    }

    /// The years the history holds listens in, newest first.
    public static func years(_ plays: [ListeningPlay], calendar: Calendar = .current) -> [Int] {
        Set(plays.map { calendar.component(.year, from: $0.startedAt) }).sorted(by: >)
    }

    public static func yearInReview(_ plays: [ListeningPlay], year: Int, calendar: Calendar = .current) -> YearInReview {
        let inYear = plays.filter { calendar.component(.year, from: $0.startedAt) == year }
        let diary = self.diary(inYear, calendar: calendar)
        // An artist is new when nothing before this year has them.
        let before = Set(plays.filter { calendar.component(.year, from: $0.startedAt) < year }.map(artistID))
        let fresh = inYear.filter { !before.contains(artistID($0)) }
        var months = [Int: TimeInterval]()
        for play in inYear { months[calendar.component(.month, from: play.startedAt), default: 0] += play.seconds }
        return YearInReview(
            year: year,
            plays: inYear.count,
            seconds: inYear.reduce(0) { $0 + $1.seconds },
            daysListened: diary.count,
            topArtists: topArtists(inYear, limit: 5),
            topAlbums: topAlbums(inYear, limit: 5),
            topSongs: topSongs(inYear, limit: 5),
            biggestDay: diary.max { $0.seconds != $1.seconds ? $0.seconds < $1.seconds : $0.date > $1.date },
            longestStreak: streaks(inYear, calendar: calendar).first,
            newArtists: topArtists(fresh, limit: 5),
            topMonth: months.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key,
            firstPlay: inYear.min { $0.startedAt < $1.startedAt })
    }

    // MARK: Ranking

    private static func artistID(_ play: ListeningPlay) -> String { play.artistKey ?? "name:" + play.artist.lowercased() }
    private static func albumID(_ play: ListeningPlay) -> String {
        play.albumKey ?? "name:" + play.artist.lowercased() + "\u{1F}" + play.album.lowercased()
    }
    private static func songID(_ play: ListeningPlay) -> String {
        play.ratingKey.isEmpty ? "name:" + play.artist.lowercased() + "\u{1F}" + play.title.lowercased() : play.ratingKey
    }

    /// Groups by `key`, counts plays and time, ranks by plays, then time, then name. The newest
    /// play names the entry (a renamed album shows its current title).
    private static func rank(_ plays: [ListeningPlay], limit: Int, key: (ListeningPlay) -> String,
                             entry: (ListeningPlay) -> StatsEntry) -> [StatsEntry] {
        var groups: [String: (newest: ListeningPlay, plays: Int, seconds: TimeInterval)] = [:]
        for play in plays {
            let id = key(play)
            if var group = groups[id] {
                group.plays += 1
                group.seconds += play.seconds
                if play.startedAt > group.newest.startedAt { group.newest = play }
                groups[id] = group
            } else {
                groups[id] = (play, 1, play.seconds)
            }
        }
        let ranked = groups.values.map { group -> StatsEntry in
            var made = entry(group.newest)
            made.plays = group.plays
            made.seconds = group.seconds
            return made
        }
        .sorted { a, b in
            if a.plays != b.plays { return a.plays > b.plays }
            if a.seconds != b.seconds { return a.seconds > b.seconds }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return Array(ranked.prefix(limit))
    }
}
