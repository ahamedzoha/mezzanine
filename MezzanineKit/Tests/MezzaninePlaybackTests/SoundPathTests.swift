import Foundation
import AVFAudio
import Testing
import MezzanineKit
@testable import MezzaninePlayback

/// The equalizer, the limiter's place in the path and the leveling gain, measured.
@Suite(.serialized) @MainActor struct SoundPathTests {
    static let rate = 44_100.0

    private func sine(_ frequency: Double, amplitude: Float) -> (Int) -> Float {
        { amplitude * Float(sin(2 * .pi * frequency * Double($0) / Self.rate)) }
    }

    /// Output frames equal the file's samples, `latency` frames late.
    private func isUntouched(_ rig: EngineRig, _ url: URL, _ range: Range<Int>) throws -> Bool {
        let samples = try AudioFiles.samples(url)
        let late = rig.latency
        return largestDifference(rig.left[(range.lowerBound + late)..<(range.upperBound + late)], samples.left[range]) == 0
            && largestDifference(rig.right[(range.lowerBound + late)..<(range.upperBound + late)], samples.right[range]) == 0
    }

    private func rms(_ samples: ArraySlice<Float>) -> Float {
        (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
    }

    @Test func fullScaleAudioPassesUntouchedWhenNothingCanBoostIt() async throws {
        let files = try AudioFiles()
        let hot = try files.noise("hot", seconds: 2, seed: 21, amplitude: 1, flac: true)
        for settings in [EqualizerSettings.flat, EqualizerSettings(isEnabled: true),
                         EqualizerSettings(isEnabled: false, preampDB: 3, gains: [6, 6])] {
            let rig = try EngineRig()
            rig.engine.equalizer = settings
            try await rig.engine.play(EngineRig.request("A", hot, seconds: 2))
            try await rig.render(1)
            #expect(!rig.engine.isLimiterEngaged)
            #expect(rig.latency == 88)
            #expect(try isUntouched(rig, hot, 0..<44_000))
        }
    }

    @Test func switchingTheEqualizerOffLeavesTheSamplesIdenticalAgain() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 3, seed: 22)
        let rig = try EngineRig()
        try await rig.engine.play(EngineRig.request("A", a, seconds: 3))
        try await rig.render(frames: 22_050)
        var boosted = EqualizerSettings(isEnabled: true)
        boosted.apply(.bassBoost)
        rig.engine.equalizer = boosted
        #expect(rig.engine.isLimiterEngaged)
        try await rig.render(frames: 22_050)
        let samples = try AudioFiles.samples(a)
        #expect(largestDifference(rig.left[30_088..<40_088], samples.left[30_000..<40_000]) > 0.01)
        rig.engine.equalizer.isEnabled = false
        #expect(!rig.engine.isLimiterEngaged)
        try await rig.render(frames: 44_100)
        // After the limiter's 10 ms hand-back, bit for bit.
        #expect(try isUntouched(rig, a, 46_000..<80_000))
    }

    @Test func aLimiterEngagedBelowItsThresholdChangesNothing() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 3, seed: 23)
        let b = try files.noise("b", seconds: 1, seed: 24)
        let rig = try EngineRig()
        try await rig.engine.play(EngineRig.request("A", a, seconds: 3))
        try await rig.render(frames: 20_000)
        // A boosted follower arrives mid-song: the limiter goes in, then out again.
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1, gain: 3))
        #expect(rig.engine.isLimiterEngaged)
        try await rig.render(frames: 20_000)
        rig.engine.enqueueNext(nil)
        #expect(!rig.engine.isLimiterEngaged)
        try await rig.render(frames: 40_000)
        // No tick and no skipped sample at either switch: while engaged the limiter's output
        // is within a rounding step of its input; outside, it is the input.
        let samples = try AudioFiles.samples(a)
        #expect(largestDifference(rig.left[88..<79_088], samples.left[0..<79_000]) < 1e-6)
        #expect(try isUntouched(rig, a, 0..<19_900))
        #expect(try isUntouched(rig, a, 41_000..<79_000))
    }

    @Test func theLimiterHoldsABoostedSignalUnderFullScale() async throws {
        let files = try AudioFiles()
        let loud = try files.make("loud", seconds: 2, left: sine(440, amplitude: 0.9), right: sine(440, amplitude: 0.9))
        let rig = try EngineRig()
        try await rig.engine.play(EngineRig.request("A", loud, seconds: 2, gain: 6))
        #expect(rig.engine.isLimiterEngaged)
        try await rig.render(1)
        let peak = rig.left.map(abs).max() ?? 0
        print("XFADE test limiter peak \(peak)")
        #expect(peak > 0.9 && peak <= 1)
    }

    @Test func bandsActOnTheirFrequencyUnderTheHeadroomPreamp() async throws {
        let files = try AudioFiles()
        // 1 kHz on the left, 125 Hz on the right.
        let a = try files.make("a", seconds: 2, left: sine(1_000, amplitude: 0.25), right: sine(125, amplitude: 0.25))
        var settings = EqualizerSettings(isEnabled: true)
        settings.setGain(6, band: 5)
        let rig = try EngineRig()
        rig.engine.equalizer = settings
        try await rig.engine.play(EngineRig.request("A", a, seconds: 2))
        try await rig.render(1.5)
        let reference = Float(0.25 / 2.0.squareRoot())
        let middle = rms(rig.left[22_050..<60_000]) / reference
        let low = rms(rig.right[22_050..<60_000]) / reference
        print("XFADE test EQ 1 kHz x\(middle) 125 Hz x\(low)")
        // +6 dB at 1 kHz under a -6 dB pre-amp is level; 125 Hz gets (nearly) only the pre-amp.
        #expect(abs(20 * log10(middle)) < 0.5)
        #expect(abs(20 * log10(low) + 6) < 0.8)
    }

    @Test func holdingToCompareKeepsThePreampOnly() async throws {
        let files = try AudioFiles()
        let a = try files.noise("a", seconds: 2, seed: 25)
        var settings = EqualizerSettings(isEnabled: true)
        settings.apply(.loudness)
        let rig = try EngineRig()
        rig.engine.equalizer = settings
        rig.engine.isComparingEqualizer = true
        try await rig.engine.play(EngineRig.request("A", a, seconds: 2))
        try await rig.render(1)
        #expect(rig.engine.isLimiterEngaged)
        let gain = Float(pow(10, settings.headroomPreampDB / 20))
        let samples = try AudioFiles.samples(a)
        #expect(settings.headroomPreampDB == -4)
        #expect(largestDifference(rig.left[88..<40_088], samples.left[0..<40_000].map { $0 * gain }[...]) < 1e-5)
        rig.engine.isComparingEqualizer = false
        try await rig.render(0.5)
        let after = zip(rig.left[50_088..<60_088], samples.left[50_000..<60_000]).map { abs($0 - $1 * gain) }.max() ?? 0
        #expect(after > 0.01)
    }

    @Test func changingTheCurrentGainGlidesWithoutAStep() async throws {
        let files = try AudioFiles()
        let a = try files.level("a", left: 0.5, seconds: 2)
        let rig = try EngineRig(limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 2))
        try await rig.render(frames: 10_000)
        rig.engine.updateCurrentGain(-6)
        try await rig.render(frames: 10_000)
        let scale = Float(pow(10, -6.0 / 20))
        #expect(rig.left[0..<10_000].allSatisfy { $0 == 0.5 })
        #expect(abs(rig.left[19_000] - 0.5 * scale) < 1e-6)
        let largestStep = (10_000..<20_000).map { abs(rig.left[$0] - rig.left[$0 - 1]) }.max() ?? 1
        // 10 ms from one level to the other.
        #expect(largestStep <= (0.5 - 0.5 * scale) / 441 * 1.05)
        #expect(rig.engine.current?.gainDB == -6)
    }

    @Test func changingTheGainUnderASharedDeckFollowerStaysSmooth() async throws {
        let files = try AudioFiles()
        let a = try files.level("a", left: 0.5, seconds: 2)
        let b = try files.level("b", right: 0.5, seconds: 1)
        let rig = try EngineRig(limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 2))
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1))
        try await rig.render(frames: 20_000)
        // What the owner does when leveling changes: the current gain, then the follower's.
        rig.engine.updateCurrentGain(-6)
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1, gain: -6))
        try await rig.render(frames: 120_000)
        let level = 0.5 * Float(pow(10, -6.0 / 20))
        let largestStep = (1..<88_200).map { abs(rig.left[$0] - rig.left[$0 - 1]) }.max() ?? 1
        #expect(largestStep <= (0.5 - level) / 441 * 1.05)
        #expect(abs(rig.left[88_199] - level) < 1e-6)
        #expect(rig.left[88_200] == 0)
        #expect(abs(rig.right[88_200] - level) < 1e-6)
        #expect(rig.right[88_199] == 0)
        #expect(rig.events == ["started A", "needsNext", "ended A", "started B", "needsNext", "ended B", "finished"])
    }

    @Test func aFollowerWithANewGainIsScheduledAgain() async throws {
        let files = try AudioFiles()
        let a = try files.level("a", left: 0.5, seconds: 1)
        let b = try files.level("b", right: 0.5, seconds: 1)
        let rig = try EngineRig(limiter: false)
        try await rig.engine.play(EngineRig.request("A", a, seconds: 1))
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1))
        try await rig.render(frames: 10_000)
        rig.engine.enqueueNext(EngineRig.request("B", b, seconds: 1, gain: -12))
        try await rig.render(frames: 50_000)
        #expect(rig.left[0..<44_100].allSatisfy { $0 == 0.5 })
        // The new gain from the first sample, and still no gap.
        let expected = 0.5 * Float(pow(10, -12.0 / 20))
        #expect(abs(rig.right[44_100] - expected) < 1e-6)
        #expect(abs(rig.right[50_000] - expected) < 1e-6)
    }

    @Test func aMonoFilePlaysThroughTheDeckUnits() async throws {
        let files = try AudioFiles()
        let url = files.directory.appendingPathComponent("mono.wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1))
        try autoreleasepool {
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100))
            buffer.frameLength = 44_100
            let data = try #require(buffer.floatChannelData)
            for frame in 0..<44_100 { data[0][frame] = 0.25 }
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Self.rate, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            ], commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buffer)
        }
        let rig = try EngineRig()
        try await rig.engine.play(EngineRig.request("A", url, seconds: 1))
        try await rig.render(0.5)
        #expect(rig.left[1_000] > 0.1)
        #expect(rig.left[1_000] == rig.right[1_000])
    }
}
