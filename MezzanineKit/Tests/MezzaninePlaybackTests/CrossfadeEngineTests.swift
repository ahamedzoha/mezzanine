import Foundation
import Testing
import MezzanineKit
@testable import MezzaninePlayback

/// Crossfades measured from the rendered samples. The outgoing track is a level on the left,
/// the incoming one a level on the right, so each channel is one deck's gain curve.
@Suite(.serialized) @MainActor struct CrossfadeEngineTests {
    static let rate = 44_100.0
    nonisolated static let level: Float = 0.4

    struct Fixture {
        let files: AudioFiles
        let a: URL, b: URL, c: URL
        init() throws {
            files = try AudioFiles()
            a = try files.level("a", left: CrossfadeEngineTests.level)
            b = try files.level("b", right: CrossfadeEngineTests.level)
            c = try files.level("c", right: -0.3)
        }
    }

    /// A 4 s track A with B crossfading in over its last second.
    private func start(limiter: Bool = true, gain: Double = 0) async throws -> (Fixture, EngineRig) {
        let fixture = try Fixture()
        let rig = try EngineRig(limiter: limiter)
        // The files live as long as the rig plays them.
        rig.files = fixture.files
        try await rig.engine.play(EngineRig.request("A", fixture.a))
        rig.engine.enqueueNext(EngineRig.request("B", fixture.b, gain: gain, join: EngineRig.fade(1)))
        return (fixture, rig)
    }

    private func outgoing(_ time: Double) -> Float {
        Self.level * FadeCurve.equalPower.fadeOutGain(time - 3)
    }

    private func incoming(_ time: Double) -> Float {
        time < 3 ? 0 : Self.level * FadeCurve.equalPower.fadeInGain(time - 3)
    }

    /// The largest distance between a channel and a curve, over output frames `range` (times
    /// are those of the audio, before the output's delay).
    private func error(_ samples: [Float], _ range: Range<Int>, latency: Int, shift: Int = 0,
                       _ curve: (Double) -> Float) -> Float {
        range.reduce(0) { worst, frame in
            max(worst, abs(samples[frame + latency] - curve(Double(frame - shift) / Self.rate)))
        }
    }

    @Test func bothRampsFollowTheEqualPowerCurve() async throws {
        let (_, rig) = try await start()
        #expect(rig.engine.isLimiterEngaged)
        try await rig.render(7.5)
        let delay = rig.latency
        #expect(delay == 88)
        let left = error(rig.left, 0..<176_400, latency: delay, outgoing)
        let right = error(rig.right, 0..<176_400, latency: delay, incoming)
        print("XFADE test curve error left \(left) right \(right)")
        #expect(left < 1e-4)
        #expect(right < 1e-4)
        // The overlap: the incoming track is heard from 3 s while the outgoing one runs to 4 s.
        let first = try #require(rig.right.firstIndex { $0 > 1e-6 })
        let last = try #require(rig.left.lastIndex { $0 > 1e-6 })
        print("XFADE test overlap frames \(first - delay)...\(last - delay)")
        #expect(abs(first - delay - 132_300) <= 2)
        #expect(abs(last - delay - 176_399) <= 40)
        // Per-sample gain: no steps larger than the curve's own slope.
        let steepest = Self.level * Float(Double.pi / 2 / Self.rate)
        for frame in (132_300 + delay + 1)..<(176_300 + delay) {
            #expect(abs(rig.left[frame] - rig.left[frame - 1]) <= steepest * 1.1)
        }
        // The incoming track plays on at full level, then ends where it should: 3 s + 4 s.
        #expect(abs(rig.right[200_000] - Self.level) < 1e-6)
        let end = try #require(rig.right.lastIndex { $0 > 1e-6 })
        #expect(abs(end - delay - (132_300 + 176_399)) <= 2)
    }

    @Test func theEventsMoveOnOnceWhereTheFollowerSounds() async throws {
        let (_, rig) = try await start()
        try await rig.render(7.5)
        #expect(rig.events == ["started A", "needsNext", "ended A", "started B", "needsNext", "ended B", "finished"])
        // The outgoing track is reported where it handed over, within one render chunk.
        #expect(rig.endPositions[0] >= 3 && rig.endPositions[0] < 3.02)
        #expect(abs(rig.eventFrames[2] - 132_300) <= 512)
    }

    @Test func theFollowerBecomesCurrentWhileTheTailPlays() async throws {
        let (_, rig) = try await start()
        try await rig.render(3.5)
        #expect(rig.engine.current?.track.title == "B")
        #expect(rig.engine.isCrossfading)
        #expect(rig.engine.isLimiterEngaged)
        #expect(abs(rig.engine.position - 0.5) < 0.001)
        try await rig.render(1)
        #expect(!rig.engine.isCrossfading)
        // Nothing left that could push the signal over.
        #expect(!rig.engine.isLimiterEngaged)
    }

    @Test func levelingGainSitsUnderTheRamp() async throws {
        let (_, rig) = try await start(gain: -6)
        try await rig.render(5)
        let scale = Float(pow(10, -6.0 / 20))
        #expect(error(rig.right, 0..<200_000, latency: rig.latency) { incoming($0) * scale } < 1e-4)
        #expect(error(rig.left, 0..<176_400, latency: rig.latency, outgoing) < 1e-4)
    }

    @Test func pauseDuringAFadeResumesTheSameCurves() async throws {
        let (_, rig) = try await start(limiter: false)
        try await rig.render(frames: 150_000)
        rig.engine.pause()
        try await rig.render(frames: 30_000)
        #expect(rig.left[150_000..<180_000].allSatisfy { $0 == 0 })
        #expect(rig.right[150_000..<180_000].allSatisfy { $0 == 0 })
        rig.engine.resume()
        try await rig.render(frames: 60_000)
        #expect(error(rig.left, 0..<150_000, latency: 0, outgoing) < 1e-4)
        #expect(error(rig.left, 180_000..<206_000, latency: 0, shift: 30_000, outgoing) < 1e-3)
        #expect(error(rig.right, 180_000..<240_000, latency: 0, shift: 30_000, incoming) < 1e-3)
        #expect(rig.events == ["started A", "needsNext", "ended A", "started B", "needsNext"])
    }

    @Test func pauseBeforeAFadeSchedulesItAgain() async throws {
        let (_, rig) = try await start(limiter: false)
        try await rig.render(frames: 80_000)
        rig.engine.pause()
        try await rig.render(frames: 100_000)
        // The waiting follower didn't start on its own.
        #expect(rig.right.allSatisfy { $0 == 0 })
        rig.engine.resume()
        try await rig.render(frames: 120_000)
        #expect(error(rig.left, 180_000..<276_400, latency: 0, shift: 100_000, outgoing) < 1e-3)
        #expect(error(rig.right, 180_000..<300_000, latency: 0, shift: 100_000, incoming) < 1e-3)
    }

    @Test func seekDuringAFadeDropsTheTail() async throws {
        let (_, rig) = try await start(limiter: false)
        try await rig.render(frames: 150_000)
        await rig.engine.seek(to: 1)
        try await rig.render(frames: 20_000)
        #expect(rig.engine.current?.track.title == "B")
        #expect(rig.left[150_000...].allSatisfy { $0 == 0 })
        // The sought track plays at full level at once: its fade-in is over.
        #expect(rig.right[150_000...].allSatisfy { abs($0 - Self.level) < 1e-6 })
        #expect(!rig.engine.isCrossfading)
        #expect(abs(rig.engine.position - (1 + 20_000 / Self.rate)) < 0.001)
    }

    @Test func seekingPastTheHandOverFadesOverWhatIsLeft() async throws {
        let (_, rig) = try await start(limiter: false)
        try await rig.render(frames: 22_050)
        await rig.engine.seek(to: 3.5)
        try await rig.render(frames: 44_100)
        // Late: B starts a moment ahead and both ramps shrink to what is left of A.
        let first = try #require(rig.right.firstIndex { $0 > 1e-6 })
        let gone = try #require(rig.left.lastIndex { $0 > 1e-4 })
        print("XFADE test late fade: incoming from +\(first - 22_050) frames, outgoing gone at +\(gone - 22_050)")
        #expect(first - 22_050 >= 0 && first - 22_050 <= 1_000)
        #expect(abs(gone - 22_050 - 22_050) <= 200)
        #expect(abs(rig.right[60_000] - Self.level) < 1e-3)
        #expect(rig.events == ["started A", "needsNext", "ended A", "started B", "needsNext"])
    }

    @Test func aFollowerChangedBeforeTheFadeIsTheOneThatPlays() async throws {
        let (fixture, rig) = try await start(limiter: false)
        try await rig.render(1)
        rig.engine.enqueueNext(EngineRig.request("C", fixture.c, join: EngineRig.fade(1)))
        try await rig.render(to: 4.5)
        #expect(rig.right.allSatisfy { $0 <= 0 })
        #expect(abs(rig.right[190_000] + 0.3) < 1e-4)
        #expect(error(rig.left, 0..<176_400, latency: 0, outgoing) < 1e-4)
        #expect(rig.events == ["started A", "needsNext", "ended A", "started C", "needsNext"])
    }

    @Test func aFollowerRemovedBeforeTheFadeLeavesTheTrackWhole() async throws {
        let (_, rig) = try await start(limiter: false)
        try await rig.render(1)
        rig.engine.enqueueNext(nil)
        try await rig.render(to: 4.5)
        #expect(rig.right.allSatisfy { $0 == 0 })
        #expect(rig.left[0..<176_400].allSatisfy { abs($0 - Self.level) < 1e-6 })
        #expect(rig.events == ["started A", "needsNext", "ended A", "finished"])
    }

    @Test func turningTheCrossfadeOffForAScheduledFollower() async throws {
        let (fixture, rig) = try await start(limiter: false)
        try await rig.render(1)
        rig.engine.enqueueNext(EngineRig.request("B", fixture.b))
        try await rig.render(to: 4.5)
        #expect(rig.left[0..<176_400].allSatisfy { abs($0 - Self.level) < 1e-6 })
        #expect(rig.right[0..<176_400].allSatisfy { $0 == 0 })
        #expect(abs(rig.right[176_400] - Self.level) < 1e-6)
    }

    @Test(arguments: [true, false])
    func changingTheNextFollowerDuringAFadeLeavesTheFadeAlone(removes: Bool) async throws {
        let (fixture, rig) = try await start(limiter: false)
        try await rig.render(3.4)
        rig.engine.enqueueNext(EngineRig.request("C", fixture.c))
        try await rig.render(0.1)
        if removes { rig.engine.enqueueNext(nil) }
        try await rig.render(to: 7.5)
        #expect(error(rig.left, 0..<176_400, latency: 0, outgoing) < 1e-4)
        // B runs to its end at 7 s, with C behind it unless it was taken off.
        #expect(error(rig.right, 0..<(132_300 + 176_400), latency: 0, incoming) < 1e-4)
        #expect(abs(rig.right[320_000] - (removes ? 0 : -0.3)) < 1e-4)
    }

    @Test func aCrossfadeAfterACrossfadeWaitsForTheFreeDeck() async throws {
        let (fixture, rig) = try await start(limiter: false)
        try await rig.render(3.3)
        let again = try fixture.files.level("d", left: 0.2)
        rig.engine.enqueueNext(EngineRig.request("D", again, join: EngineRig.fade(1)))
        try await rig.render(to: 9)
        #expect(error(rig.left, 0..<176_400, latency: 0, outgoing) < 1e-4)
        // B hands over to D one second before B's end, at 6 s.
        #expect(abs(rig.left[Int(8 * Self.rate)] - 0.2) < 1e-4)
        let start = try #require(rig.left[200_000...].firstIndex { $0 > 1e-6 })
        #expect(abs(start - Int(6 * Self.rate)) <= 3)
    }

    @Test func startingAnotherTrackDuringAFadeSilencesBoth() async throws {
        let (fixture, rig) = try await start(limiter: false)
        try await rig.render(frames: 150_000)
        try await rig.engine.play(EngineRig.request("C", fixture.c))
        try await rig.render(frames: 20_000)
        #expect(rig.left[150_000...].allSatisfy { $0 == 0 })
        #expect(rig.right[150_000...].allSatisfy { abs($0 + 0.3) < 1e-6 })
        #expect(!rig.engine.isCrossfading)
    }

    @Test func stoppingDuringAFadeLeavesTheNextTrackUntouched() async throws {
        let (fixture, rig) = try await start(limiter: false)
        try await rig.render(frames: 150_000)
        rig.engine.stop()
        try await rig.engine.play(EngineRig.request("A", fixture.a))
        try await rig.render(frames: 10_000)
        #expect(rig.left[150_000...].allSatisfy { abs($0 - Self.level) < 1e-6 })
    }

    @Test func repeatOneCrossfadesIntoItself() async throws {
        let fixture = try Fixture()
        let rig = try EngineRig(limiter: false)
        rig.files = fixture.files
        let request = EngineRig.request("A", fixture.a, join: EngineRig.fade(1))
        try await rig.engine.play(request)
        rig.engine.enqueueNext(request)
        try await rig.render(5)
        #expect(rig.events == ["started A", "needsNext", "ended A", "started A", "needsNext"])
        // Equal power: the two ramps of the same level add up above it.
        #expect(abs(rig.left[Int(3.5 * Self.rate)] - Self.level * Float(2.0.squareRoot())) < 1e-3)
        #expect(abs(rig.left[Int(4.5 * Self.rate)] - Self.level) < 1e-4)
    }

    @Test func aStreamingFollowerIsNeverCrossfaded() async throws {
        let (fixture, rig) = try await start(limiter: false)
        var follower = EngineRig.request("B", fixture.b, join: EngineRig.fade(1))
        follower.route = .engine
        rig.engine.enqueueNext(follower)
        // Stops short of the end: the streaming deck would open a real output.
        try await rig.render(3.9)
        #expect(rig.left.allSatisfy { abs($0 - Self.level) < 1e-6 })
        #expect(rig.right.allSatisfy { $0 == 0 })
        rig.engine.stop()
    }

    /// Late events (a busy main thread) don't touch the audio: render far past the whole join
    /// in one pull, before the engine can react.
    @Test func theRampsNeedNothingFromTheMainThread() async throws {
        let (_, rig) = try await start(limiter: false)
        try await rig.render(frames: 131_000)
        let (left, right) = try rig.engine.renderUnattended(frames: 60_000)
        #expect((0..<45_400).allSatisfy { abs(left[$0] - outgoing(Double(131_000 + $0) / Self.rate)) < 1e-4 })
        #expect((0..<60_000).allSatisfy { abs(right[$0] - incoming(Double(131_000 + $0) / Self.rate)) < 1e-4 })
        #expect(rig.events == ["started A", "needsNext"])
        rig.engine.settle()
        #expect(rig.events == ["started A", "needsNext", "ended A", "started B", "needsNext"])
    }

    /// A deck that changes sample rate keeps its own clock: the next join must still be timed
    /// by the track that is playing (a 48 kHz song, then two at 44.1 kHz).
    @Test func joinsStayOnTimeAfterADeckChangesRate() async throws {
        let files = try AudioFiles()
        let a = try files.level("a", left: 0.4, seconds: 8, rate: 48_000)
        let b = try files.level("b", right: 0.4, seconds: 8)
        let c = try files.level("c", left: -0.3, seconds: 4)
        let rig = try EngineRig(rate: 48_000, limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 8))
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 8, join: EngineRig.fade(1, outgoing: 8)))
        try await rig.render(8.2)
        rig.engine.enqueueNext(EngineRig.request("C", c, join: EngineRig.fade(1, outgoing: 8)))
        try await rig.render(to: 16)
        // B from 7 s to 15 s; C from 14 s.
        let bStart = try #require(rig.right.firstIndex { $0 > 0.01 })
        let cStart = try #require(rig.left.indices.first { $0 > 48_000 * 9 && rig.left[$0] < -0.005 })
        print("XFADE test rate change: B at \(Double(bStart) / 48_000)s (planned 7), C at \(Double(cStart) / 48_000)s (planned 14)")
        #expect(abs(Double(bStart) / 48_000 - 7) < 0.02)
        #expect(abs(Double(cStart) / 48_000 - 14) < 0.02)
        #expect(rig.events == ["started A", "needsNext", "ended A", "started B", "needsNext", "ended B", "started C", "needsNext"])
    }

    /// The same for plain joins between decks, and a follower taken back after one.
    @Test func gaplessJoinsStayOnTimeAfterADeckChangesRate() async throws {
        let files = try AudioFiles()
        let a = try files.level("a", left: 0.4, seconds: 6, rate: 48_000)
        let b = try files.level("b", right: 0.4, seconds: 6)
        let c = try files.level("c", left: -0.3, seconds: 2)
        let rig = try EngineRig(rate: 48_000, limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 6))
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 6))
        try await rig.render(7)
        rig.engine.enqueueNext(EngineRig.request("C", c, seconds: 2, gain: -6))
        try await rig.render(to: 13)
        let bStart = try #require(rig.right.firstIndex { $0 > 0.2 })
        let cStart = try #require(rig.left.indices.first { $0 > 48_000 * 9 && rig.left[$0] < -0.05 })
        print("GAP test rate change: B at \(Double(bStart) / 48_000)s (planned 6), C at \(Double(cStart) / 48_000)s (planned 12)")
        #expect(abs(Double(bStart) / 48_000 - 6) < 0.02)
        #expect(abs(Double(cStart) / 48_000 - 12) < 0.02)
    }

    /// A queue edit a moment before a crossfade: the follower still comes off.
    @Test func aCrossfadeCanBeTakenBackUntilItSounds() async throws {
        let (_, rig) = try await start(limiter: false)
        try await rig.render(frames: 132_299)
        rig.engine.enqueueNext(nil)
        try await rig.render(to: 4.5)
        #expect(rig.right.allSatisfy { $0 == 0 })
        #expect(rig.left[0..<176_400].allSatisfy { abs($0 - Self.level) < 1e-6 })
        #expect(rig.events == ["started A", "needsNext", "ended A", "finished"])
    }

    /// A moment after it has started to sound it is the current track, reported before any
    /// change to what comes next is applied.
    @Test func aCrossfadeThatHasStartedIsReportedBeforeTheChange() async throws {
        let (fixture, rig) = try await start(limiter: false)
        try await rig.render(frames: 132_000)
        _ = try rig.engine.renderUnattended(frames: 600)
        #expect(rig.events == ["started A", "needsNext"])
        rig.engine.enqueueNext(EngineRig.request("C", fixture.c))
        #expect(rig.events == ["started A", "needsNext", "ended A", "started B", "needsNext"])
        #expect(rig.engine.current?.track.title == "B")
        #expect(rig.engine.upcoming?.track.title == "C")
    }

    /// The outgoing track is reported where the follower began to sound, which with a quiet
    /// intro is before its own fade starts: neither the fade's start nor its full length.
    @Test func theEndedPositionIsTheHandOver() async throws {
        let fixture = try Fixture()
        let rig = try EngineRig(limiter: false)
        rig.files = fixture.files
        try await rig.engine.play(EngineRig.request("A", fixture.a))
        let early = CrossfadePlan.crossfade(CrossfadeParameters(
            outgoingDuration: 4, outgoingFadeStart: 3, outgoingFadeLength: 1, incomingStart: 2.5, incomingFadeLength: 0.5))
        rig.engine.enqueueNext(EngineRig.request("B", fixture.b, join: early))
        try await rig.render(4.5)
        #expect(rig.endPositions.first.map { $0 >= 2.5 && $0 < 2.52 } == true)
    }

    @Test func unreportedHandOversAreAppliedBeforeAChange() async throws {
        let (fixture, rig) = try await start(limiter: false)
        try await rig.render(3.2)
        rig.engine.settle()
        rig.engine.enqueueNext(EngineRig.request("C", fixture.c))
        #expect(rig.engine.current?.track.title == "B")
    }
}
