import Foundation
import CoreAudio
import MezzanineKit

/// The output devices as far as sample rates go. CoreAudio in the app; a fake in tests, which
/// must never change the real Mac's rate.
public protocol OutputRateDevices: Sendable {
    /// The default output device's UID.
    func defaultOutputID() -> String?
    /// The nominal rates the device offers (a single rate is a range with equal bounds).
    func availableRates(device: String) -> [ClosedRange<Double>]
    func currentRate(device: String) -> Double?
    /// False when the device refused. The change itself may arrive a moment later.
    func setRate(_ rate: Double, device: String) -> Bool
}

/// "Match source sample rate": switches the default output device to a track's rate, remembers
/// what each device ran at before, and puts it back.
///
/// A device takes a moment to report a new rate. Until it does, what it was last asked for is
/// what counts: a second switch, or a restore, made in that moment is made against where the
/// device is heading, not against the rate on its way out.
@MainActor
public final class OutputSampleRate {
    private struct Change {
        /// What the device ran at before the first change still in force.
        var original: Double
        /// Every rate asked for since: the device may report any of them.
        var asked: [Double]

        func covers(_ rate: Double) -> Bool {
            ([original] + asked).contains { abs($0 - rate) <= 1 }
        }
    }

    public nonisolated let devices: any OutputRateDevices
    private var changes: [String: Change] = [:]
    /// Rates asked for and not yet seen on the device.
    private var pending: [String: Double] = [:]
    /// How long a switch may take to show before it is given up on.
    public var timeout: Duration = .milliseconds(1500)

    public init(devices: any OutputRateDevices) { self.devices = devices }

    /// Devices running at (or heading for) a rate this object set.
    public var changedDevices: Set<String> { Set(changes.keys) }

    /// The default output's current rate.
    public var currentRate: Double? { devices.defaultOutputID().flatMap { devices.currentRate(device: $0) } }

    /// The rate the default output should switch to for a track at `trackRate`, or nil when it
    /// should be left alone (`SampleRatePlan`).
    public func target(trackRate: Int?) -> Double? {
        guard let device = devices.defaultOutputID(), let reported = devices.currentRate(device: device) else { return nil }
        return SampleRatePlan.target(trackRate: trackRate, available: devices.availableRates(device: device),
                                     current: pending[device] ?? reported)
    }

    /// Whether `match` has anything to do before a track at `trackRate` starts.
    public func needsChange(trackRate: Int?) -> Bool {
        guard let trackRate, trackRate > 0 else { return !changes.isEmpty }
        return target(trackRate: trackRate) != nil
    }

    /// Sets the output up for a track about to start: its rate, or the device's own when the
    /// track's isn't known (nothing is left at another track's rate).
    public func match(trackRate: Int?) async {
        if let trackRate, trackRate > 0 {
            await apply(trackRate: trackRate)
        } else {
            restoreAll()
            await settle()
        }
    }

    /// Switches the default output for the track and waits for the device to report the new
    /// rate. False when nothing needed changing or the device didn't take it.
    @discardableResult
    public func apply(trackRate: Int?) async -> Bool {
        guard let device = devices.defaultOutputID(), let reported = devices.currentRate(device: device),
              let target = target(trackRate: trackRate) else { return false }
        let heading = pending[device] ?? reported
        let earlier = changes[device].flatMap { $0.covers(reported) ? $0 : nil }
        let original = earlier?.original ?? heading
        guard devices.setRate(target, device: device) else {
            Self.log("refused \(Int(target)) Hz")
            return false
        }
        pending[device] = target
        if abs(original - target) <= 1 {
            changes[device] = nil
        } else {
            changes[device] = Change(original: original, asked: (earlier?.asked ?? []) + [target])
        }
        Self.log("switch \(Int(heading)) -> \(Int(target)) Hz for a \(trackRate ?? 0) Hz track")
        let confirmed = await finish(target, device: device)
        if !confirmed { Self.log("not confirmed: device reports \(Int(devices.currentRate(device: device) ?? 0)) Hz") }
        return confirmed
    }

    /// Puts one device back at its original rate. A rate someone else has set since is left alone.
    /// The device takes a moment: `settle` waits for it.
    public func restore(device: String) {
        guard let change = changes.removeValue(forKey: device) else { return }
        guard let reported = devices.currentRate(device: device),
              pending[device] != nil || change.covers(reported) else {
            Self.log("not restored: the rate was changed elsewhere")
            return
        }
        // Asked for even when the device still reports it: that replaces a change on its way.
        if devices.setRate(change.original, device: device) { pending[device] = change.original }
        Self.log("restore \(Int(reported)) -> \(Int(change.original)) Hz")
    }

    public func restoreAll() {
        for device in changes.keys.sorted() { restore(device: device) }
    }

    /// The output changed: every device that is no longer the default goes back.
    public func restoreInactive() {
        let active = devices.defaultOutputID()
        for device in changes.keys.sorted() where device != active { restore(device: device) }
    }

    /// Waits until every rate asked for has shown, so nothing is built or decided on the rate
    /// that is going away.
    public func settle() async {
        while let (device, rate) = pending.first, !Task.isCancelled {
            await finish(rate, device: device)
        }
    }

    /// Waits until the device reports `rate`, then stops expecting it (also after `timeout`:
    /// the device didn't take it). A cancelled wait leaves it expected.
    @discardableResult
    private func finish(_ rate: Double, device: String) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        var confirmed = false
        while true {
            if let now = devices.currentRate(device: device), abs(now - rate) <= 1 {
                confirmed = true
                break
            }
            if Task.isCancelled { return false }
            if ContinuousClock.now >= deadline { break }
            try? await Task.sleep(for: .milliseconds(20))
        }
        if pending[device] == rate { pending[device] = nil }
        return confirmed
    }

    private static func log(_ message: String) {
        #if DEBUG
        print("RATE \(message)")
        #endif
    }
}

/// The Mac's devices through CoreAudio.
public struct CoreAudioRateDevices: OutputRateDevices {
    public init() {}

    public func defaultOutputID() -> String? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != 0 else { return nil }
        var uidAddress = Self.address(kAudioDevicePropertyDeviceUID)
        var uid: Unmanaged<CFString>?
        var uidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &uidAddress, 0, nil, &uidSize, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }

    public func availableRates(device: String) -> [ClosedRange<Double>] {
        guard let id = Self.deviceID(device) else { return [] }
        var address = Self.address(kAudioDevicePropertyAvailableNominalSampleRates)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ranges = [AudioValueRange](repeating: AudioValueRange(), count: Int(size) / MemoryLayout<AudioValueRange>.stride)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &ranges) == noErr else { return [] }
        return ranges.prefix(Int(size) / MemoryLayout<AudioValueRange>.stride)
            .filter { $0.mMinimum > 0 && $0.mMaximum >= $0.mMinimum }
            .map { $0.mMinimum...$0.mMaximum }
    }

    public func currentRate(device: String) -> Double? {
        guard let id = Self.deviceID(device) else { return nil }
        var address = Self.address(kAudioDevicePropertyNominalSampleRate)
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &rate) == noErr, rate > 0 else { return nil }
        return rate
    }

    public func setRate(_ rate: Double, device: String) -> Bool {
        guard let id = Self.deviceID(device) else { return false }
        var address = Self.address(kAudioDevicePropertyNominalSampleRate)
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(id, &address, &settable) == noErr, settable.boolValue else { return false }
        var value: Float64 = rate
        return AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<Float64>.size), &value) == noErr
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func deviceID(_ uid: String) -> AudioDeviceID? {
        var address = address(kAudioHardwarePropertyTranslateUIDToDevice)
        var name = uid as CFString
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafeMutablePointer(to: &name) { pointer in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                       UInt32(MemoryLayout<CFString>.size), pointer, &size, &id)
        }
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }
}
