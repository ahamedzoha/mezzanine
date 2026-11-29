import SwiftUI
import MezzanineKit

/// What a music page is narrowed to: the Filter menu's choices, shown as chips under the toolbar.
/// Same grammar as a film library's filters; the values come from the library itself, most common
/// first, each with its count.
struct MusicFilters: Hashable {
    var genre: String?
    var style: String?
    var mood: String?
    var decade: Int?
    var albumType: String?
    var label: String?
    var country: String?
    var quality: AudioQuality.Tier?
    var plays: MusicPlays?

    var isActive: Bool { self != MusicFilters() }

    func apply(to q: inout LibraryQuery) {
        q.genre = genre
        q.style = style
        q.mood = mood
        q.decade = decade
        q.albumType = albumType
        q.label = label
        q.country = country
        q.quality = quality
        q.plays = plays
    }

    /// Labels for the chips row, each with the change that removes it.
    var chips: [(String, (inout MusicFilters) -> Void)] {
        var out: [(String, (inout MusicFilters) -> Void)] = []
        if let genre { out.append((genre, { $0.genre = nil })) }
        if let style { out.append((style, { $0.style = nil })) }
        if let mood { out.append((mood, { $0.mood = nil })) }
        if let decade { out.append(("\(decade)s", { $0.decade = nil })) }
        if let albumType { out.append((Self.typeLabel(albumType), { $0.albumType = nil })) }
        if let label { out.append((label, { $0.label = nil })) }
        if let country { out.append((country, { $0.country = nil })) }
        if let quality { out.append((quality.label, { $0.quality = nil })) }
        if let plays { out.append((plays.label, { $0.plays = nil })) }
        return out
    }

    static func typeLabel(_ raw: String) -> String {
        AlbumType(rawValue: raw)?.sectionTitle ?? raw.capitalized
    }
}

/// The toolbar's Filter menu for a music page: one picker per facet the library has data for.
/// Long lists keep their 40 most common values (the rest are rare enough to search for).
struct MusicFilterMenu: View {
    @Binding var filters: MusicFilters
    let facets: MusicFacets
    /// "artist", "album" or "track": which facets make sense.
    let kind: String
    /// Albums only: show one card for an album's several versions.
    var groupVersions: Binding<Bool>?

    private static let cap = 40

    var body: some View {
        Menu {
            picker("Genre", $filters.genre, facets.genres)
            if kind != "track" { picker("Style", $filters.style, facets.styles) }
            picker("Mood", $filters.mood, facets.moods)
            if kind != "artist" {
                Picker("Decade: \(filters.decade.map { "\($0)s" } ?? "Any")", selection: $filters.decade) {
                    Text("Any").tag(Int?.none)
                    ForEach(facets.decades) { v in Text("\(v.value)s  \(v.count)").tag(Int(v.value)) }
                }
                .pickerStyle(.menu)
                .disabled(facets.decades.isEmpty)
            }
            if kind == "album" {
                Picker("Type: \(filters.albumType.map(MusicFilters.typeLabel) ?? "Any")", selection: $filters.albumType) {
                    Text("Any").tag(String?.none)
                    ForEach(facets.albumTypes) { v in Text("\(MusicFilters.typeLabel(v.value))  \(v.count)").tag(String?.some(v.value)) }
                }
                .pickerStyle(.menu)
                .disabled(facets.albumTypes.isEmpty)
                picker("Label", $filters.label, facets.labels)
            }
            if kind == "artist" { picker("Country", $filters.country, facets.countries) }
            if kind != "artist" {
                Picker("Quality: \(filters.quality?.label ?? "Any")", selection: $filters.quality) {
                    Text("Any").tag(AudioQuality.Tier?.none)
                    ForEach(facets.qualities) { v in
                        if let tier = AudioQuality.Tier(rawValue: v.value) { Text("\(tier.label)  \(v.count)").tag(Optional(tier)) }
                    }
                }
                .pickerStyle(.menu)
                .disabled(facets.qualities.isEmpty)
            }
            Picker("Plays: \(filters.plays?.label ?? "Any")", selection: $filters.plays) {
                Text("Any").tag(MusicPlays?.none)
                ForEach(facets.plays) { v in
                    if let plays = MusicPlays(rawValue: v.value) { Text("\(plays.label)  \(v.count)").tag(Optional(plays)) }
                }
            }
            .pickerStyle(.menu)
            if let groupVersions {
                Divider()
                Toggle("Group Album Versions", isOn: groupVersions)
            }
            if filters.isActive {
                Divider()
                Button("Clear Filters") { filters = MusicFilters() }
            }
        } label: {
            Label("Filter", systemImage: filters.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .help("Filter")
        .accessibilityValue(filters.isActive ? "\(filters.chips.count) active" : "None")
    }

    @ViewBuilder
    private func picker(_ title: String, _ selection: Binding<String?>, _ values: [FacetValue]) -> some View {
        let shown = values.prefix(Self.cap)
        Picker("\(title): \(selection.wrappedValue ?? "Any")", selection: selection) {
            Text("Any").tag(String?.none)
            // A choice past the cap (a chip restored from elsewhere) still shows as chosen.
            if let chosen = selection.wrappedValue, !shown.contains(where: { $0.value == chosen }) {
                Text(chosen).tag(String?.some(chosen))
            }
            ForEach(shown) { v in Text("\(v.value)  \(v.count)").tag(String?.some(v.value)) }
        }
        .pickerStyle(.menu)
        .disabled(values.isEmpty)
    }
}

/// The chips under the toolbar while any music filter is on.
struct MusicFilterChips: View {
    @Binding var filters: MusicFilters

    var body: some View {
        FilterChipRow(chips: filters.chips.map { chip in (chip.0, { chip.1(&filters) }) },
                      clearAll: { filters = MusicFilters() })
    }
}

#if DEBUG
extension MusicFilters {
    /// -MusicFilter "genre=Rock,quality=hiRes,decade=1990,plays=never": a music page opens filtered.
    static var launch: MusicFilters {
        var f = MusicFilters()
        for pair in (UserDefaults.standard.string(forKey: "MusicFilter") ?? "").split(separator: ",") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            switch parts[0] {
            case "genre": f.genre = parts[1]
            case "style": f.style = parts[1]
            case "mood": f.mood = parts[1]
            case "decade": f.decade = Int(parts[1])
            case "type": f.albumType = parts[1]
            case "label": f.label = parts[1]
            case "country": f.country = parts[1]
            case "quality": f.quality = AudioQuality.Tier(rawValue: parts[1])
            case "plays": f.plays = MusicPlays(rawValue: parts[1])
            default: break
            }
        }
        return f
    }
}
#endif
