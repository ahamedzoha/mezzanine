import Foundation
import AVFAudio
import Synchronization
import Testing
import MezzanineKit
@testable import MezzaninePlayback

/// Synthesized audio files in a temporary directory, removed with the object.
final class AudioFiles {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("mezzanine-playback-\(UUID().uuidString)", isDirectory: true)

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    /// A stereo file whose channels are `left(frame)` and `right(frame)`. `flac` writes 24-bit
    /// FLAC; otherwise 32-bit float WAV.
    func make(_ name: String, seconds: Double, rate: Double = 44_100, flac: Bool = false,
              left: (Int) -> Float, right: (Int) -> Float) throws -> URL {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
        let frames = Int((seconds * rate).rounded())
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        buffer.frameLength = AVAudioFrameCount(frames)
        let channels = try #require(buffer.floatChannelData)
        for frame in 0..<frames {
            channels[0][frame] = left(frame)
            channels[1][frame] = right(frame)
        }
        let url = directory.appendingPathComponent("\(name).\(flac ? "flac" : "wav")")
        var settings: [String: Any] = [AVSampleRateKey: rate, AVNumberOfChannelsKey: 2]
        if flac {
            settings[AVFormatIDKey] = kAudioFormatFLAC
            settings[AVEncoderBitDepthHintKey] = 24
        } else {
            settings[AVFormatIDKey] = kAudioFormatLinearPCM
            settings[AVLinearPCMBitDepthKey] = 32
            settings[AVLinearPCMIsFloatKey] = true
        }
        // The writer closes when it goes out of scope.
        try autoreleasepool {
            let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32,
                                       interleaved: false)
            try file.write(from: buffer)
        }
        return url
    }

    /// A level held on one channel, silence on the other: two such tracks can be told apart
    /// in a mix.
    func level(_ name: String, left: Float = 0, right: Float = 0, seconds: Double = 4,
               rate: Double = 44_100) throws -> URL {
        try make(name, seconds: seconds, rate: rate, left: { _ in left }, right: { _ in right })
    }

    /// Noise that never repeats, so a shifted, repeated or missing sample shows.
    func noise(_ name: String, seconds: Double = 3, seed: UInt64, amplitude: Float = 0.5,
               rate: Double = 44_100, flac: Bool = false) throws -> URL {
        var a = SplitMix(seed: seed), b = SplitMix(seed: seed &+ 99)
        return try make(name, seconds: seconds, rate: rate, flac: flac,
                        left: { _ in a.sample(amplitude) }, right: { _ in b.sample(amplitude) })
    }

    /// What the file decodes to.
    static func samples(_ url: URL) throws -> (left: [Float], right: [Float]) {
        let file = try AVAudioFile(forReading: url)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                   frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let data = try #require(buffer.floatChannelData)
        let count = Int(buffer.frameLength)
        return (Array(UnsafeBufferPointer(start: data[0], count: count)),
                Array(UnsafeBufferPointer(start: data[1], count: count)))
    }
}

struct SplitMix {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func sample(_ amplitude: Float) -> Float {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        // Coarse steps survive a 24-bit round trip exactly.
        return (Float(z % 65_536) / 32_768 - 1) * amplitude
    }
}

/// An offline engine, what it rendered and what it said.
@MainActor
final class EngineRig {
    let engine: MusicEngine
    var files: AudioFiles?
    private(set) var left: [Float] = []
    private(set) var right: [Float] = []
    private(set) var events: [String] = []
    /// The position the engine gave for each ended track.
    private(set) var endPositions: [Double] = []
    /// Rendered frames at each event.
    private(set) var eventFrames: [Int] = []

    init(rate: Double = 44_100, limiter: Bool = true, devices: (any OutputRateDevices)? = nil) throws {
        engine = try MusicEngine(mode: .offline(sampleRate: rate), bypassLimiter: !limiter, rateDevices: devices)
        engine.onEvent = { [weak self] event in self?.record(event) }
    }

    private func record(_ event: MusicEvent) {
        eventFrames.append(left.count)
        switch event {
        case .trackStarted(let track, _): events.append("started \(track.title)")
        case .trackEnded(let track, let position):
            events.append("ended \(track.title)")
            endPositions.append(position)
        case .advancing(let track): events.append("advancing \(track.title)")
        case .needsNext: events.append("needsNext")
        case .finished: events.append("finished")
        case .failed(let track, let message): events.append("failed \(track.title) \(message)")
        }
    }

    var latency: Int { engine.outputLatencyFrames }

    /// Renders until `frames` more have come out.
    func render(frames: Int, chunk: Int = 512) async throws {
        let target = left.count + frames
        var waited = 0
        while left.count < target {
            if engine.status != .loading {
                let buffer = try engine.renderOffline(frames: AVAudioFrameCount(min(chunk, target - left.count)))
                if buffer.frameLength > 0, let data = buffer.floatChannelData {
                    let count = Int(buffer.frameLength)
                    left += UnsafeBufferPointer(start: data[0], count: count)
                    right += UnsafeBufferPointer(start: data[1], count: count)
                    await Task.yield()
                    continue
                }
            }
            waited += 1
            try #require(waited < 2_000, "the engine stopped rendering")
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    func render(_ seconds: Double) async throws {
        try await render(frames: Int((seconds * engine.offlineSampleRate).rounded()))
    }

    /// Renders until this many frames have come out in all.
    func render(to seconds: Double) async throws {
        let goal = Int((seconds * engine.offlineSampleRate).rounded())
        if goal > left.count { try await render(frames: goal - left.count) }
    }

    /// Lets work the engine scheduled on the main actor run.
    func drain() async throws {
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(1)) }
    }

    nonisolated static func request(_ title: String, _ url: URL, seconds: Double = 4, gain: Double = 0,
                        join: CrossfadePlan = .gapless, rate: Int? = nil) -> MusicTrackRequest {
        let track = QueuedTrack(ratingKey: "rig-\(title)", title: title, artist: "The Example Band",
                                album: "Invented Album", duration: seconds, samplingRate: rate)
        return MusicTrackRequest(track: track, route: .native, fileURL: url, gainDB: gain, join: join)
    }

    /// An equal-power fade of `length` seconds at the end of an outgoing track of `outgoing`.
    nonisolated static func fade(_ length: Double, outgoing: Double = 4) -> CrossfadePlan {
        .crossfade(CrossfadeParameters(outgoingDuration: outgoing, outgoingFadeStart: outgoing - length,
                                       outgoingFadeLength: length, incomingStart: outgoing - length,
                                       incomingFadeLength: length))
    }
}

/// The largest difference between two stretches of samples.
func largestDifference(_ a: ArraySlice<Float>, _ b: ArraySlice<Float>) -> Float {
    guard a.count == b.count else { return .infinity }
    return zip(a, b).reduce(0) { max($0, abs($1.0 - $1.1)) }
}

/// A device that only exists in memory.
final class FakeRateDevices: OutputRateDevices {
    struct Device {
        var rates: [ClosedRange<Double>]
        var current: Double
        var refuses = false
        /// A change asked for and not yet taken, and when it will be.
        var pending: (rate: Double, due: ContinuousClock.Instant)?
        /// Until then the old rate is still reported, as a real device does for a moment.
        mutating func land() {
            guard let pending, ContinuousClock.now >= pending.due else { return }
            current = pending.rate
            self.pending = nil
        }
    }
    private struct State {
        var devices: [String: Device]
        var active: String
        var sets: [String] = []
    }
    private let state: Mutex<State>
    /// How long a change takes to show.
    private let delay: Duration

    init(rates: [Double] = [44_100, 48_000, 96_000], current: Double = 48_000, delay: Duration = .zero) {
        self.delay = delay
        state = Mutex(State(devices: ["fake-dac": Device(rates: rates.map { $0...$0 }, current: current)],
                            active: "fake-dac"))
    }

    /// A device that takes any rate within ranges, as some USB converters report.
    convenience init(ranges: [ClosedRange<Double>], current: Double) {
        self.init(rates: [], current: current)
        state.withLock { $0.devices["fake-dac"]?.rates = ranges }
    }

    func defaultOutputID() -> String? { state.withLock { $0.active } }
    func availableRates(device: String) -> [ClosedRange<Double>] {
        state.withLock { $0.devices[device]?.rates ?? [] }
    }
    func currentRate(device: String) -> Double? {
        state.withLock {
            $0.devices[device]?.land()
            return $0.devices[device]?.current
        }
    }
    func setRate(_ rate: Double, device: String) -> Bool {
        state.withLock {
            guard $0.devices[device]?.refuses == false else { return false }
            $0.devices[device]?.land()
            // The newest request replaces one still on its way.
            $0.devices[device]?.pending = (rate, ContinuousClock.now + delay)
            $0.devices[device]?.land()
            $0.sets.append("\(device) \(Int(rate))")
            return true
        }
    }

    var sets: [String] { state.withLock { $0.sets } }
    var rate: Double { state.withLock { currentRate(of: $0.active, in: &$0) } }
    /// The rate the device ends at once everything asked of it has happened.
    var finalRate: Double { state.withLock { $0.devices[$0.active]!.pending?.rate ?? $0.devices[$0.active]!.current } }
    private func currentRate(of name: String, in state: inout State) -> Double {
        state.devices[name]!.land()
        return state.devices[name]!.current
    }
    func add(_ name: String, rates: [Double], current: Double, refuses: Bool = false) {
        state.withLock { $0.devices[name] = Device(rates: rates.map { $0...$0 }, current: current, refuses: refuses) }
    }
    func select(_ name: String) { state.withLock { $0.active = name } }
    /// Someone else changes the active device's rate.
    func changeElsewhere(to rate: Double) { state.withLock { $0.devices[$0.active]?.current = rate } }
}
