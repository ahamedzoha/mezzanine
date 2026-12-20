import AVFoundation
import Foundation
import Testing
@testable import MezzanineKit

/// `Fixtures/tones.ogg`: 3 s of two sine tones (440 Hz left, 660 Hz right) made with ffmpeg's
/// Vorbis encoder; invented content.
@Suite(.serialized) struct DecodedCopyTests {
    static func tonesURL() throws -> URL {
        try #require(Bundle.module.url(forResource: "tones", withExtension: "ogg", subdirectory: "Fixtures"))
    }

    static func samples(_ url: URL, channel: Int = 0) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try? file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![channel], count: Int(buffer.frameLength)))
    }

    @Test func decodesTheWholeFileToFloatPCMMatchingAStraightRead() throws {
        let source = try Self.tonesURL()
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("dc-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: copy) }

        let frames = try DecodedCopy.write(from: source, to: copy)
        #expect(frames == 132_300)

        let file = try AVAudioFile(forReading: copy)
        #expect(file.length == frames)
        #expect(file.fileFormat.commonFormat == .pcmFormatFloat32)
        #expect(file.fileFormat.channelCount == 2)
        #expect(file.fileFormat.sampleRate == 44_100)
        // The same audio a read from the start gives, sample for sample.
        for channel in 0..<2 {
            let original = try Self.samples(source, channel: channel)
            let decoded = try Self.samples(copy, channel: channel)
            let n = min(original.count, decoded.count)
            #expect(n > 130_000)
            #expect(zip(original.prefix(n), decoded.prefix(n)).allSatisfy { $0 == $1 })
        }
    }

    @Test func seeksInTheCopyLandExactly() throws {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("dc-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: copy) }
        try DecodedCopy.write(from: try Self.tonesURL(), to: copy)
        let whole = try Self.samples(copy)
        let file = try AVAudioFile(forReading: copy)
        for start in [0, 1_234, 44_100, 100_001] {
            file.framePosition = AVAudioFramePosition(start)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2_048))
            try file.read(into: buffer, frameCount: 2_048)
            let got = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
            #expect(got == Array(whole[start..<start + got.count]))
        }
    }

    @Test func refusesWhatIsNotAudio() {
        let junk = FileManager.default.temporaryDirectory.appendingPathComponent("dc-\(UUID().uuidString).ogg")
        let copy = junk.deletingPathExtension().appendingPathExtension("caf")
        defer { try? FileManager.default.removeItem(at: junk); try? FileManager.default.removeItem(at: copy) }
        FileManager.default.createFile(atPath: junk.path, contents: Data(repeating: 7, count: 4_096))
        #expect(throws: (any Error).self) { try DecodedCopy.write(from: junk, to: copy) }
        #expect(!FileManager.default.fileExists(atPath: copy.path))
    }
}
