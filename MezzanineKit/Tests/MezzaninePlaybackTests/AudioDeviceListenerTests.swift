import Foundation
import AVFAudio
import CoreAudio
import Synchronization
import Testing
@testable import MezzaninePlayback

@Suite @MainActor struct AudioDeviceListenerTests {
    /// Keeps what is registered, as CoreAudio does: one entry per object and property per add.
    private final class FakeRegistry: AudioListenerRegistry {
        var registered: [String] = []
        private func key(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> String {
            "\(object) \(address.mSelector)"
        }
        func add(object: AudioObjectID, address: AudioObjectPropertyAddress,
                 listener: UnsafeMutableRawPointer) -> OSStatus {
            registered.append(key(object, address))
            return noErr
        }
        func remove(object: AudioObjectID, address: AudioObjectPropertyAddress,
                    listener: UnsafeMutableRawPointer) -> OSStatus {
            guard let index = registered.firstIndex(of: key(object, address)) else { return -1 }
            registered.remove(at: index)
            return noErr
        }
    }

    private static let properties = [kAudioDevicePropertyDataSource, kAudioDevicePropertyNominalSampleRate].map {
        AudioObjectPropertyAddress(mSelector: $0, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    @Test func onlyTheCurrentDeviceIsListenedToAndOnlyOnce() {
        let registry = FakeRegistry()
        let listeners = AudioDeviceListeners(registry: registry) {}
        for device in [AudioObjectID(10), 20, 10, 20, 10, 10] {
            listeners.watch(device: device, properties: Self.properties)
            #expect(registry.registered.count == 2)
            #expect(registry.registered.allSatisfy { $0.hasPrefix("\(device) ") })
        }
        listeners.stop()
        #expect(registry.registered.isEmpty)
        listeners.watch(device: 10, properties: Self.properties)
        #expect(registry.registered.count == 2)
    }

    /// Against the real CoreAudio, listening only (`MEZZANINE_LIVE_AUDIO=1`): a muted engine
    /// starting and stopping changes whether the device runs, which is what is listened for.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MEZZANINE_LIVE_AUDIO"] == "1"))
    func aRemovedCoreAudioListenerIsSilent() async throws {
        var device = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        try #require(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                                &size, &device) == noErr)
        let calls = Calls()
        let listeners = AudioDeviceListeners(changed: Calls.count(calls))
        let running = [kAudioDevicePropertyDeviceIsRunning, kAudioDevicePropertyDeviceIsRunningSomewhere].map {
            AudioObjectPropertyAddress(mSelector: $0, mScope: kAudioObjectPropertyScopeGlobal,
                                       mElement: kAudioObjectPropertyElementMain)
        }
        func runEngine() async throws {
            let engine = AVAudioEngine()
            engine.mainMixerNode.outputVolume = 0
            try engine.start()
            try await Task.sleep(for: .milliseconds(400))
            engine.stop()
            try await Task.sleep(for: .milliseconds(600))
        }
        listeners.watch(device: device, properties: running)
        try await runEngine()
        let heard = calls.value
        listeners.stop()
        try await Task.sleep(for: .milliseconds(200))
        let before = calls.value
        try await runEngine()
        print("RATE live listener calls while listening \(heard), after removal \(calls.value - before)")
        #expect(heard > 0)
        #expect(calls.value == before)
    }

    private final class Calls: Sendable {
        private let total = Mutex(0)
        var value: Int { total.withLock { $0 } }
        /// Built outside the main actor: CoreAudio calls it on its own thread.
        nonisolated static func count(_ calls: Calls) -> @Sendable () -> Void {
            { calls.total.withLock { $0 += 1 } }
        }
    }
}
