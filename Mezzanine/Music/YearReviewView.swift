import AppKit
import SwiftUI
import UniformTypeIdentifiers
import MezzanineKit

/// A year of listening as a few large cards: the time, the top artist, album and song, the
/// biggest day, the longest run of days, new artists and the busiest month. Save Image… writes a
/// words-only poster of the same facts (no cover art, so it can be shared anywhere).
struct YearReviewView: View {
    let review: YearInReview
    let years: [Int]
    let exact: Bool
    @Binding var year: Int
    let close: () -> Void

    @State private var saveError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            HStack(alignment: .firstTextBaseline) {
                Button(action: close) { Label("Stats", systemImage: "chevron.left") }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if years.count > 1 {
                    Picker("Year", selection: $year) {
                        ForEach(years, id: \.self) { Text(String($0)).tag($0) }
                    }
                    .fixedSize()
                }
                Button("Save Image…", action: saveImage)
            }
            .padding(.horizontal, Theme.Space.gutter)

            VStack(alignment: .leading, spacing: 4) {
                Text(String(review.year))
                    .font(TitleFont.font(size: 120, weight: 800))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(headline)
                    .font(Theme.Typeface.reading)
                    .foregroundStyle(Theme.inkSecondary)
                if let saveError { Text(saveError).font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkTertiary) }
            }
            .padding(.horizontal, Theme.Space.gutter)

            if review.plays == 0 {
                Text("No listening in \(String(review.year)).")
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.horizontal, Theme.Space.gutter)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: Theme.Space.l, alignment: .topLeading)],
                          alignment: .leading, spacing: Theme.Space.l) {
                    ForEach(cards, id: \.title) { card in
                        ReviewCard(card: card)
                    }
                }
                .padding(.horizontal, Theme.Space.gutter)
            }
        }
        .padding(.top, Theme.Space.l)
        .padding(.bottom, 120)
    }

    private var headline: String {
        guard review.plays > 0 else { return "" }
        let time = StatsFormat.time(review.seconds)
        let days = review.daysListened == 1 ? "1 day" : "\(review.daysListened) days"
        return "\(time) of music over \(days), \(StatsFormat.plays(review.plays))" + (exact ? "." : ", counting each song’s length.")
    }

    struct Card {
        let title: String
        let value: String
        let detail: String?
        var art: String?
        /// The album or song, to find its cover in the library.
        var key: String?
        var round = false
        var list: [String] = []
    }

    var cards: [Card] {
        var out: [Card] = []
        if let artist = review.topArtists.first {
            out.append(Card(title: "Top Artist", value: artist.name, detail: "\(StatsFormat.plays(artist.plays)) · \(StatsFormat.time(artist.seconds))",
                            round: true, list: review.topArtists.dropFirst().map(\.name)))
        }
        if let album = review.topAlbums.first {
            out.append(Card(title: "Top Album", value: album.name, detail: [album.detail, StatsFormat.plays(album.plays)].compactMap { $0 }.joined(separator: " · "),
                            art: album.thumb, key: album.ratingKey, list: review.topAlbums.dropFirst().map(\.name)))
        }
        if let song = review.topSongs.first {
            out.append(Card(title: "Top Song", value: MusicFormat.songTitle(song.name),
                            detail: [song.detail, StatsFormat.plays(song.plays)].compactMap { $0 }.joined(separator: " · "),
                            art: song.thumb, key: song.ratingKey, list: review.topSongs.dropFirst().map { MusicFormat.songTitle($0.name) }))
        }
        if let day = review.biggestDay {
            out.append(Card(title: "Biggest Day", value: StatsFormat.time(day.seconds),
                            detail: day.date.formatted(.dateTime.weekday(.wide).day().month(.wide)) + " · " + StatsFormat.plays(day.plays)))
        }
        if let streak = review.longestStreak, streak.days > 1 {
            out.append(Card(title: "Longest Run", value: "\(streak.days) days in a row",
                            detail: "\(streak.start.formatted(.dateTime.day().month())) to \(streak.end.formatted(.dateTime.day().month()))"))
        }
        if let month = review.topMonth {
            out.append(Card(title: "Busiest Month", value: StatsFormat.month(month), detail: nil))
        }
        if !review.newArtists.isEmpty, years.contains(where: { $0 < review.year }) {
            out.append(Card(title: "New to You", value: review.newArtists[0].name, detail: "First heard this year",
                            list: review.newArtists.dropFirst().map(\.name)))
        }
        if let first = review.firstPlay {
            out.append(Card(title: "First Song of the Year", value: MusicFormat.songTitle(first.title),
                            detail: [first.artist, first.startedAt.formatted(.dateTime.day().month())].filter { !$0.isEmpty }.joined(separator: " · ")))
        }
        return out
    }

    // MARK: Save Image

    private func saveImage() {
        saveError = nil
        let renderer = ImageRenderer(content: ReviewPoster(review: review, cards: cards, headline: headline))
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            saveError = "Couldn’t draw the image."
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(String(review.year)) in Music.png"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do { try png.write(to: url) } catch { saveError = "Couldn’t save the image: \(error.localizedDescription)" }
        }
    }
}

private struct ReviewCard: View {
    let card: YearReviewView.Card
    @Environment(LibraryStore.self) private var library

    /// The library's cover first: history rows often carry none.
    private var art: String? {
        card.key.flatMap { try? library.index?.musicDetail($0) }?.posterPath ?? card.art
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 6) {
                Text(card.title.uppercased())
                    .font(.system(.caption, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(Theme.lilac)
                Text(card.value)
                    .font(TitleFont.font(size: 40, weight: 700))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                if let detail = card.detail {
                    Text(detail).font(Theme.Typeface.cardMeta).foregroundStyle(Theme.inkSecondary).lineLimit(2)
                }
                if !card.list.isEmpty {
                    Text(card.list.enumerated().map { "\($0.offset + 2). \($0.element)" }.joined(separator: "\n"))
                        .font(Theme.Typeface.cardMeta)
                        .foregroundStyle(Theme.inkTertiary)
                        .lineLimit(4)
                        .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
            if card.key != nil || card.art != nil, let art {
                MusicArt(path: art, pixelWidth: 200, radius: 8)
                    .frame(width: 84, height: 84)
                    .accessibilityHidden(true)
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous).fill(Theme.raised))
        .accessibilityElement(children: .combine)
    }
}

/// The shareable picture: the same facts in words, 1080 × 1350 pixels (540 × 675 points at 2×), on graphite.
private struct ReviewPoster: View {
    let review: YearInReview
    let cards: [YearReviewView.Card]
    let headline: String

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text(String(review.year))
                .font(TitleFont.font(size: 150, weight: 800))
                .foregroundStyle(Theme.ink)
            Text(headline)
                .font(.system(size: 22))
                .foregroundStyle(Theme.ink.opacity(0.7))
            ForEach(cards.prefix(6), id: \.title) { card in
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.title.uppercased())
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(1.4)
                        .foregroundStyle(Theme.lilac)
                    Text(card.value)
                        .font(TitleFont.font(size: 44, weight: 700))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if let detail = card.detail {
                        Text(detail).font(.system(size: 17)).foregroundStyle(Theme.ink.opacity(0.6)).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            Text("Mezzanine")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.ink.opacity(0.45))
        }
        .padding(64)
        .frame(width: 540, height: 675, alignment: .topLeading)
        .background(Theme.graphite)
        .environment(\.colorScheme, .dark)
    }
}
