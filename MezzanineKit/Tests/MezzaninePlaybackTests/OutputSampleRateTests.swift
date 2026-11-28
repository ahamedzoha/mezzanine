import Foundation
import Testing
import MezzanineKit
@testable import MezzaninePlayback

@Suite @MainActor struct OutputSampleRateTests {
    @Test func switchesAndPutsTheOriginalBack() async {
        let devices = FakeRateDevices(current: 48_000)
        let output = OutputSampleRate(devices: devices)
        #expect(await output.apply(trackRate: 44_100))
        #expect(devices.rate == 44_100)
        #expect(await output.apply(trackRate: 96_000))
        // The original stays the one from before the first change.
        output.restoreAll()
        #expect(devices.rate == 48_000)
        #expect(output.changedDevices.isEmpty)
        #expect(devices.sets == ["fake-dac 44100", "fake-dac 96000", "fake-dac 48000"])
    }

    @Test func leavesAMatchingOrUnknownRateAlone() async {
        let devices = FakeRateDevices(current: 48_000)
        let output = OutputSampleRate(devices: devices)
        #expect(output.target(trackRate: 48_000) == nil)
        #expect(output.target(trackRate: nil) == nil)
        #expect(await output.apply(trackRate: 48_000) == false)
        output.restoreAll()
        #expect(devices.sets.isEmpty)
    }

    @Test func usesTheNearestSupportedRate() {
        let devices = FakeRateDevices(rates: [44_100, 48_000], current: 48_000)
        let output = OutputSampleRate(devices: devices)
        // 22.05 kHz isn't offered: its double is.
        #expect(output.target(trackRate: 22_050) == 44_100)
    }

    @Test func goingBackToTheOriginalForgetsTheDevice() async {
        let devices = FakeRateDevices(current: 48_000)
        let output = OutputSampleRate(devices: devices)
        await output.apply(trackRate: 44_100)
        await output.apply(trackRate: 48_000)
        #expect(output.changedDevices.isEmpty)
    }

    @Test func aRateChangedElsewhereIsNotRestored() async {
        let devices = FakeRateDevices(current: 48_000)
        let output = OutputSampleRate(devices: devices)
        await output.apply(trackRate: 44_100)
        devices.changeElsewhere(to: 96_000)
        output.restoreAll()
        #expect(devices.rate == 96_000)
        #expect(output.changedDevices.isEmpty)
    }

    @Test func aChangedOutputPutsTheOldDeviceBack() async {
        let devices = FakeRateDevices(current: 48_000)
        devices.add("fake-speakers", rates: [44_100, 48_000], current: 48_000)
        let output = OutputSampleRate(devices: devices)
        await output.apply(trackRate: 96_000)
        devices.select("fake-speakers")
        await output.apply(trackRate: 44_100)
        #expect(output.changedDevices == ["fake-dac", "fake-speakers"])
        output.restoreInactive()
        #expect(output.changedDevices == ["fake-speakers"])
        devices.select("fake-dac")
        #expect(devices.rate == 48_000)
    }

    @Test func aRateInsideARangeIsMatched() async {
        let devices = FakeRateDevices(ranges: [44_100...192_000], current: 48_000)
        let output = OutputSampleRate(devices: devices)
        // The range holds the current rate too; the track's rate is still what counts.
        #expect(output.target(trackRate: 96_000) == 96_000)
        #expect(output.target(trackRate: 44_100) == 44_100)
        #expect(output.target(trackRate: 48_000) == nil)
        await output.apply(trackRate: 96_000)
        #expect(devices.rate == 96_000)
        output.restoreAll()
        #expect(devices.rate == 48_000)
    }

    @Test func restoringBeforeAChangeHasShownStillRestores() async throws {
        let devices = FakeRateDevices(current: 48_000, delay: .milliseconds(150))
        let output = OutputSampleRate(devices: devices)
        let switching = Task { await output.apply(trackRate: 44_100) }
        while devices.sets.isEmpty { await Task.yield() }
        // Stopped (or quitting) while the device still reports the old rate.
        output.restoreAll()
        _ = await switching.value
        try await Task.sleep(for: .milliseconds(250))
        #expect(devices.finalRate == 48_000)
        #expect(devices.rate == 48_000)
        #expect(output.changedDevices.isEmpty)
    }

    @Test func aSecondSwitchBeforeTheFirstHasShownKeepsTheOriginal() async throws {
        let devices = FakeRateDevices(current: 48_000, delay: .milliseconds(100))
        let output = OutputSampleRate(devices: devices)
        await output.apply(trackRate: 44_100)
        let first = Task { await output.apply(trackRate: 96_000) }
        while devices.sets.count < 2 { await Task.yield() }
        // Asked for the rate the device still reports: it is not where it is heading.
        await output.apply(trackRate: 44_100)
        _ = await first.value
        try await Task.sleep(for: .milliseconds(200))
        #expect(devices.rate == 44_100)
        output.restoreAll()
        try await Task.sleep(for: .milliseconds(200))
        #expect(devices.rate == 48_000)
    }

    @Test func anUnknownRatePutsTheDeviceBack() async {
        let devices = FakeRateDevices(current: 48_000)
        let output = OutputSampleRate(devices: devices)
        #expect(!output.needsChange(trackRate: nil))
        await output.match(trackRate: 44_100)
        #expect(output.needsChange(trackRate: nil))
        await output.match(trackRate: nil)
        #expect(devices.rate == 48_000)
        #expect(output.changedDevices.isEmpty)
    }

    @Test func aRefusalLeavesNothingToRestore() async {
        let devices = FakeRateDevices()
        devices.add("fake-fixed", rates: [44_100, 48_000], current: 48_000, refuses: true)
        devices.select("fake-fixed")
        let output = OutputSampleRate(devices: devices)
        #expect(await output.apply(trackRate: 44_100) == false)
        #expect(output.changedDevices.isEmpty)
    }
}

/// The engine matching the output to each track, against a fake device.
@Suite(.serialized) @MainActor struct EngineRateMatchingTests {
    private struct Fixture {
        let files: AudioFiles
        let cd: URL, hires: URL, another: URL
        init() throws {
            files = try AudioFiles()
            cd = try files.noise("cd", seconds: 1, seed: 31)
            hires = try files.noise("hires", seconds: 1, seed: 32, rate: 96_000)
            another = try files.noise("another", seconds: 1, seed: 33)
        }
        var a: MusicTrackRequest { EngineRig.request("A", cd, seconds: 1, rate: 44_100) }
        var b: MusicTrackRequest { EngineRig.request("B", hires, seconds: 1, rate: 96_000) }
        var c: MusicTrackRequest { EngineRig.request("C", another, seconds: 1, rate: 44_100) }
    }

    private func rig(matching: Bool = true) throws -> (Fixture, FakeRateDevices, EngineRig) {
        let fixture = try Fixture()
        let devices = FakeRateDevices(current: 48_000)
        let rig = try EngineRig(rate: 48_000, devices: devices)
        rig.files = fixture.files
        rig.engine.matchesSampleRate = matching
        return (fixture, devices, rig)
    }

    @Test func switchesBetweenTracksAndRestoresOnStop() async throws {
        let (fixture, devices, rig) = try rig()
        try await rig.engine.play(fixture.a)
        #expect(devices.rate == 44_100)
        #expect(rig.engine.graphSampleRate == 44_100)
        rig.engine.enqueueNext(fixture.b)
        try await rig.render(frames: 22_050)
        // Nothing converted: the graph runs at the file's rate.
        let samples = try AudioFiles.samples(fixture.cd)
        #expect(largestDifference(rig.left[88..<22_050], samples.left[0..<21_962]) == 0)
        try await rig.render(frames: 22_050)
        try await rig.render(frames: 48_000)
        #expect(devices.rate == 96_000)
        #expect(rig.engine.graphSampleRate == 96_000)
        #expect(rig.events == ["started A", "needsNext", "ended A", "advancing B", "started B", "needsNext"])
        rig.engine.stop()
        #expect(devices.rate == 48_000)
        #expect(devices.sets == ["fake-dac 44100", "fake-dac 96000", "fake-dac 48000"])
    }

    @Test func tracksAtTheSameRateStillJoin() async throws {
        let (fixture, devices, rig) = try rig()
        try await rig.engine.play(fixture.a)
        rig.engine.enqueueNext(fixture.c)
        try await rig.render(frames: 60_000)
        #expect(rig.events == ["started A", "needsNext", "ended A", "started C", "needsNext"])
        #expect(devices.sets == ["fake-dac 44100"])
    }

    @Test func noCrossfadeAcrossARateChange() async throws {
        let (fixture, _, rig) = try rig()
        try await rig.engine.play(fixture.a)
        var follower = fixture.b
        follower.join = EngineRig.fade(0.5, outgoing: 1)
        rig.engine.enqueueNext(follower)
        try await rig.render(frames: 44_100)
        #expect(!rig.engine.isCrossfading)
        let samples = try AudioFiles.samples(fixture.cd)
        #expect(largestDifference(rig.left[88..<44_000], samples.left[0..<43_912]) == 0)
    }

    @Test func theEndOfTheQueueRestores() async throws {
        let (fixture, devices, rig) = try rig()
        try await rig.engine.play(fixture.a)
        while rig.engine.status == .playing { try await rig.render(frames: 512) }
        try await rig.drain()
        #expect(rig.engine.status == .ended)
        #expect(devices.rate == 48_000)
    }

    @Test func haltKeepsTheRateForWhatComesNext() async throws {
        let (fixture, devices, rig) = try rig()
        try await rig.engine.play(fixture.a)
        rig.engine.halt()
        #expect(devices.rate == 44_100)
        try await rig.engine.play(fixture.c)
        #expect(devices.sets == ["fake-dac 44100"])
        rig.engine.stop()
    }

    @Test func switchingMatchingOffRestoresAndPlaysOn() async throws {
        let (fixture, devices, rig) = try rig()
        try await rig.engine.play(fixture.a)
        try await rig.render(frames: 22_050)
        rig.engine.matchesSampleRate = false
        #expect(devices.rate == 48_000)
        try await rig.drain()
        #expect(rig.engine.status == .playing)
        #expect(rig.engine.graphSampleRate == 48_000)
        #expect(abs(rig.engine.position - 0.5) < 0.001)
        #expect(rig.events == ["started A", "needsNext"])
    }

    @Test func switchingMatchingOnWaitsForTheNextTrack() async throws {
        let (fixture, devices, rig) = try rig(matching: false)
        var first = fixture.a
        // At the graph's own rate: offline decks can't change rate under a running engine.
        first = EngineRig.request("A", try fixture.files.noise("dat", seconds: 1, seed: 34, rate: 48_000),
                                  seconds: 1, rate: 48_000)
        try await rig.engine.play(first)
        rig.engine.enqueueNext(fixture.b)
        try await rig.render(frames: 4_096)
        rig.engine.matchesSampleRate = true
        #expect(devices.sets.isEmpty)
        try await rig.render(frames: 48_000)
        try await rig.render(frames: 9_600)
        #expect(devices.rate == 96_000)
        #expect(rig.events == ["started A", "needsNext", "ended A", "advancing B", "started B", "needsNext"])
    }

    @Test func releasingTheRateWhilePausedAndTakingItBack() async throws {
        let (fixture, devices, rig) = try rig()
        try await rig.engine.play(fixture.a)
        try await rig.render(frames: 22_050)
        rig.engine.releaseOutputRate()
        #expect(devices.rate == 44_100)
        rig.engine.pause()
        rig.engine.releaseOutputRate()
        #expect(devices.rate == 48_000)
        rig.engine.resume()
        try await rig.drain()
        #expect(devices.rate == 44_100)
        #expect(rig.engine.status == .playing)
        #expect(abs(rig.engine.position - 0.5) < 0.001)
        let before = rig.left.count
        try await rig.render(frames: 8_000)
        let samples = try AudioFiles.samples(fixture.cd)
        #expect(largestDifference(rig.left[(before + 88)..<(before + 8_000)], samples.left[22_050..<29_962]) == 0)
    }

    @Test func pausingWhileTheOutputSwitchesStaysPaused() async throws {
        let (fixture, _, rig) = try rig()
        try await rig.engine.play(fixture.a)
        try await rig.render(frames: 4_096)
        rig.engine.enqueueNext(fixture.b)
        // Run to the join, where the engine goes to load the follower.
        while rig.engine.status == .playing { _ = try rig.engine.renderOffline(frames: 512) }
        #expect(rig.engine.status == .loading)
        rig.engine.pause()
        try await rig.drain()
        #expect(rig.engine.status == .paused)
        #expect(rig.engine.current?.track.title == "B")
    }

    /// A newer start arrives while the output is still switching for the one before.
    private func overtaken(by second: (Fixture) throws -> MusicTrackRequest,
                           after: (EngineRig) -> Void = { _ in }) async throws -> (FakeRateDevices, EngineRig) {
        let fixture = try Fixture()
        let devices = FakeRateDevices(current: 48_000, delay: .milliseconds(150))
        let rig = try EngineRig(rate: 48_000, devices: devices)
        rig.files = fixture.files
        rig.engine.matchesSampleRate = true
        let first = Task { try await rig.engine.play(fixture.a) }
        while devices.sets.isEmpty { await Task.yield() }
        let next = try second(fixture)
        try await rig.engine.play(next)
        await #expect(throws: CancellationError.self) { try await first.value }
        after(rig)
        try await Task.sleep(for: .milliseconds(300))
        return (devices, rig)
    }

    @Test func overtakenByATrackAtTheOriginalRate() async throws {
        let (devices, rig) = try await overtaken { fixture in
            EngineRig.request("N", try fixture.files.noise("n", seconds: 1, seed: 61, rate: 48_000),
                              seconds: 1, rate: 48_000)
        }
        #expect(devices.rate == 48_000)
        #expect(devices.finalRate == 48_000)
        #expect(rig.engine.graphSampleRate == 48_000)
        #expect(rig.engine.outputRate?.changedDevices.isEmpty == true)
    }

    @Test func overtakenByATrackAtTheSameRate() async throws {
        let (devices, rig) = try await overtaken { $0.c }
        #expect(devices.rate == 44_100)
        #expect(rig.engine.graphSampleRate == 44_100)
        rig.engine.stop()
        try await Task.sleep(for: .milliseconds(250))
        #expect(devices.rate == 48_000)
    }

    @Test func overtakenByATrackAtAThirdRate() async throws {
        let (devices, rig) = try await overtaken { $0.b }
        #expect(devices.rate == 96_000)
        #expect(rig.engine.graphSampleRate == 96_000)
        rig.engine.stop()
        try await Task.sleep(for: .milliseconds(250))
        #expect(devices.rate == 48_000)
    }

    @Test func overtakenByATrackThatCannotPlayRestores() async throws {
        let fixture = try Fixture()
        let devices = FakeRateDevices(current: 48_000, delay: .milliseconds(150))
        let rig = try EngineRig(rate: 48_000, devices: devices)
        rig.files = fixture.files
        rig.engine.matchesSampleRate = true
        let first = Task { try await rig.engine.play(fixture.a) }
        while devices.sets.isEmpty { await Task.yield() }
        // Nothing to open and nothing to stream: the rate it would have wanted isn't known.
        let broken = EngineRig.request("N", fixture.files.directory.appendingPathComponent("absent.flac"))
        await #expect(throws: (any Error).self) { try await rig.engine.play(broken) }
        await #expect(throws: CancellationError.self) { try await first.value }
        try await Task.sleep(for: .milliseconds(400))
        #expect(devices.rate == 48_000)
        #expect(devices.finalRate == 48_000)
    }

    @Test func stoppingWhileTheOutputSwitchesRestores() async throws {
        let fixture = try Fixture()
        let devices = FakeRateDevices(current: 48_000, delay: .milliseconds(150))
        let rig = try EngineRig(rate: 48_000, devices: devices)
        rig.files = fixture.files
        rig.engine.matchesSampleRate = true
        let first = Task { try await rig.engine.play(fixture.a) }
        while devices.sets.isEmpty { await Task.yield() }
        rig.engine.stop()
        await #expect(throws: CancellationError.self) { try await first.value }
        try await Task.sleep(for: .milliseconds(300))
        #expect(devices.rate == 48_000)
        #expect(devices.finalRate == 48_000)
    }

    @Test func halfwayHaltThenStopRestores() async throws {
        let fixture = try Fixture()
        let devices = FakeRateDevices(current: 48_000, delay: .milliseconds(150))
        let rig = try EngineRig(rate: 48_000, devices: devices)
        rig.files = fixture.files
        rig.engine.matchesSampleRate = true
        let first = Task { try await rig.engine.play(fixture.a) }
        while devices.sets.isEmpty { await Task.yield() }
        // The owner goes to fetch another song, and then gives up on it.
        rig.engine.halt()
        await #expect(throws: CancellationError.self) { try await first.value }
        rig.engine.stop()
        try await Task.sleep(for: .milliseconds(300))
        #expect(devices.rate == 48_000)
    }

    @Test func aTrackInsideADeviceRangeSwitchesTheEngine() async throws {
        let fixture = try Fixture()
        let devices = FakeRateDevices(ranges: [44_100...192_000], current: 48_000)
        let rig = try EngineRig(rate: 48_000, devices: devices)
        rig.files = fixture.files
        rig.engine.matchesSampleRate = true
        try await rig.engine.play(fixture.b)
        #expect(devices.rate == 96_000)
        #expect(rig.engine.graphSampleRate == 96_000)
        // And a follower at another rate in the range is not scheduled behind it.
        rig.engine.enqueueNext(fixture.a)
        try await rig.render(frames: 96_000 + 9_600)
        #expect(devices.rate == 44_100)
        #expect(rig.events.contains("advancing A"))
        rig.engine.stop()
    }

    @Test func withoutMatchingTheDeviceIsNeverTouched() async throws {
        let (fixture, devices, rig) = try rig(matching: false)
        try await rig.engine.play(fixture.a)
        try await rig.render(frames: 4_096)
        rig.engine.stop()
        #expect(devices.sets.isEmpty)
        #expect(rig.engine.graphSampleRate == 48_000)
    }
}
