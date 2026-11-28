import SwiftUI
import MezzanineKit

/// Lyrics lookups, app-wide: Plex's lyric stream first, then LRCLIB while Settings ▸ Music ▸
/// Lyrics allows it (on by default). Answers are cached under Caches/Lyrics. Lyrics never reach a
/// log: Debug builds print only where an answer came from and how many lines it has.
@MainActor
enum LyricsService {
    static let lookupsKey = "lyricsLookups"

    static let finder: LyricsFinder = {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1"
        let client = LRCLIBClient(userAgent: "Mezzanine/\(version) (https://github.com/ahamedzoha/mezzanine)")
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return LyricsFinder(client: client, directory: caches.appendingPathComponent("Lyrics", isDirectory: true))
    }()

    /// Settings ▸ Music ▸ Lyrics: online lookups. DEBUG `-LyricsSource plex|lrclib|none` overrides.
    static var lookupsOn: Bool {
        #if DEBUG
        if let source = UserDefaults.standard.string(forKey: "LyricsSource") { return source == "lrclib" }
        #endif
        return UserDefaults.standard.object(forKey: lookupsKey) as? Bool ?? true
    }

    static var plexOn: Bool {
        #if DEBUG
        if let source = UserDefaults.standard.string(forKey: "LyricsSource") { return source != "none" }
        #endif
        return true
    }
}

/// What the room knows about the playing song beyond the queue: its album's colours, its file
/// quality, and its lyrics. Loaded per song; an answer for a song that is no longer playing is
/// dropped.
@MainActor
@Observable
final class RoomData {
    enum LyricsState: Equatable {
        case idle, looking, found(Lyrics), instrumental, none, off
    }

    private(set) var trackID: UUID?
    private(set) var palette: RoomPalette = .dark
    private(set) var lyrics: LyricsState = .idle

    var timedLyrics: Lyrics? {
        if case .found(let l) = lyrics, l.isTimed { return l }
        return nil
    }

    func load(_ track: QueuedTrack?, session: SessionStore, library: LibraryStore?) async {
        guard let track else {
            trackID = nil
            lyrics = .idle
            return
        }
        guard track.id != trackID else { return }
        trackID = track.id
        lyrics = .looking
        if let key = track.albumKey, let cached = library?.index.flatMap({ try? $0.item(key) })?.metadata(),
           let palette = RoomPalette(cached.ultraBlur) {
            self.palette = palette
        }
        guard let client = session.client else { lyrics = .none; return }
        // The album's colours when the index didn't have them, and the song's lyric stream.
        let keys = [track.ratingKey] + (track.albumKey.map { [$0] } ?? [])
        let detail = (try? await client.musicMetadata(keys: keys)) ?? []
        guard trackID == track.id else { return }
        if let album = detail.first(where: { $0.ratingKey == track.albumKey }), let palette = RoomPalette(album.ultraBlur) {
            self.palette = palette
        }
        let stream = detail.first { $0.ratingKey == track.ratingKey }?
            .media.flatMap(\.parts).flatMap(\.streams).first { $0.streamType == .lyrics && $0.key != nil }
        let plex: LyricsFinder.PlexLookup? = if LyricsService.plexOn, let key = stream?.key {
            { try await client.lyrics(streamKey: key, format: stream?.format ?? stream?.codec ?? "lrc") }
        } else { nil }
        let lookups = LyricsService.lookupsOn
        let query = LyricsQuery(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
        let answer = await LyricsService.finder.lyrics(for: query, plex: plex, useLRCLIB: lookups)
        guard trackID == track.id else { return }
        switch answer {
        case .lyrics(let found): lyrics = .found(found)
        case .instrumental: lyrics = .instrumental
        case .none: lyrics = lookups || stream != nil ? .none : .off
        }
        #if DEBUG
        let summary = switch answer {
        case .lyrics(let l): "\(l.provider ?? "?") \(l.isTimed ? "timed" : "plain") \(l.lines.count) lines"
        case .instrumental: "instrumental"
        case .none: "none"
        }
        print("LYRICS \(summary)")
        #endif
    }
}
