import Foundation
import Testing
@testable import MezzanineKit

/// Invented songs and words only (lyrics are copyrighted; this repo is public).
@Suite struct LRCLIBTests {
    final class Recorder: @unchecked Sendable {
        let lock = NSLock()
        var urls: [URL] = []
        var answers: [(Data, Int)]
        init(_ answers: [(Data, Int)]) { self.answers = answers }
        func next(_ request: URLRequest) -> (Data, Int) {
            lock.lock(); defer { lock.unlock() }
            urls.append(request.url!)
            return answers.isEmpty ? (Data(), 500) : answers.removeFirst()
        }
    }

    static let query = LyricsQuery(title: "Paper Lanterns", artist: "The Harbour Lights", album: "Low Tide Hours", duration: 239.4)
    static let synced = "[00:01.50] the kettle hums\n[00:04.00] and every lantern drifts"

    static func json(_ object: Any) -> Data { try! JSONSerialization.data(withJSONObject: object) }

    func client(_ recorder: Recorder) -> LRCLIBClient {
        LRCLIBClient(userAgent: "test") { recorder.next($0) }
    }

    @Test func getSendsOnlyTheSongFacts() async throws {
        let recorder = Recorder([(Self.json(["duration": 239, "syncedLyrics": Self.synced, "plainLyrics": "x"]), 200)])
        let answer = try await client(recorder).lookup(Self.query)
        let url = try #require(recorder.urls.first)
        #expect(url.path == "/api/get")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(Set(items.map(\.name)) == ["track_name", "artist_name", "album_name", "duration"])
        #expect(items.first { $0.name == "duration" }?.value == "239")
        let lyrics = try #require(answer.lyrics)
        #expect(lyrics.isTimed)
        #expect(lyrics.provider == "LRCLIB")
        #expect(lyrics.lines.count == 2)
    }

    @Test func missFallsBackToSearchAndPicksTheClosestSyncedLength() async throws {
        let results: [[String: Any]] = [
            ["duration": 300, "syncedLyrics": "[00:01.00] wrong recording"],
            ["duration": 240, "plainLyrics": "plain words"],
            ["duration": 238, "syncedLyrics": Self.synced],
        ]
        let recorder = Recorder([(Data(), 404), (Self.json(results), 200)])
        let answer = try await client(recorder).lookup(Self.query)
        #expect(recorder.urls.map(\.path) == ["/api/get", "/api/search"])
        #expect(answer.lyrics?.isTimed == true)
        #expect(answer.lyrics?.lines.first?.text == "the kettle hums")
    }

    @Test func instrumentalAndEmptySearch() async throws {
        let instrumental = Recorder([(Self.json(["duration": 239, "instrumental": true]), 200)])
        #expect(try await client(instrumental).lookup(Self.query) == .instrumental)
        let nothing = Recorder([(Data(), 404), (Self.json([] as [Any]), 200)])
        #expect(try await client(nothing).lookup(Self.query) == LyricsAnswer.none)
    }

    @Test func serverErrorThrows() async {
        let recorder = Recorder([(Data(), 503)])
        await #expect(throws: LRCLIBError.status(503)) { try await client(recorder).lookup(Self.query) }
    }

    func tempDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("lrclib-\(UUID().uuidString)")
    }

    @Test func finderPrefersPlexAndCachesLRCLIB() async {
        let recorder = Recorder([(Self.json(["duration": 239, "syncedLyrics": Self.synced]), 200)])
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let finder = LyricsFinder(client: client(recorder), directory: dir)

        let fromPlex = await finder.lyrics(for: Self.query, plex: { LRC.parse("[00:00.50] from the server") }, useLRCLIB: true)
        #expect(fromPlex.lyrics?.provider == "Plex")
        #expect(recorder.urls.isEmpty)

        let first = await finder.lyrics(for: Self.query, plex: { nil }, useLRCLIB: true)
        #expect(first.lyrics?.provider == "LRCLIB")
        // A new finder on the same folder answers from disk without asking again.
        let again = await LyricsFinder(client: client(recorder), directory: dir).lyrics(for: Self.query, plex: nil, useLRCLIB: true)
        #expect(again == first)
        #expect(recorder.urls.count == 1)
    }

    @Test func offSendsNothing() async {
        let recorder = Recorder([])
        let finder = LyricsFinder(client: client(recorder), directory: tempDirectory())
        #expect(await finder.lyrics(for: Self.query, plex: nil, useLRCLIB: false) == LyricsAnswer.none)
        #expect(recorder.urls.isEmpty)
    }

    @Test func missesExpireAndFailuresAreNotCached() async {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        nonisolated(unsafe) var clock = Date(timeIntervalSince1970: 0)
        let recorder = Recorder([(Data(), 500), (Data(), 404), (Self.json([] as [Any]), 200),
                                 (Self.json(["duration": 239, "syncedLyrics": Self.synced]), 200)])
        let make = { LyricsFinder(client: self.client(recorder), directory: dir, missLifetime: 100, now: { clock }) }
        #expect(await make().lyrics(for: Self.query, plex: nil, useLRCLIB: true) == LyricsAnswer.none) // 500: not cached
        #expect(await make().lyrics(for: Self.query, plex: nil, useLRCLIB: true) == LyricsAnswer.none) // miss: cached
        #expect(await make().lyrics(for: Self.query, plex: nil, useLRCLIB: true) == LyricsAnswer.none) // from disk
        #expect(recorder.urls.count == 3)
        clock = clock.addingTimeInterval(101)
        #expect(await make().lyrics(for: Self.query, plex: nil, useLRCLIB: true).lyrics != nil)
    }
}
