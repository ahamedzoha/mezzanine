import Foundation
import AVFAudio
import AudioToolbox
import Synchronization
import MezzanineKit

// The two things `MusicEngine` must do sample-accurately, on the audio render thread, without
// help from the main thread: crossfade ramps and taking the limiter out of the signal path.
// Both are small in-process audio units. Their render blocks never allocate or block: they read
// the owner's latest command through a try-lock and keep their own state otherwise.

// MARK: - Deck envelope

/// One ramp on a deck's render timeline, in samples (`length` 0: a step).
struct GainRamp: Sendable, Equatable {
    var start: Double
    var length: Double
}

/// The fade a deck follows, on top of its leveling gain. The shapes are `CrossfadeParameters`':
/// silent before a fade-in starts, full until a fade-out starts, silent after it ends.
struct DeckEnvelope: Sendable, Equatable {
    var fadeIn: GainRamp?
    var fadeOut: GainRamp?
    var curve: FadeCurve = .equalPower

    static let unity = DeckEnvelope()
    var isUnity: Bool { fadeIn == nil && fadeOut == nil }

    func gain(at sample: Double) -> Float {
        var gain: Float = 1
        if let ramp = fadeIn {
            if sample < ramp.start { return 0 }
            if ramp.length > 0 { gain = curve.fadeInGain((sample - ramp.start) / ramp.length) }
        }
        if let ramp = fadeOut, sample >= ramp.start {
            gain *= ramp.length > 0 ? curve.fadeOutGain((sample - ramp.start) / ramp.length) : 0
        }
        return gain
    }
}

/// What the main thread last asked of a deck's gain unit.
final class DeckGainControl: Sendable {
    struct Command: Sendable {
        var envelope = DeckEnvelope.unity
        /// The track's leveling gain, linear.
        var level: Float = 1
        /// Keep the gain where it is, whatever the envelope says (the deck is pausing).
        var isHeld = false
        var version: UInt64 = 0
        /// The latest version that belongs to new audio: it takes effect at once. Other changes
        /// are smoothed from the gain in force, so a cancelled fade doesn't click.
        var snapVersion: UInt64 = 0
        /// The gain to start from at a snap that is held (a restart in the middle of a fade).
        var snapGain: Float = 1
        var smoothingFrames = 441
    }

    private let command = Mutex(Command())

    /// `snap`: new audio, taking `envelope` and `level` from its first sample.
    func set(_ envelope: DeckEnvelope, level: Float, snap: Bool, smoothingFrames: Int) {
        command.withLock {
            $0.version += 1
            $0.envelope = envelope
            $0.level = level
            $0.isHeld = false
            $0.smoothingFrames = max(1, smoothingFrames)
            if snap {
                $0.snapVersion = $0.version
                $0.snapGain = 1
            }
        }
    }

    /// New audio that must stay silent until its envelope is known.
    func silence() {
        command.withLock {
            $0.version += 1
            $0.envelope = .unity
            $0.isHeld = true
            $0.snapVersion = $0.version
            $0.snapGain = 0
        }
    }

    func hold() {
        command.withLock {
            $0.version += 1
            $0.isHeld = true
        }
    }

    /// For the render thread: nil while the main thread holds the lock.
    func peek() -> Command? { command.withLockIfAvailable { $0 } }
}

/// Render-thread state of a gain unit; nothing else touches it.
private final class DeckGainState: @unchecked Sendable {
    var command = DeckGainControl.Command()
    var seen: UInt64 = 0
    var applied: Float = 1
    var offset: Float = 0
    var remaining = 0

    private func target(at sample: Double) -> Float { command.level * command.envelope.gain(at: sample) }

    func process(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int, sampleTime: Double) {
        if command.version != seen {
            if command.snapVersion > seen {
                offset = 0
                remaining = 0
                applied = command.isHeld ? command.snapGain : target(at: sampleTime)
            } else if !command.isHeld {
                offset = applied - target(at: sampleTime)
                remaining = abs(offset) > 1e-6 ? command.smoothingFrames : 0
            }
            seen = command.version
        }
        if command.isHeld {
            if applied != 1 { scale(buffers, frames: frames, by: applied) }
            return
        }
        // Untouched audio stays untouched.
        if command.envelope.isUnity, command.level == 1, remaining == 0 {
            applied = 1
            return
        }
        let total = Float(command.smoothingFrames)
        for frame in 0..<frames {
            var gain = target(at: sampleTime + Double(frame))
            if remaining > 0 {
                gain += offset * Float(remaining) / total
                remaining -= 1
            }
            applied = gain
            guard gain != 1 else { continue }
            for buffer in buffers {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                data[frame] *= gain
            }
        }
    }

    private func scale(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int, by gain: Float) {
        for buffer in buffers {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for frame in 0..<frames { data[frame] *= gain }
        }
    }
}

/// The shell every unit here shares: one input, one output, same format, processed in place.
class PassThroughUnit: AUAudioUnit {
    private var inputs: AUAudioUnitBusArray!
    private var outputs: AUAudioUnitBusArray!

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        try super.init(componentDescription: componentDescription, options: options)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2) else {
            throw MusicEngineError.cannotOpen("unit format")
        }
        inputs = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [try AUAudioUnitBus(format: format)])
        outputs = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [try AUAudioUnitBus(format: format)])
        maximumFramesToRender = 4096
    }

    override var inputBusses: AUAudioUnitBusArray { inputs }
    override var outputBusses: AUAudioUnitBusArray { outputs }
    override var canProcessInPlace: Bool { true }
    /// Any channel count, as long as input and output agree.
    override var channelCapabilities: [NSNumber]? { [-1, -1] }
}

/// A deck's gain unit: its leveling gain and fades, per sample on the render clock (a mixer's
/// own volume glides to a new value over some 20 ms, which a join would hear).
final class DeckGainUnit: PassThroughUnit {
    let control = DeckGainControl()

    override var internalRenderBlock: AUInternalRenderBlock {
        let control = control
        let state = DeckGainState()
        return { flags, timestamp, frames, _, output, _, pull in
            guard let pull else { return kAudioUnitErr_NoConnection }
            let status = pull(flags, timestamp, frames, 0, output)
            guard status == noErr else { return status }
            if let command = control.peek() { state.command = command }
            state.process(UnsafeMutableAudioBufferListPointer(output), frames: Int(frames),
                          sampleTime: timestamp.pointee.mSampleTime)
            return noErr
        }
    }
}

// MARK: - Limiter switch

/// The peak limiter delays the signal by 2 ms, so switching its bypass in the middle of a song
/// would skip or repeat that much (an audible tick). Instead the limiter always runs, and the
/// signal going into it is kept here: while the limiter isn't needed, the output is that input,
/// delayed by exactly the limiter's latency. Below its threshold the two are the same samples,
/// so switching is seamless, and what isn't limited is bit for bit what went in.
final class LimiterSwitch: @unchecked Sendable {
    static let capacity = 1 << 15
    static let channels = 2

    /// `capacity` samples per channel, indexed by render sample time.
    let ring = UnsafeMutablePointer<Float>.allocate(capacity: LimiterSwitch.capacity * LimiterSwitch.channels)
    let isEngaged = Atomic<Bool>(false)
    let delay = Atomic<Int>(0)
    let rampFrames = Atomic<Int>(441)

    init() { ring.initialize(repeating: 0, count: Self.capacity * Self.channels) }
    deinit { ring.deallocate() }

    /// Only while the engine is stopped.
    func clear() { ring.update(repeating: 0, count: Self.capacity * Self.channels) }

    fileprivate func record(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int, sampleTime: Int) {
        let mask = Self.capacity - 1
        for (channel, buffer) in buffers.enumerated() where channel < Self.channels {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let base = ring + channel * Self.capacity
            for frame in 0..<frames { base[(sampleTime + frame) & mask] = data[frame] }
        }
    }
}

/// Before the limiter: remembers what goes in.
final class LimiterInputUnit: PassThroughUnit {
    let link = Mutex<LimiterSwitch?>(nil)

    override var internalRenderBlock: AUInternalRenderBlock {
        // Set once, before the engine first renders.
        let box = LinkBox(unit: self)
        return { flags, timestamp, frames, _, output, _, pull in
            guard let pull else { return kAudioUnitErr_NoConnection }
            let status = pull(flags, timestamp, frames, 0, output)
            guard status == noErr else { return status }
            box.value?.record(UnsafeMutableAudioBufferListPointer(output), frames: Int(frames),
                              sampleTime: Int(timestamp.pointee.mSampleTime))
            return noErr
        }
    }

    private final class LinkBox: @unchecked Sendable {
        private weak var unit: LimiterInputUnit?
        private var cached: LimiterSwitch?
        init(unit: LimiterInputUnit) { self.unit = unit }
        var value: LimiterSwitch? {
            if cached == nil { cached = unit?.link.withLockIfAvailable { $0 } ?? nil }
            return cached
        }
    }
}

/// After the limiter: its output while it's engaged, the delayed input otherwise.
final class LimiterOutputUnit: PassThroughUnit {
    let link = Mutex<LimiterSwitch?>(nil)

    override var internalRenderBlock: AUInternalRenderBlock {
        let state = State(unit: self)
        return { flags, timestamp, frames, _, output, _, pull in
            guard let pull else { return kAudioUnitErr_NoConnection }
            let status = pull(flags, timestamp, frames, 0, output)
            guard status == noErr else { return status }
            state.process(UnsafeMutableAudioBufferListPointer(output), frames: Int(frames),
                          sampleTime: Int(timestamp.pointee.mSampleTime))
            return noErr
        }
    }

    /// Render-thread state.
    private final class State: @unchecked Sendable {
        private weak var unit: LimiterOutputUnit?
        private var link: LimiterSwitch?
        /// 0: the delayed input; 1: the limiter.
        private var mix: Float = 0
        init(unit: LimiterOutputUnit) { self.unit = unit }

        func process(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int, sampleTime: Int) {
            if link == nil { link = unit?.link.withLockIfAvailable { $0 } ?? nil }
            guard let link else { return }
            let engaged = link.isEngaged.load(ordering: .relaxed)
            // In at once (below the threshold the two are the same samples, above it the
            // limiter is wanted now); out over a few milliseconds, in case it was limiting.
            if engaged {
                mix = 1
                return
            }
            let delay = link.delay.load(ordering: .relaxed)
            let step = 1 / Float(max(1, link.rampFrames.load(ordering: .relaxed)))
            let mask = LimiterSwitch.capacity - 1
            var value = mix
            for (channel, buffer) in buffers.enumerated() where channel < LimiterSwitch.channels {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let base = link.ring + channel * LimiterSwitch.capacity
                value = mix
                for frame in 0..<frames {
                    value = max(0, value - step)
                    let dry = base[(sampleTime - delay + frame) & mask]
                    data[frame] = value <= 0 ? dry : data[frame] * value + dry * (1 - value)
                }
            }
            mix = value
        }
    }
}

// MARK: - Registration

/// Registers the units with the system (once) and instantiates them as engine nodes.
@MainActor
enum MusicRenderUnits {
    private static func description(_ subType: String) -> AudioComponentDescription {
        func code(_ text: String) -> OSType { text.utf8.reduce(0) { ($0 << 8) | OSType($1) } }
        // Without `sandboxSafe` the sandboxed app can't instantiate its own units (unsandboxed
        // tests can).
        return AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: code(subType),
                                         componentManufacturer: code("Mzzn"),
                                         componentFlags: AudioComponentFlags.sandboxSafe.rawValue, componentFlagsMask: 0)
    }

    private static let registered: Void = {
        AUAudioUnit.registerSubclass(DeckGainUnit.self, as: description("mzdg"), name: "Mezzanine: Deck Gain", version: 1)
        AUAudioUnit.registerSubclass(LimiterInputUnit.self, as: description("mzli"), name: "Mezzanine: Limiter Input", version: 1)
        AUAudioUnit.registerSubclass(LimiterOutputUnit.self, as: description("mzlo"), name: "Mezzanine: Limiter Output", version: 1)
    }()

    private static func make<Unit: AUAudioUnit>(_ subType: String, as: Unit.Type) throws -> (AVAudioUnitEffect, Unit) {
        _ = registered
        // `AVAudioUnitEffect` raises an exception when the system won't make the unit; asking
        // first turns that into an error.
        _ = try AUAudioUnit(componentDescription: description(subType))
        let node = AVAudioUnitEffect(audioComponentDescription: description(subType))
        guard let unit = node.auAudioUnit as? Unit else { throw MusicEngineError.cannotOpen("audio unit \(subType)") }
        return (node, unit)
    }

    static func deckGain() throws -> (AVAudioUnitEffect, DeckGainControl) {
        let (node, unit) = try make("mzdg", as: DeckGainUnit.self)
        return (node, unit.control)
    }

    static func limiterSwitch() throws -> (input: AVAudioUnitEffect, output: AVAudioUnitEffect, link: LimiterSwitch) {
        let link = LimiterSwitch()
        let (input, inputUnit) = try make("mzli", as: LimiterInputUnit.self)
        let (output, outputUnit) = try make("mzlo", as: LimiterOutputUnit.self)
        inputUnit.link.withLock { $0 = link }
        outputUnit.link.withLock { $0 = link }
        return (input, output, link)
    }
}
