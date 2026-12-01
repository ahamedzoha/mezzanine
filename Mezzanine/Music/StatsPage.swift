import AppKit
import Charts
import SwiftUI
import MezzanineKit

// MARK: - Words

enum StatsFormat {
    /// "42 h", "3 h 20 min", "25 min": listened time, rounded to what matters at that size.
    static func time(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        if hours >= 24 { return "\(hours.formatted()) h" }
        return minutes % 60 == 0 ? "\(hours) h" : "\(hours) h \(minutes % 60) min"
    }

    /// The big figure and its unit, split so the unit can be set smaller: ("42", "hours").
    static func timeFigure(_ seconds: TimeInterval) -> (value: String, unit: String) {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 120 { return (minutes.formatted(), minutes == 1 ? "minute" : "minutes") }
        let hours = Int((seconds / 3600).rounded())
        return (hours.formatted(), "hours")
    }

    static func plays(_ n: Int) -> String { n == 1 ? "1 play" : "\(n.formatted()) plays" }

    /// "Up 12% on last month", "Down 30% on last week", nil when there's nothing to compare.
    static func comparison(_ seconds: TimeInterval, previous: TimeInterval?, period: StatsPeriod) -> String? {
        guard let previous, previous > 60 else { return nil }
        let ratio = seconds / previous
        if ratio >= 2 {
            let times = ratio < 10 ? (ratio * 10).rounded(.down) / 10 : ratio.rounded(.down)
            return "\(times.formatted())× as much as this time \(period == .week ? "last week" : period == .month ? "last month" : "last year")"
        }
        let change = Int(((seconds - previous) / previous * 100).rounded())
        let last = switch period {
        case .week: "last week"
        case .month: "last month"
        case .year: "last year"
        case .allTime: ""
        }
        if abs(change) < 1 { return "About the same as this time \(last)" }
        return change > 0 ? "\(change)% more than this time \(last)" : "\(abs(change))% less than this time \(last)"
    }

    static func periodPhrase(_ period: StatsPeriod) -> String {
        switch period {
        case .week: "this week"
        case .month: "this month"
        case .year: "this year"
        case .allTime: "yet"
        }
    }

    /// "Today", "Yesterday", "Monday 30 November", with the year when it isn't this one.
    static func day(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return date.formatted(sameYear ? .dateTime.weekday(.wide).day().month(.wide)
                                       : .dateTime.weekday(.wide).day().month(.wide).year())
    }

    static func hour(_ hour: Int) -> String {
        let date = Calendar.current.date(from: DateComponents(hour: hour)) ?? Date()
        return date.formatted(.dateTime.hour())
    }

    static func month(_ month: Int) -> String {
        Calendar.current.monthSymbols[max(0, min(11, month - 1))]
    }
}

// MARK: - Page

/// Music ▸ Stats: how much and what you listen to, counted from Tautulli (exact) or the Plex
/// server's history (song lengths). A period picker, four figures, the top artists, albums and
/// songs, when in the day and week you listen, and a diary of each day's albums. Year in Review
/// opens from the header.
struct StatsPage: View {
    let section: PlexLibrarySection
    var contentFocus: FocusState<Bool>.Binding

    @Environment(SessionStore.self) private var session
    @Environment(LibraryStore.self) private var library
    @Environment(ServiceRegistry.self) private var services
    @Environment(ListeningStatsStore.self) private var store
    @Environment(PlaybackCoordinator.self) private var playback

    @AppStorage("stats.period") private var period: StatsPeriod = .month
    @State private var summary: ListeningSummary?
    @State private var current: ListeningStreak?
    @State private var diaryShown = 14
    @State private var reviewYear: Int?

    var body: some View {
        ScrollView {
            if let year = reviewYear {
                YearReviewView(review: ListeningStats.yearInReview(store.plays, year: year),
                               years: ListeningStats.years(store.plays),
                               exact: store.source == .tautulli,
                               year: Binding(get: { year }, set: { reviewYear = $0 }),
                               close: { reviewYear = nil })
            } else {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    header
                    content
                }
                .padding(.top, Theme.Space.l)
                .padding(.bottom, 120)
            }
        }
        #if DEBUG
        .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "StatsScrollBottom") ? .bottom : .top)
        #endif
        .focusable()
        .focusEffectDisabled()
        .focused(contentFocus)
        .navigationTitle(reviewYear.map { "\(String($0)) in Music" } ?? "Stats")
        .navigationSubtitle(section.title)
        .onAppear { playback.roomPalette = .dark }
        .task(id: loadKey) { await store.load(section: section.key, session: session, library: library, services: services) }
        .onChange(of: summaryKey, initial: true) { recount() }
        #if DEBUG
        .onAppear {
            if let p = UserDefaults.standard.string(forKey: "StatsPeriod").flatMap(StatsPeriod.init(rawValue:)) { period = p }
            if let y = UserDefaults.standard.string(forKey: "StatsReview").flatMap(Int.init) { reviewYear = y }
        }
        #endif
    }

    /// Asks again when the profile or the Tautulli choice changes.
    private var loadKey: String {
        [section.key, services.profileID ?? "", services.listeningStats?.config.id.uuidString ?? "plex"].joined(separator: "|")
    }

    private var summaryKey: String { "\(period.rawValue)|\(store.plays.count)|\(store.loadedAt?.timeIntervalSince1970 ?? 0)" }

    private func recount() {
        summary = ListeningStats.summary(store.plays, period: period)
        current = ListeningStats.currentStreak(store.plays)
        diaryShown = 14
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Stats")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(sourceLine)
                        .font(Theme.Typeface.caption)
                        .foregroundStyle(Theme.inkSecondary)
                    if let reason = store.fallbackReason {
                        Text(reason).font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary)
                    }
                }
                Spacer(minLength: Theme.Space.l)
                let years = ListeningStats.years(store.plays)
                if !years.isEmpty {
                    if years.count == 1, let year = years.first {
                        Button("\(String(year)) in Review") { reviewYear = year }
                    } else {
                        Menu("Year in Review") {
                            ForEach(years, id: \.self) { year in
                                Button(String(year)) { reviewYear = year }
                            }
                        }
                        .fixedSize()
                    }
                }
            }
            Picker("Period", selection: $period) {
                ForEach(StatsPeriod.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .padding(.horizontal, Theme.Space.gutter)
    }

    private var sourceLine: String {
        switch store.source {
        case .tautulli: "From Tautulli · the time you really listened"
        case .plex: "From your Plex server’s history · each play counts the song’s length"
        }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        switch store.phase {
        case .failed(let reason) where store.plays.isEmpty:
            message(reason, retry: true)
        case .loading, .idle where store.plays.isEmpty:
            HStack(spacing: Theme.Space.s) {
                ProgressView().controlSize(.small)
                Text("Counting your listening…").foregroundStyle(Theme.inkSecondary)
            }
            .padding(.horizontal, Theme.Space.gutter)
        default:
            if let summary, !summary.isEmpty {
                figures(summary)
                StatsShelf(title: "Top Artists", entries: summary.topArtists, kind: .artist)
                StatsShelf(title: "Top Albums", entries: summary.topAlbums, kind: .album)
                TopSongs(entries: summary.topSongs)
                ListeningRhythm(summary: summary)
                diary(summary.diary)
            } else {
                message("No listening \(StatsFormat.periodPhrase(period)).", retry: false)
            }
        }
    }

    private func message(_ text: String, retry: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(text).font(Theme.Typeface.reading).foregroundStyle(Theme.inkSecondary)
            if retry {
                Button("Try Again") {
                    Task { await store.load(section: section.key, session: session, library: library, services: services, force: true) }
                }
            }
        }
        .padding(.horizontal, Theme.Space.gutter)
    }

    private func figures(_ summary: ListeningSummary) -> some View {
        let time = StatsFormat.timeFigure(summary.seconds)
        let streak = current?.days ?? 0
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Theme.Space.xxl) { figureList(summary, time: time, streak: streak) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .topLeading)], alignment: .leading, spacing: Theme.Space.l) {
                figureList(summary, time: time, streak: streak)
            }
        }
        .padding(.horizontal, Theme.Space.gutter)
    }

    @ViewBuilder private func figureList(_ summary: ListeningSummary, time: (value: String, unit: String), streak: Int) -> some View {
        StatFigure(value: time.value, unit: time.unit,
                   note: StatsFormat.comparison(summary.seconds, previous: summary.previousSeconds, period: period))
        StatFigure(value: summary.plays.formatted(), unit: summary.plays == 1 ? "play" : "plays", note: nil)
        StatFigure(value: summary.artistCount.formatted(), unit: summary.artistCount == 1 ? "artist" : "artists", note: nil)
        StatFigure(value: streak.formatted(), unit: streak == 1 ? "day in a row" : "days in a row",
                   note: streak > 0 ? "Now" : "Listen today to start one")
    }

    @ViewBuilder private func diary(_ days: [DiaryDay]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Diary")
                .font(Theme.Typeface.shelfTitle)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 4)
            ForEach(days.prefix(diaryShown)) { day in
                DiaryRow(day: day)
                Divider().overlay(Theme.rule)
            }
            if days.count > diaryShown {
                Button("Show More Days") { diaryShown += 30 }
                    .padding(.top, Theme.Space.xs)
            }
        }
        .padding(.horizontal, Theme.Space.gutter)
    }
}

// MARK: - Parts

/// A big number in the display face with its unit beside it, and a quiet line under.
struct StatFigure: View {
    let value: String
    let unit: String
    let note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(TitleFont.font(size: 64, weight: 700))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                Text(unit)
                    .font(.system(.title3, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
            }
            Text(note ?? " ")
                .font(Theme.Typeface.cardMeta)
                .foregroundStyle(Theme.inkTertiary)
                .accessibilityHidden(note == nil)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A ranked artist or album: the cover, its name, and its plays. A click opens it; the menu plays it.
private struct StatsCard: View {
    let entry: StatsEntry
    let rank: Int
    let kind: PlexMetadata.Kind
    var width: CGFloat = 150

    @Environment(LibraryStore.self) private var library
    @Environment(AppCommandCenter.self) private var commands
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    /// The library's own item, when it still has it (looked up once, not on every redraw).
    @State private var item: PlexMetadata?

    var body: some View {
        let round = kind == .artist
        VStack(alignment: .leading, spacing: 10) {
            MusicArt(path: item?.posterPath ?? entry.thumb, round: round, pixelWidth: Int(width * 2))
                .shadow(color: .black.opacity(hovering ? 0.6 : 0.3), radius: hovering ? 22 : 8, y: hovering ? 14 : 4)
                .scaleEffect(hovering && !reduceMotion && item != nil ? 1.04 : 1, anchor: .bottom)
                .animation(reduceMotion ? .easeOut(duration: 0.15) : Theme.Motion.lift, value: hovering)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(rank). \(entry.name.isEmpty ? "Unknown" : entry.name)")
                    .font(.system(.callout, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
                Text(([entry.detail].compactMap { $0 } + [StatsFormat.plays(entry.plays)]).joined(separator: " · "))
                    .font(Theme.Typeface.cardMeta)
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if let item { commands.openMusic(item) } }
        .help(([entry.name] + [entry.detail].compactMap { $0 } + [StatsFormat.plays(entry.plays), StatsFormat.time(entry.seconds)]).joined(separator: " · "))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(rank). \(entry.name), \(entry.detail.map { "by \($0), " } ?? "")\(StatsFormat.plays(entry.plays))")
        .accessibilityAddTraits(item != nil ? .isButton : [])
        .accessibilityAction { if let item { commands.openMusic(item) } }
        .contextMenu { if let item { MusicContextMenu(item: item) } }
        .task(id: entry.ratingKey) { item = entry.ratingKey.flatMap { try? library.index?.musicDetail($0) } }
    }
}

private struct StatsShelf: View {
    let title: String
    let entries: [StatsEntry]
    let kind: PlexMetadata.Kind

    var body: some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text(title)
                    .font(Theme.Typeface.shelfTitle)
                    .foregroundStyle(Theme.ink)
                    .padding(.leading, Theme.Space.gutter)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Theme.Space.l) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { offset, entry in
                            StatsCard(entry: entry, rank: offset + 1, kind: kind)
                        }
                    }
                    .padding(.horizontal, Theme.Space.gutter)
                    .padding(.vertical, Theme.Space.m)
                }
                .scrollIndicators(.never)
                .scrollClipDisabled()
                .padding(.vertical, -Theme.Space.m)
            }
        }
    }
}

/// The top songs as numbered rows, two columns when there's room. Double-click plays.
private struct TopSongs: View {
    let entries: [StatsEntry]

    var body: some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("Top Songs")
                    .font(Theme.Typeface.shelfTitle)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: Theme.Space.xl, alignment: .leading)],
                          alignment: .leading, spacing: 4) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { offset, entry in
                        TopSongRow(entry: entry, rank: offset + 1)
                    }
                }
            }
            .padding(.horizontal, Theme.Space.gutter)
        }
    }
}

private struct TopSongRow: View {
    let entry: StatsEntry
    let rank: Int

    @Environment(LibraryStore.self) private var library
    @Environment(MusicActions.self) private var actions
    @State private var hovering = false

    @State private var item: PlexMetadata?

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Text("\(rank)")
                .font(Theme.Typeface.caption)
                .foregroundStyle(Theme.inkTertiary)
                .frame(width: 22, alignment: .trailing)
            MusicArt(path: item?.posterPath ?? item?.parentThumb ?? entry.thumb, pixelWidth: 80, radius: 4)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(MusicFormat.songTitle(entry.name))
                    .font(.system(.body, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(entry.detail ?? "")
                    .font(Theme.Typeface.cardMeta)
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.s)
            Text(StatsFormat.plays(entry.plays))
                .font(Theme.Typeface.cardMeta)
                .foregroundStyle(Theme.inkSecondary)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(hovering ? Theme.raised : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { if let item { actions.play(item) } }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(rank). \(entry.name), by \(entry.detail ?? "unknown artist"), \(StatsFormat.plays(entry.plays))")
        .accessibilityAction(named: "Play") { if let item { actions.play(item) } }
        .contextMenu { if let item { MusicContextMenu(item: item) } }
        .task(id: entry.ratingKey) { item = entry.ratingKey.flatMap { try? library.index?.musicDetail($0) } }
    }
}

/// When you listen: time by hour of the day and by weekday.
private struct ListeningRhythm: View {
    let summary: ListeningSummary

    private var weekdays: [(name: String, seconds: TimeInterval)] {
        let calendar = Calendar.current
        let symbols = calendar.shortWeekdaySymbols
        // In the week order of the Mac's region.
        return (0..<7).map { offset in
            let index = (calendar.firstWeekday - 1 + offset) % 7
            return (symbols[index], summary.byWeekday[index])
        }
    }

    private var peakHour: Int? {
        guard let max = summary.byHour.max(), max > 0 else { return nil }
        return summary.byHour.firstIndex(of: max)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("When You Listen")
                .font(Theme.Typeface.shelfTitle)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            if let peakHour {
                Text("Most often around \(StatsFormat.hour(peakHour))")
                    .font(Theme.Typeface.cardMeta)
                    .foregroundStyle(Theme.inkTertiary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Theme.Space.xxl) { hours.frame(width: 520); days.frame(width: 260) }
                VStack(alignment: .leading, spacing: Theme.Space.l) { hours; days }
            }
            .padding(.top, Theme.Space.s)
        }
        .padding(.horizontal, Theme.Space.gutter)
    }

    private var hours: some View {
        // Hours as names: a band axis gives each bar its width (a number axis drew none).
        Chart(Array(summary.byHour.enumerated()), id: \.offset) { hour, seconds in
            BarMark(x: .value("Hour", String(hour)), y: .value("Minutes", seconds / 60), width: .ratio(0.7))
                .foregroundStyle(hour == peakHour ? Theme.lilac : Theme.inkTertiary)
                .accessibilityLabel(StatsFormat.hour(hour))
                .accessibilityValue(StatsFormat.time(seconds))
        }
        .chartXScale(domain: (0..<24).map(String.init))
        .chartXAxis {
            // Every hour gets a mark (a band axis ignores a shorter list); only every sixth is labelled.
            AxisMarks(values: (0..<24).map(String.init)) { value in
                if let h = value.as(String.self).flatMap(Int.init), h % 6 == 0 {
                    AxisValueLabel { Text(StatsFormat.hour(h)).fixedSize() }
                }
            }
        }
        .chartYAxis(.hidden)
        .frame(height: 120)
        .accessibilityLabel("Listening by hour of the day")
    }

    private var days: some View {
        let peak = weekdays.map(\.seconds).max() ?? 0
        return Chart(weekdays, id: \.name) { day in
            BarMark(x: .value("Day", day.name), y: .value("Minutes", day.seconds / 60), width: .ratio(0.6))
                .foregroundStyle(day.seconds == peak && peak > 0 ? Theme.lilac : Theme.inkTertiary)
                .accessibilityValue(StatsFormat.time(day.seconds))
        }
        .chartYAxis(.hidden)
        .frame(height: 120)
        .accessibilityLabel("Listening by day of the week")
    }
}

/// One day: its name, time listened, and the covers of the albums played, most played first.
private struct DiaryRow: View {
    let day: DiaryDay

    @Environment(LibraryStore.self) private var library
    @Environment(AppCommandCenter.self) private var commands

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: 2) {
                Text(StatsFormat.day(day.date))
                    .font(.system(.body, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text("\(StatsFormat.time(day.seconds)) · \(StatsFormat.plays(day.plays))")
                    .font(Theme.Typeface.cardMeta)
                    .foregroundStyle(Theme.inkTertiary)
            }
            .frame(width: 220, alignment: .leading)
            .accessibilityElement(children: .combine)
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(day.albums) { album in
                        Button {
                            if let key = album.ratingKey, (try? library.index?.musicDetail(key)) != nil { commands.openMusic(key, .album) }
                        } label: {
                            AlbumCover(key: album.ratingKey, fallback: album.thumb)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .help("\(album.name) · \(album.detail ?? "") · \(StatsFormat.plays(album.plays))")
                        .accessibilityLabel("\(album.name), by \(album.detail ?? "unknown artist"), \(StatsFormat.plays(album.plays))")
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(.vertical, 6)
    }
}

/// An album's cover from the library (looked up once), else the path the history gave.
private struct AlbumCover: View {
    let key: String?
    let fallback: String?
    @Environment(LibraryStore.self) private var library
    @State private var path: String?
    @State private var looked = false

    var body: some View {
        MusicArt(path: looked ? (path ?? fallback) : fallback, pixelWidth: 100, radius: 4)
            .task(id: key) {
                path = key.flatMap { try? library.index?.musicDetail($0) }?.posterPath
                looked = true
            }
    }
}
