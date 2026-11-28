import Foundation
import Testing
import MezzanineKit
@testable import MezzaninePlayback

/// The streaming deck (a second AetherEngine) on local files, muted. It opens a real output,
/// so it shares the opt-in of the device tests: `MEZZANINE_LIVE_AUDIO=1`.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["MEZZANINE_LIVE_AUDIO"] == "1"))
@MainActor struct LiveEngineDeckTests {
    @MainActor private final class Log {
        var events: [String] = []
        var ends: [Double] = []
        func add(_ event: MusicEvent) {
            switch event {
            case .trackStarted(let t, let route): events.append("started \(t.title) \(route.rawValue)")
            case .trackEnded(let t, let position):
                events.append("ended \(t.title)")
                ends.append(position)
            case .advancing(let t): events.append("advancing \(t.title)")
            case .needsNext: events.append("needsNext")
            case .finished: events.append("finished")
            case .failed(let t, _): events.append("failed \(t.title)")
            }
        }
    }

    private func engine(_ log: Log) throws -> MusicEngine {
        let engine = try MusicEngine(mode: .live)
        engine.isMuted = true
        engine.volume = 0
        engine.onEvent = { log.add($0) }
        return engine
    }

    private func streamed(_ title: String, _ url: URL, seconds: Double) -> MusicTrackRequest {
        var request = EngineRig.request(title, url, seconds: seconds)
        request.route = .engine
        request.fileURL = nil
        request.streamURL = url
        return request
    }

    private func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }

    private func until(_ seconds: Double, _ condition: () -> Bool) async throws {
        for _ in 0..<Int(seconds * 20) where !condition() { try await wait(0.05) }
    }

    @Test func joinsToAndFromTheStreamingDeck() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 1.5, seed: 51)
        let b = try files.noise("b", seconds: 1.5, seed: 52, flac: true)
        let c = try files.noise("c", seconds: 1.5, seed: 53)
        let log = Log()
        let engine = try engine(log)
        try await engine.play(EngineRig.request("A", a, seconds: 1.5))
        var follower = streamed("B", b, seconds: 1.5)
        follower.join = EngineRig.fade(0.5, outgoing: 1.5)
        engine.enqueueNext(follower)
        try await until(6) { engine.current?.track.title == "B" && engine.status == .playing }
        #expect(engine.activeRoute == .engine)
        #expect(!engine.isLimiterEngaged)
        engine.enqueueNext(EngineRig.request("C", c, seconds: 1.5))
        try await until(8) { engine.status == .ended }
        print("DECK live events \(log.events) ends \(log.ends)")
        #expect(log.events == ["started A native", "needsNext", "ended A", "advancing B", "started B engine", "needsNext",
                               "ended B", "advancing C", "started C native", "needsNext", "ended C", "finished"])
        engine.stop()
    }

    @Test func pauseSeekVolumeAndMuteWork() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 8, seed: 54, flac: true)
        let log = Log()
        let engine = try engine(log)
        // Pause and seek while it loads.
        let loading = Task { try await engine.play(streamed("A", a, seconds: 8)) }
        // `play` marks itself loading before its first suspension: catch it there.
        for _ in 0..<1_000 where engine.status != .loading { await Task.yield() }
        let wasLoading = engine.status == .loading
        engine.pause()
        await engine.seek(to: 3)
        try await loading.value
        try await wait(0.8)
        let loadedAt = engine.position
        #expect(engine.status == .paused)
        try await wait(0.5)
        let still = engine.position
        engine.volume = 0.5
        engine.isMuted = false
        engine.isMuted = true
        engine.volume = 0
        engine.resume()
        try await wait(1)
        let playing = engine.position
        engine.pause()
        await engine.seek(to: 6)
        try await wait(0.5)
        let soughtPaused = engine.position
        engine.resume()
        try await until(6) { engine.status == .ended }
        print("DECK live wasLoading \(wasLoading) loaded at \(loadedAt) still \(still) after 1 s \(playing) sought paused \(soughtPaused) events \(log.events)")
        #expect(wasLoading)
        #expect(abs(loadedAt - 3) < 0.2)
        #expect(abs(still - loadedAt) < 0.05)
        #expect(playing > still + 0.6 && playing < still + 1.4)
        #expect(abs(soughtPaused - 6) < 0.2)
        #expect(log.events == ["started A engine", "needsNext", "ended A", "finished"])
        engine.stop()
    }

    @Test func aRefusedFileFallsBackToTheStreamAndAnOldStreamCannotEndTheNext() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 3, seed: 55)
        let b = try files.noise("b", seconds: 3, seed: 56)
        let log = Log()
        let engine = try engine(log)
        // AVAudioFile can't open this; the stream URL is good.
        let broken = files.directory.appendingPathComponent("broken.flac")
        try Data(repeating: 7, count: 4_096).write(to: broken)
        var request = EngineRig.request("A", broken, seconds: 3)
        request.streamURL = a
        try await engine.play(request)
        #expect(engine.activeRoute == .engine)
        try await wait(0.5)
        #expect(engine.position > 0.1)
        // Replaced just as it would end.
        await engine.seek(to: 2.95)
        try await engine.play(streamed("B", b, seconds: 3))
        try await wait(0.8)
        #expect(engine.current?.track.title == "B")
        #expect(engine.status == .playing)
        try await engine.play(EngineRig.request("C", b, seconds: 3))
        try await wait(0.5)
        #expect(engine.activeRoute == .native)
        #expect(engine.status == .playing)
        // A stream that can't load at all fails.
        let missing = streamed("D", files.directory.appendingPathComponent("absent.flac"), seconds: 3)
        await #expect(throws: (any Error).self) { try await engine.play(missing) }
        if case .failed = engine.status {} else { Issue.record("expected failed, got \(engine.status)") }
        print("DECK live fallback events \(log.events)")
        engine.stop()
    }
}
