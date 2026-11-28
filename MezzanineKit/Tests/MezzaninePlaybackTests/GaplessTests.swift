import Foundation
import Testing
import MezzanineKit
@testable import MezzaninePlayback

@Suite(.serialized) @MainActor struct GaplessTests {
    @Test func sameDeckJoinIsSampleExact() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 1, seed: 1, flac: true)
        let b = try files.noise("b", seconds: 1, seed: 2, flac: true)
        let rig = try EngineRig(limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 1))
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1))
        try await rig.render(2.5)
        let first = try AudioFiles.samples(a), second = try AudioFiles.samples(b)
        let expected = first.left + second.left
        #expect(expected.count == 88_200)
        #expect(largestDifference(rig.left[0..<expected.count], expected[...]) == 0)
        #expect(largestDifference(rig.right[0..<expected.count], (first.right + second.right)[...]) == 0)
        #expect(rig.left[expected.count...].allSatisfy { $0 == 0 })
        #expect(rig.events == ["started A", "needsNext", "ended A", "started B", "needsNext", "ended B", "finished"])
        #expect(rig.endPositions == [1, 1])
        #expect(rig.engine.status == .ended)
    }

    @Test func crossDeckJoinHasNoGap() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 1, seed: 3)
        let b = try files.noise("b", seconds: 1, seed: 4)
        let rig = try EngineRig(limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 1))
        // Another leveling gain: the follower goes to the other deck.
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1, gain: -6))
        try await rig.render(2.2)
        let first = try AudioFiles.samples(a), second = try AudioFiles.samples(b)
        let scale = Float(pow(10, -6.0 / 20))
        #expect(largestDifference(rig.left[0..<44_100], first.left[...]) == 0)
        #expect(largestDifference(rig.left[44_100..<88_200], second.left.map { $0 * scale }[...]) < 1e-6)
        #expect(rig.events == ["started A", "needsNext", "ended A", "started B", "needsNext", "ended B", "finished"])
    }

    @Test func repeatOneLoopsSampleExact() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 1, seed: 5)
        let rig = try EngineRig(limiter: false)
        let request = EngineRig.request("A", a, seconds: 1)
        try await rig.engine.play(request)
        rig.engine.enqueueNext(request)
        try await rig.render(1.2)
        let samples = try AudioFiles.samples(a)
        #expect(largestDifference(rig.left[0..<52_920], (samples.left + samples.left.prefix(8_820))[...]) == 0)
        #expect(rig.events == ["started A", "needsNext", "ended A", "started A", "needsNext"])
    }

    @Test func takingBackASameDeckFollowerLeavesNoSeam() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 2, seed: 6)
        let b = try files.noise("b", seconds: 1, seed: 7)
        let rig = try EngineRig(limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 2))
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1))
        try await rig.render(0.7)
        rig.engine.enqueueNext(nil)
        try await rig.render(to: 2.5)
        let samples = try AudioFiles.samples(a)
        // The track moved to the other deck without losing or repeating a sample (the blend
        // between the decks is exact to a rounding step).
        #expect(largestDifference(rig.left[0..<88_200], samples.left[...]) < 1e-6)
        #expect(largestDifference(rig.right[0..<88_200], samples.right[...]) < 1e-6)
        #expect(rig.left[88_200...].allSatisfy { $0 == 0 })
        #expect(rig.events == ["started A", "needsNext", "ended A", "finished"])
    }

    @Test func replacingASameDeckFollowerJoinsTheNewOne() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 2, seed: 8)
        let b = try files.noise("b", seconds: 1, seed: 9)
        let c = try files.noise("c", seconds: 1, seed: 10)
        let rig = try EngineRig(limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 2))
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1))
        try await rig.render(0.5)
        rig.engine.enqueueNext(EngineRig.request("C", c, seconds: 1))
        try await rig.render(to: 3.3)
        let expected = try AudioFiles.samples(a).left + AudioFiles.samples(c).left
        #expect(largestDifference(rig.left[0..<expected.count], expected[...]) < 1e-6)
        #expect(rig.events.filter { $0 == "started B" }.isEmpty)
        #expect(rig.events.contains("started C"))
    }

    /// Too close to the end to take a follower back: it plays, and says so, so the owner can
    /// start what it meant to instead.
    @Test func aFollowerTakenBackTooLateStartsAndIsReported() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 1, seed: 19)
        let b = try files.noise("b", seconds: 1, seed: 20)
        let c = try files.noise("c", seconds: 1, seed: 21)
        let rig = try EngineRig(limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 1))
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1))
        try await rig.render(frames: 44_100 - 600)
        rig.engine.enqueueNext(nil)
        rig.engine.enqueueNext(EngineRig.request("C", c, seconds: 1))
        try await rig.render(frames: 2_000)
        #expect(rig.events == ["started A", "needsNext", "ended A", "started B", "needsNext"])
        #expect(rig.engine.current?.track.title == "B")
        #expect(rig.engine.upcoming == nil)
    }

    @Test func pauseAndResumeKeepEverySample() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 1, seed: 11)
        let b = try files.noise("b", seconds: 1, seed: 12)
        let rig = try EngineRig(limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 1))
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1, gain: -3))
        try await rig.render(frames: 20_000)
        rig.engine.pause()
        #expect(rig.engine.status == .paused)
        #expect(abs(rig.engine.position - 20_000 / 44_100) < 1e-6)
        try await rig.render(frames: 10_000)
        #expect(rig.left[20_000..<30_000].allSatisfy { $0 == 0 })
        rig.engine.resume()
        try await rig.render(frames: 80_000)
        let first = try AudioFiles.samples(a), second = try AudioFiles.samples(b)
        let scale = Float(pow(10, -3.0 / 20))
        #expect(largestDifference(rig.left[30_000..<54_100], first.left[20_000...]) == 0)
        #expect(largestDifference(rig.left[54_100..<98_200], second.left.map { $0 * scale }[...]) < 1e-6)
    }

    @Test func seekIsFrameExactAndKeepsTheFollower() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 2, seed: 13, flac: true)
        let b = try files.noise("b", seconds: 1, seed: 14, flac: true)
        let rig = try EngineRig(limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 2))
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1))
        try await rig.render(frames: 4_096)
        await rig.engine.seek(to: 1.5)
        try await rig.render(frames: 30_000)
        let first = try AudioFiles.samples(a), second = try AudioFiles.samples(b)
        let rest = Array(first.left[66_150...]) + Array(second.left.prefix(30_000 - 22_050))
        #expect(largestDifference(rig.left[4_096..<34_096], rest[...]) == 0)
    }

    @Test func aStartPositionAndAPausedLoadWork() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 2, seed: 15)
        let rig = try EngineRig(limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 2), startAt: 1, autoplay: false)
        #expect(rig.engine.status == .paused)
        #expect(rig.engine.position == 1)
        rig.engine.resume()
        try await rig.render(frames: 4_096)
        let samples = try AudioFiles.samples(a)
        #expect(largestDifference(rig.left[0..<4_096], samples.left[44_100..<48_196]) == 0)
    }

    @Test func aNewPlayDropsTheOldFollower() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 1, seed: 16)
        let b = try files.noise("b", seconds: 1, seed: 17)
        let c = try files.noise("c", seconds: 1, seed: 18)
        let rig = try EngineRig(limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 1))
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1))
        try await rig.engine.play(EngineRig.request("C", c, seconds: 1))
        #expect(rig.engine.upcoming == nil)
        try await rig.render(1.5)
        #expect(rig.events == ["started A", "needsNext", "started C", "needsNext", "ended C", "finished"])
    }

    @Test func aMissingFileFailsWithoutAStream() async throws {
        let files = try AudioFiles()
        let rig = try EngineRig()
        let request = EngineRig.request("A", files.directory.appendingPathComponent("absent.flac"))
        await #expect(throws: (any Error).self) { try await rig.engine.play(request) }
        guard case .failed = rig.engine.status else {
            Issue.record("expected a failed status, got \(rig.engine.status)")
            return
        }
    }
}
