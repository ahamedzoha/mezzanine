import Foundation
import SoundAnalysis
import Synchronization

/// Whether a song's timed lyrics fit the recording that plays, judged from where singing is heard.
///
/// LRCLIB's timings are crowd-made and often copied from another cut of the song (a single with a
/// longer intro, a live take): lines then scroll through instrumental stretches while the verse is
/// sung elsewhere, and no constant offset fixes it. A line that starts inside a long quiet
/// stretch (no singing for `quietMinimum` seconds) is misplaced; enough of them and the timing
/// is for another recording. Measured on 45 library songs (2026-12-22): the two different-cut
/// songs had 25–34 % of their lines misplaced, every fitting song 8 % or fewer.
///
/// When the classifier hears too little singing anywhere (rap over loud beats, some electronic
/// mixes) the answer is `unknown` and the lyrics keep their timing.
public enum LyricsFit {
    /// Bump when the rule changes: stored verdicts carry it in their key.
    public static let version = 1

    public enum Verdict: String, Sendable, Codable, Hashable {
        case fits, misfit, unknown
    }

    /// How sure the classifier is that someone sings around `time` (0…1).
    public struct VocalSample: Sendable, Hashable {
        public var time: TimeInterval
        public var singing: Double
        public init(time: TimeInterval, singing: Double) {
            self.time = time
            self.singing = singing
        }
    }

    public struct Report: Sendable, Hashable, Codable {
        public var verdict: Verdict
        /// Lines that start inside a quiet stretch.
        public var misplaced: Int
        /// Lines with words and a start.
        public var lines: Int
        /// Share of the song where singing is clearly heard.
        public var sungShare: Double
    }

    static let smoothing: TimeInterval = 1
    static let quietLevel = 0.12
    static let quietMinimum: TimeInterval = 6
    /// A line this close to a stretch's edge is counted as sung (breaths, late entries).
    static let edgeMargin: TimeInterval = 1
    static let sungLevel = 0.3
    static let sungShareMinimum = 0.2
    static let misplacedMinimum = 4
    static let misplacedShare = 0.15

    public static func check(_ lyrics: Lyrics, vocals: [VocalSample]) -> Report {
        let starts = lyrics.lines.compactMap { line -> TimeInterval? in
            guard let start = line.start, !line.text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return start
        }
        let smoothed = smooth(vocals)
        let sungShare = smoothed.isEmpty ? 0 : Double(smoothed.filter { $0.singing >= sungLevel }.count) / Double(smoothed.count)
        let stretches = quietStretches(smoothed)
        let misplaced = starts.filter { start in
            stretches.contains { start >= $0.lowerBound + edgeMargin && start <= $0.upperBound - edgeMargin }
        }.count
        let verdict: Verdict
        if starts.isEmpty || sungShare < sungShareMinimum {
            verdict = .unknown
        } else if misplaced >= misplacedMinimum, Double(misplaced) >= misplacedShare * Double(starts.count) {
            verdict = .misfit
        } else {
            verdict = .fits
        }
        return Report(verdict: verdict, misplaced: misplaced, lines: starts.count, sungShare: sungShare)
    }

    /// Each sample averaged with its neighbours within `smoothing` seconds.
    static func smooth(_ vocals: [VocalSample]) -> [VocalSample] {
        var result: [VocalSample] = []
        result.reserveCapacity(vocals.count)
        var low = 0, high = 0, sum = 0.0
        for sample in vocals {
            while high < vocals.count, vocals[high].time <= sample.time + smoothing {
                sum += vocals[high].singing
                high += 1
            }
            while vocals[low].time < sample.time - smoothing {
                sum -= vocals[low].singing
                low += 1
            }
            result.append(VocalSample(time: sample.time, singing: sum / Double(high - low)))
        }
        return result
    }

    /// Stretches of at least `quietMinimum` seconds where the smoothed singing stays under
    /// `quietLevel`, the song's start and end included.
    static func quietStretches(_ smoothed: [VocalSample]) -> [ClosedRange<TimeInterval>] {
        var stretches: [ClosedRange<TimeInterval>] = []
        var start: TimeInterval?
        for sample in smoothed {
            if sample.singing < quietLevel {
                if start == nil { start = sample.time }
            } else if let began = start {
                if sample.time - began >= quietMinimum { stretches.append(began...sample.time) }
                start = nil
            }
        }
        if let began = start, let last = smoothed.last?.time, last - began >= quietMinimum {
            stretches.append(began...last)
        }
        return stretches
    }

    /// A short stable name for a set of line timings (stored verdicts are kept per lyrics).
    public static func fingerprint(_ lyrics: Lyrics) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for line in lyrics.lines {
            let stamp = line.start.map { String(Int(($0 * 100).rounded())) } ?? "-"
            for byte in (stamp + ";").utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        }
        return String(hash, radix: 16)
    }
}

extension Lyrics {
    /// The same words without timing, for lyrics timed to another recording.
    public var untimed: Lyrics {
        Lyrics(lines: lines.map { LyricLine(text: $0.text) }, isTimed: false, provider: provider)
    }
}

public enum VocalActivityError: Error, Sendable {
    case noSamples
}

/// Where singing is heard in an audio file, from Apple's on-device sound classifier
/// (SoundAnalysis, `version1`: about 1.2 s of CPU for a four-minute song). Nothing leaves the Mac.
public enum VocalActivity {
    static let voiceLabels = ["singing", "male_singing", "female_singing", "choir", "rapping", "humming", "yodeling", "speech"]

    /// One sample every half second (one-second windows, half overlapping).
    public static func analyze(_ url: URL) async throws -> [LyricsFit.VocalSample] {
        let analyzer = try SNAudioFileAnalyzer(url: url)
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        request.windowDuration = CMTime(seconds: 1, preferredTimescale: 48_000)
        request.overlapFactor = 0.5
        let collector = Collector()
        try analyzer.add(request, withObserver: collector)
        // The completion form keeps a pool thread free for the second or so it takes.
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            analyzer.analyze { _ in done.resume() }
        }
        let samples = collector.samples.withLock { $0 }.sorted { $0.time < $1.time }
        guard !samples.isEmpty else { throw VocalActivityError.noSamples }
        return samples
    }

    private final class Collector: NSObject, SNResultsObserving, Sendable {
        let samples = Mutex<[LyricsFit.VocalSample]>([])

        func request(_ request: SNRequest, didProduce result: SNResult) {
            guard let result = result as? SNClassificationResult else { return }
            let time = result.timeRange.start.seconds + result.timeRange.duration.seconds / 2
            let singing = VocalActivity.voiceLabels.compactMap { result.classification(forIdentifier: $0)?.confidence }.max() ?? 0
            samples.withLock { $0.append(LyricsFit.VocalSample(time: time, singing: singing)) }
        }
    }
}

/// Lyrics timing checks, kept on disk so each song's lyrics are checked once (per file part,
/// line timings and `LyricsFit.version`).
public actor LyricsFitStore {
    private let file: URL
    private var entries: [String: LyricsFit.Report]
    private var running: [String: Task<LyricsFit.Report?, Never>] = [:]

    public init(file: URL) {
        self.file = file
        entries = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: LyricsFit.Report].self, from: $0) } ?? [:]
    }

    public func cached(partID: Int, lyrics: Lyrics) -> LyricsFit.Report? { entries[Self.key(partID, lyrics)] }

    /// The stored report, or a new one from `fileURL` (analyzed off this actor, at utility
    /// priority). Nil if the file can't be analyzed.
    public func report(partID: Int, lyrics: Lyrics, fileURL: URL) async -> LyricsFit.Report? {
        let key = Self.key(partID, lyrics)
        if let known = entries[key] { return known }
        if let task = running[key] { return await task.value }
        let task = Task.detached(priority: .utility) { () -> LyricsFit.Report? in
            guard let vocals = try? await VocalActivity.analyze(fileURL) else { return nil }
            return LyricsFit.check(lyrics, vocals: vocals)
        }
        running[key] = task
        let result = await task.value
        running[key] = nil
        if let result {
            entries[key] = result
            save()
        }
        return result
    }

    static func key(_ partID: Int, _ lyrics: Lyrics) -> String {
        "\(partID)-\(LyricsFit.fingerprint(lyrics))-v\(LyricsFit.version)"
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: file, options: .atomic) }
    }
}
