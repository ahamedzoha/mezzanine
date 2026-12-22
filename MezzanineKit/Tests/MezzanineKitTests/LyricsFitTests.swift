import Foundation
import Testing
@testable import MezzanineKit

/// Vocal timelines and lyrics here are invented: singing as a list of sung stretches, one
/// sample every half second like `VocalActivity`.
struct LyricsFitTests {
    static func vocals(length: TimeInterval, sung: [ClosedRange<TimeInterval>], level: Double = 0.7) -> [LyricsFit.VocalSample] {
        stride(from: 0.5, through: length, by: 0.5).map { t in
            LyricsFit.VocalSample(time: t, singing: sung.contains { $0.contains(t) } ? level : 0.03)
        }
    }

    static func lyrics(_ starts: [TimeInterval]) -> Lyrics {
        Lyrics(lines: starts.map { LyricLine(start: $0, text: "line at \($0)") }, isTimed: true, provider: "Test")
    }

    /// Verse 10–70 s, break 70–92 s, verse 92–150 s, outro to 170 s.
    static let song = vocals(length: 170, sung: [10...70, 92...150])

    @Test func linesInTheSungPartsFit() {
        let starts = Array(stride(from: 11.0, through: 68, by: 4.5)) + Array(stride(from: 93.0, through: 148, by: 4.5))
        let report = LyricsFit.check(Self.lyrics(starts), vocals: Self.song)
        #expect(report.verdict == .fits)
        #expect(report.misplaced == 0)
        #expect(report.lines == starts.count)
    }

    @Test func linesTimedToAnotherCutAreAMisfit() {
        // The same words timed 15 s later: the second verse's lines run through the outro.
        let starts = Array(stride(from: 26.0, through: 84, by: 4.5)) + Array(stride(from: 108.0, through: 164, by: 4.5))
        let report = LyricsFit.check(Self.lyrics(starts), vocals: Self.song)
        #expect(report.verdict == .misfit)
        #expect(report.misplaced >= 4)
    }

    @Test func aFewStrayLinesStillFit() {
        // Three lines in the break (a spoken bit the classifier missed): under the minimum.
        let starts = Array(stride(from: 11.0, through: 68, by: 4.5)) + [76, 80, 84] + Array(stride(from: 93.0, through: 148, by: 4.5))
        let report = LyricsFit.check(Self.lyrics(starts), vocals: Self.song)
        #expect(report.misplaced == 3)
        #expect(report.verdict == .fits)
    }

    @Test func manyLinesButASmallShareStillFit() {
        // Four misplaced out of 40 is 10 %: below the share that marks another cut.
        let sung = Array(stride(from: 11.0, through: 69, by: 1.6)) + Array(stride(from: 93.0, through: 149, by: 30))
        let starts = Array(sung.prefix(36)) + [75, 79, 83, 87]
        let report = LyricsFit.check(Self.lyrics(starts), vocals: Self.song)
        #expect(report.misplaced == 4)
        #expect(report.lines == 40)
        #expect(report.verdict == .fits)
    }

    @Test func linesNearAStretchEdgeCountAsSung() {
        // A line half a second into the break, one half a second before the next verse.
        let report = LyricsFit.check(Self.lyrics([70.5, 91.5]), vocals: Self.song)
        #expect(report.misplaced == 0)
    }

    @Test func shortPausesAreNotStretches() {
        // Breaths of 3 s between lines never count.
        let breathy = Self.vocals(length: 60, sung: [0...10, 13...25, 28...40, 43...60])
        let report = LyricsFit.check(Self.lyrics([11, 11.5, 12, 26, 26.5, 41, 41.5, 42]), vocals: breathy)
        #expect(report.misplaced == 0)
    }

    @Test func littleSingingHeardIsUnknown() {
        // The classifier barely hears a voice: no verdict, the lyrics keep their timing.
        let faint = Self.vocals(length: 170, sung: [10...70, 92...150], level: 0.1)
        let report = LyricsFit.check(Self.lyrics(Array(stride(from: 26.0, through: 164, by: 4.5))), vocals: faint)
        #expect(report.verdict == .unknown)
    }

    @Test func wordlessLinesAreIgnored() {
        var lyrics = Self.lyrics([75, 79, 83, 87])
        lyrics.lines = lyrics.lines.map { LyricLine(start: $0.start, text: " ") }
        let report = LyricsFit.check(lyrics, vocals: Self.song)
        #expect(report.lines == 0)
        #expect(report.verdict == .unknown)
    }

    @Test func untimedKeepsTheWordsAndDropsTheTiming() {
        let timed = Self.lyrics([1, 2, 3])
        let plain = timed.untimed
        #expect(!plain.isTimed)
        #expect(plain.lines.map(\.text) == timed.lines.map(\.text))
        #expect(plain.lines.allSatisfy { $0.start == nil })
        #expect(plain.provider == "Test")
        #expect(plain.lineIndex(at: 2.5) == nil)
    }

    @Test func fingerprintFollowsTheTimings() {
        let a = Self.lyrics([1, 2, 3])
        var sameTimes = a
        sameTimes.lines[0].text = "other words"
        #expect(LyricsFit.fingerprint(a) == LyricsFit.fingerprint(sameTimes))
        #expect(LyricsFit.fingerprint(a) != LyricsFit.fingerprint(Self.lyrics([1, 2, 3.5])))
    }
}

/// The real classifier over `Fixtures/tones.ogg` (two sine tones, no voice).
@Suite(.serialized) struct VocalActivityTests {
    @Test func hearsNoSingingInTones() async throws {
        let url = try DecodedCopyTests.tonesURL()
        let samples = try await VocalActivity.analyze(url)
        #expect(samples.count >= 4)
        #expect(samples.map(\.time) == samples.map(\.time).sorted())
        #expect(samples.allSatisfy { $0.singing < 0.3 })
    }

    @Test func storeChecksOnceAndKeepsTheReport() async throws {
        let url = try DecodedCopyTests.tonesURL()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("fit-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let lyrics = LyricsFitTests.lyrics([0.5, 1, 1.5, 2, 2.5])

        let store = LyricsFitStore(file: file)
        #expect(await store.cached(partID: 7, lyrics: lyrics) == nil)
        let report = try #require(await store.report(partID: 7, lyrics: lyrics, fileURL: url))
        #expect(report.verdict == .unknown)

        // Kept on disk: a new store answers without the file.
        let reopened = LyricsFitStore(file: file)
        #expect(await reopened.cached(partID: 7, lyrics: lyrics) == report)
        let missing = URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString).caf")
        #expect(await reopened.report(partID: 7, lyrics: lyrics, fileURL: missing) == report)
        // Other timings are another check.
        #expect(await reopened.cached(partID: 7, lyrics: LyricsFitTests.lyrics([0.5, 1])) == nil)
        #expect(await reopened.report(partID: 8, lyrics: lyrics, fileURL: missing) == nil)
    }
}
