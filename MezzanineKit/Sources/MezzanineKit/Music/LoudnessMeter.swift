import Accelerate
import AVFoundation
import Foundation

/// Measures a song's loudness the way Plex does (ITU-R BS.1770 / EBU R128 integrated loudness,
/// plus the sample peak), for songs Plex hasn't analyzed yet. Plex measures new songs only in its
/// nightly maintenance; until then they would play un-leveled next to leveled ones.
public enum LoudnessMeter {
    /// Plex's leveling reference: `gain = reference − loudness` (a song at −6.54 LUFS gets −11.46 dB).
    public static let plexReferenceLUFS = -18.0

    public struct Measurement: Sendable, Hashable, Codable {
        /// Integrated loudness, LUFS; nil for silence.
        public var loudness: Double?
        /// Linear sample peak.
        public var peak: Double

        public init(loudness: Double?, peak: Double) {
            self.loudness = loudness
            self.peak = peak
        }

        /// As Plex would have stored it: track gain toward the reference, with the peak.
        public var trackLoudness: TrackLoudness {
            guard let loudness else { return TrackLoudness() }
            return TrackLoudness(gain: LoudnessMeter.plexReferenceLUFS - loudness, peak: peak, loudness: loudness)
        }
    }

    /// Reads and measures a whole file (anything AVAudioFile opens: FLAC, ALAC, MP3, AAC, WAV).
    public static func measure(fileURL: URL) throws -> Measurement {
        let file = try AVAudioFile(forReading: fileURL, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat
        let channels = Int(format.channelCount)
        var meter = Accumulator(sampleRate: format.sampleRate, channels: channels)
        let chunk: AVAudioFrameCount = 65_536
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { throw CocoaError(.fileReadUnknown) }
        while file.framePosition < file.length {
            try Task.checkCancellation()
            try file.read(into: buffer, frameCount: chunk)
            let frames = Int(buffer.frameLength)
            guard frames > 0, let data = buffer.floatChannelData else { break }
            meter.add((0..<channels).map { UnsafeBufferPointer(start: data[$0], count: frames) })
        }
        return meter.result()
    }

    /// Measures planar float samples (one array per channel); for tests and callers holding audio.
    public static func measure(channels: [[Float]], sampleRate: Double) -> Measurement {
        var meter = Accumulator(sampleRate: sampleRate, channels: channels.count)
        let copies = channels.map { channel -> UnsafeMutableBufferPointer<Float> in
            let copy = UnsafeMutableBufferPointer<Float>.allocate(capacity: channel.count)
            _ = copy.initialize(from: channel)
            return copy
        }
        defer { copies.forEach { $0.deallocate() } }
        meter.add(copies.map { UnsafeBufferPointer($0) })
        return meter.result()
    }

    /// Streaming BS.1770 meter: K-weighting per channel, mean square in 100 ms steps, 400 ms
    /// blocks overlapping by 75 %, absolute gate −70 LUFS, relative gate −10 LU.
    struct Accumulator {
        let channels: Int
        let stepFrames: Int
        private var filters: [KWeighting]
        /// Sum of squares of the current 100 ms step, per channel.
        private var stepSums: [Double]
        private var stepFilled = 0
        /// The last four steps' mean squares, per channel (a 400 ms block).
        private var recentSteps: [[Double]] = []
        private var blockPowers: [Double] = []
        private(set) var peak: Float = 0
        private var scratch: [Float] = []

        init(sampleRate: Double, channels: Int) {
            self.channels = max(1, channels)
            stepFrames = max(1, Int((sampleRate * 0.1).rounded()))
            filters = (0..<max(1, channels)).map { _ in KWeighting(sampleRate: sampleRate) }
            stepSums = Array(repeating: 0, count: max(1, channels))
        }

        /// Surround weights (BS.1770): 1.0 for front channels, 1.41 for surrounds, LFE left out.
        /// Files here are mono or stereo almost always; 5.1 assumes the L R C LFE Ls Rs order.
        private func weight(_ channel: Int) -> Double {
            guard channels >= 6 else { return 1 }
            switch channel {
            case 3: return 0
            case 4, 5: return 1.41
            default: return 1
            }
        }

        mutating func add<C: Collection>(_ input: C) where C.Element == UnsafeBufferPointer<Float> {
            let buffers = Array(input)
            guard buffers.count == channels, let frames = buffers.first?.count, frames > 0 else { return }
            if scratch.count < frames { scratch = Array(repeating: 0, count: frames) }
            // Peaks before weighting.
            for buffer in buffers {
                var m: Float = 0
                vDSP_maxmgv(buffer.baseAddress!, 1, &m, vDSP_Length(frames))
                peak = max(peak, m)
            }
            var offset = 0
            while offset < frames {
                let take = min(stepFrames - stepFilled, frames - offset)
                for c in 0..<channels {
                    let source = buffers[c].baseAddress! + offset
                    scratch.withUnsafeMutableBufferPointer { out in
                        filters[c].process(source, out.baseAddress!, take)
                        var sum: Float = 0
                        vDSP_svesq(out.baseAddress!, 1, &sum, vDSP_Length(take))
                        stepSums[c] += Double(sum)
                    }
                }
                stepFilled += take
                offset += take
                if stepFilled == stepFrames { closeStep() }
            }
        }

        private mutating func closeStep() {
            recentSteps.append(stepSums.map { $0 / Double(stepFrames) })
            stepSums = Array(repeating: 0, count: channels)
            stepFilled = 0
            if recentSteps.count > 4 { recentSteps.removeFirst() }
            guard recentSteps.count == 4 else { return }
            var power = 0.0
            for c in 0..<channels {
                power += weight(c) * recentSteps.reduce(0) { $0 + $1[c] } / 4
            }
            blockPowers.append(power)
        }

        static func lufs(_ power: Double) -> Double { -0.691 + 10 * log10(power) }

        func result() -> Measurement {
            let absolute = blockPowers.filter { $0 > 0 && Self.lufs($0) > -70 }
            guard !absolute.isEmpty else { return Measurement(loudness: nil, peak: Double(peak)) }
            let relativeGate = Self.lufs(absolute.reduce(0, +) / Double(absolute.count)) - 10
            let gated = absolute.filter { Self.lufs($0) > relativeGate }
            guard !gated.isEmpty else { return Measurement(loudness: nil, peak: Double(peak)) }
            return Measurement(loudness: Self.lufs(gated.reduce(0, +) / Double(gated.count)), peak: Double(peak))
        }
    }

    /// BS.1770's two-stage K-weighting (high shelf, then high pass), its coefficients worked out
    /// for any sample rate (the published ones are for 48 kHz only).
    struct KWeighting {
        private var setup: vDSP_biquad_Setup?
        private var delay: [Float] = Array(repeating: 0, count: 2 * 2 + 2)

        init(sampleRate fs: Double) {
            // Stage 1: high shelf, +4 dB above about 1.7 kHz.
            var f0 = 1681.974450955533, g = 3.999843853973347, q = 0.7071752369554196
            var k = tan(Double.pi * f0 / fs)
            let vh = pow(10, g / 20), vb = pow(vh, 0.4996667741545416)
            var a0 = 1 + k / q + k * k
            let s1 = [(vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0,
                      2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
            // Stage 2: high pass at about 38 Hz.
            f0 = 38.13547087602444; q = 0.5003270373238773; g = 0
            k = tan(Double.pi * f0 / fs)
            a0 = 1 + k / q + k * k
            let s2 = [1.0, -2.0, 1.0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
            // vDSP: b0 b1 b2 a1 a2 per section.
            setup = vDSP_biquad_CreateSetup(s1 + s2, 2)
        }

        mutating func process(_ input: UnsafePointer<Float>, _ output: UnsafeMutablePointer<Float>, _ count: Int) {
            guard let setup else { return }
            vDSP_biquad(setup, &delay, input, 1, output, 1, vDSP_Length(count))
        }
    }
}

/// Measurements of songs Plex hasn't analyzed, kept on disk by file part so each is measured once.
public actor LoudnessStore {
    private let file: URL
    private var entries: [String: LoudnessMeter.Measurement]
    private var running: [String: Task<LoudnessMeter.Measurement?, Never>] = [:]

    public init(file: URL) {
        self.file = file
        entries = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: LoudnessMeter.Measurement].self, from: $0) } ?? [:]
    }

    public func cached(partID: Int) -> LoudnessMeter.Measurement? { entries[String(partID)] }

    /// The stored measurement, or a new one read from `fileURL` (off this actor). Nil if the
    /// file can't be read.
    public func measurement(partID: Int, fileURL: URL) async -> LoudnessMeter.Measurement? {
        let key = String(partID)
        if let known = entries[key] { return known }
        if let task = running[key] { return await task.value }
        let task = Task.detached(priority: .userInitiated) { try? LoudnessMeter.measure(fileURL: fileURL) }
        running[key] = task
        let result = await task.value
        running[key] = nil
        if let result {
            entries[key] = result
            save()
        }
        return result
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: file, options: .atomic) }
    }
}
