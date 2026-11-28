import Foundation
import CoreAudio

/// Adds and removes CoreAudio property listeners. CoreAudio in the app; a fake in tests.
public protocol AudioListenerRegistry {
    func add(object: AudioObjectID, address: AudioObjectPropertyAddress, listener: UnsafeMutableRawPointer) -> OSStatus
    func remove(object: AudioObjectID, address: AudioObjectPropertyAddress, listener: UnsafeMutableRawPointer) -> OSStatus
}

/// Listens to properties of one audio device at a time. Moving to another device removes the
/// old one's listeners first, so a device that comes back is listened to once.
///
/// It registers C listeners (a function and a pointer), which CoreAudio can find again to
/// remove; a Swift closure passed as a listener block is a new block each time it crosses over.
@MainActor
public final class AudioDeviceListeners {
    /// What the pointer CoreAudio holds leads to.
    final class Handler: Sendable {
        let changed: @Sendable () -> Void
        init(_ changed: @escaping @Sendable () -> Void) { self.changed = changed }
    }

    private let registry: any AudioListenerRegistry
    private let handler: Handler
    private var device: AudioObjectID?
    private var addresses: [AudioObjectPropertyAddress] = []

    /// `changed` runs on a CoreAudio thread: build it outside any actor.
    public init(registry: any AudioListenerRegistry = CoreAudioListenerRegistry(),
                changed: @escaping @Sendable () -> Void) {
        self.registry = registry
        handler = Handler(changed)
        // CoreAudio may still call while a removal is on its way: the handler is never freed.
        _ = Unmanaged.passRetained(handler)
    }

    /// Listens to `properties` of `device`, and to nothing else.
    public func watch(device next: AudioObjectID, properties: [AudioObjectPropertyAddress]) {
        guard next != device else { return }
        stop()
        device = next
        for address in properties where registry.add(object: next, address: address, listener: pointer) == noErr {
            addresses.append(address)
        }
    }

    public func stop() {
        if let device {
            // A device that has gone refuses; its listeners went with it.
            for address in addresses { _ = registry.remove(object: device, address: address, listener: pointer) }
        }
        device = nil
        addresses = []
    }

    private var pointer: UnsafeMutableRawPointer { Unmanaged.passUnretained(handler).toOpaque() }
}

public struct CoreAudioListenerRegistry: AudioListenerRegistry {
    public init() {}

    private static let proc: AudioObjectPropertyListenerProc = { _, _, _, context in
        if let context {
            Unmanaged<AudioDeviceListeners.Handler>.fromOpaque(context).takeUnretainedValue().changed()
        }
        return noErr
    }

    public func add(object: AudioObjectID, address: AudioObjectPropertyAddress,
                    listener: UnsafeMutableRawPointer) -> OSStatus {
        var address = address
        return AudioObjectAddPropertyListener(object, &address, Self.proc, listener)
    }

    public func remove(object: AudioObjectID, address: AudioObjectPropertyAddress,
                       listener: UnsafeMutableRawPointer) -> OSStatus {
        var address = address
        return AudioObjectRemovePropertyListener(object, &address, Self.proc, listener)
    }
}
