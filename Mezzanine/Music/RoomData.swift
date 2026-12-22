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

    /// Timing checks of timed lyrics against the song's downloaded file (`LyricsFit`), kept
    /// beside the lyrics cache.
    static let timing: LyricsFitStore = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return LyricsFitStore(file: caches.appendingPathComponent("Lyrics", isDirectory: true).appendingPathComponent("Timing.json"))
    }()

    /// DEBUG `-LyricsFit off` shows timed lyrics as found, unchecked.
    static var timingCheckOn: Bool {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "LyricsFit") == "off" { return false }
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
    /// The lyrics were timed for another recording of the song (`LyricsFit`): they show plain.
    private(set) var timedForAnotherVersion = false

    var timedLyrics: Lyrics? {
        if case .found(let l) = lyrics, l.isTimed { return l }
        return nil
    }

    func load(_ track: QueuedTrack?, session: SessionStore, library: LibraryStore?, music: MusicSession) async {
        guard let track else {
            trackID = nil
            lyrics = .idle
            timedForAnotherVersion = false
            return
        }
        guard track.id != trackID else { return }
        trackID = track.id
        lyrics = .looking
        timedForAnotherVersion = false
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
        if case .lyrics(let found) = answer, found.isTimed {
            await checkTiming(found, track: track, music: music)
        }
    }

    /// Plays timed lyrics against where singing is heard in the song's file, once per song
    /// (the report is kept). A song still downloading is looked at again for a little while;
    /// a streamed one is left as found.
    private func checkTiming(_ found: Lyrics, track: QueuedTrack, music: MusicSession) async {
        guard LyricsService.timingCheckOn, let partID = track.partID else { return }
        let began = ContinuousClock.now
        var report = await LyricsService.timing.cached(partID: partID, lyrics: found)
        var tries = 0
        while report == nil, trackID == track.id {
            if let url = await music.cachedFile(for: track) {
                report = await LyricsService.timing.report(partID: partID, lyrics: found, fileURL: url)
                break
            }
            tries += 1
            guard tries < 6, (try? await Task.sleep(for: .seconds(5))) != nil else { break }
        }
        guard trackID == track.id, let report else {
            #if DEBUG
            if trackID == track.id { print("LYRICS FIT \(track.ratingKey) skipped (no file, or unreadable)") }
            #endif
            return
        }
        #if DEBUG
        print("LYRICS FIT \(track.ratingKey) \(report.verdict.rawValue) misplaced=\(report.misplaced)/\(report.lines) sung=\(String(format: "%.2f", report.sungShare)) in \(ContinuousClock.now - began)")
        #endif
        guard report.verdict == .misfit, case .found(let shown) = lyrics, shown == found else { return }
        lyrics = .found(found.untimed)
        timedForAnotherVersion = true
    }
}
