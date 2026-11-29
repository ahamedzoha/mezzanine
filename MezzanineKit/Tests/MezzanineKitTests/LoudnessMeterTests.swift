import Foundation
import AVFoundation
import Testing
@testable import MezzanineKit

/// BS.1770 checks against known answers (EBU Tech 3341 style): a stereo 1 kHz sine of amplitude A
/// measures 20·log10(A) LUFS; a mono one 3 dB less.
@Suite struct LoudnessMeterTests {
    static func sine(_ amplitude: Float, hz: Double = 1000, seconds: Double, rate: Double) -> [Float] {
        let n = Int(seconds * rate)
        return (0..<n).map { amplitude * Float(sin(2 * Double.pi * hz * Double($0) / rate)) }
    }

    @Test func stereoSineAtMinus20() throws {
        for rate in [44_100.0, 48_000.0, 96_000.0] {
            let s = Self.sine(0.1, seconds: 10, rate: rate)
            let m = LoudnessMeter.measure(channels: [s, s], sampleRate: rate)
            let lufs = try #require(m.loudness)
            #expect(abs(lufs - -20) < 0.1, "rate \(rate): \(lufs)")
            #expect(abs(m.peak - 0.1) < 0.001)
        }
    }

    @Test func monoIsThreeDBQuieter() throws {
        let s = Self.sine(0.1, seconds: 10, rate: 48_000)
        let lufs = try #require(LoudnessMeter.measure(channels: [s], sampleRate: 48_000).loudness)
        #expect(abs(lufs - -23.01) < 0.1)
    }

    @Test func silenceIsGatedOut() throws {
        // 5 s of tone then 5 s of near silence: the gates leave the tone's loudness.
        let rate = 48_000.0
        let s = Self.sine(0.1, seconds: 5, rate: rate) + Array(repeating: Float(0.00001), count: Int(5 * rate))
        let lufs = try #require(LoudnessMeter.measure(channels: [s, s], sampleRate: rate).loudness)
        #expect(abs(lufs - -20) < 0.2)
        #expect(LoudnessMeter.measure(channels: [Array(repeating: 0, count: 48_000)], sampleRate: rate).loudness == nil)
    }

    @Test func gainMatchesPlexReference() {
        // Plex: a song at −6.54 LUFS gets −11.46 dB.
        let t = LoudnessMeter.Measurement(loudness: -6.54, peak: 0.97).trackLoudness
        #expect(abs((t.gain ?? 0) - -11.46) < 0.001)
        #expect(t.isMeasured)
        #expect(LoudnessMeter.Measurement(loudness: nil, peak: 0).trackLoudness.isMeasured == false)
    }

    @Test func measuresAFileAndStoresIt() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("tone.caf")
        let rate = 44_100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let s = Self.sine(0.25, seconds: 6, rate: rate)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count))!
            buffer.frameLength = AVAudioFrameCount(s.count)
            for c in 0..<2 { s.withUnsafeBufferPointer { buffer.floatChannelData![c].update(from: $0.baseAddress!, count: s.count) } }
            try file.write(from: buffer)
        }
        let store = LoudnessStore(file: dir.appendingPathComponent("loudness.json"))
        let m = try #require(await store.measurement(partID: 42, fileURL: url))
        #expect(abs((m.loudness ?? 0) - 20 * log10(0.25)) < 0.1)
        // Kept on disk.
        #expect(await LoudnessStore(file: dir.appendingPathComponent("loudness.json")).cached(partID: 42) == m)
    }
}
