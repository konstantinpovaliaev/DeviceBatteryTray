import CoreAudio
import Foundation
import IOKit
#if canImport(notify)
import notify
#endif

/// Calls a handler on the main queue when a source may have changed: accessory power sources (libnotify),
/// the CoreAudio device list, or HID services appearing and disappearing. Listening only; each handler is
/// a hint to read the sources again. Call `stop()` before releasing the object.
@MainActor
public final class ChangeNotifications {
    /// libnotify names posted by powerd for accessory power sources (IOPowerSourcesPrivate.h).
    public static let powerSourceNames = [
        "com.apple.system.accpowersources.source",
        "com.apple.system.accpowersources.attach",
        "com.apple.system.accpowersources.timeremaining",
    ]

    /// What changed, for the caller's records.
    public enum Trigger: String, Sendable {
        case powerSource = "power-source"
        case audioDevices = "audio-devices"
        case hidMatched = "hid-matched"
        case hidTerminated = "hid-terminated"
    }

    private let handler: @MainActor (Trigger) -> Void
    private var notifyTokens: [Int32] = []
    private var audioListener: AudioObjectPropertyListenerBlock?
    private var notificationPort: IONotificationPortRef?
    private var hidIterators: [io_iterator_t] = []

    public init(handler: @escaping @MainActor (Trigger) -> Void) {
        self.handler = handler
    }

    /// Starts all listeners. Each one that cannot start is skipped; the result names those that started.
    @discardableResult
    public func start() -> [Trigger] {
        var started: [Trigger] = []
        if startPowerSources() { started.append(.powerSource) }
        if startAudioDevices() { started.append(.audioDevices) }
        if startHIDServices() { started += [.hidMatched, .hidTerminated] }
        return started
    }

    public func stop() {
        for token in notifyTokens { notify_cancel(token) }
        notifyTokens = []
        if let audioListener {
            var address = Self.devicesAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main,
                                                   audioListener)
            self.audioListener = nil
        }
        for iterator in hidIterators { IOObjectRelease(iterator) }
        hidIterators = []
        if let notificationPort {
            IONotificationPortDestroy(notificationPort)
            self.notificationPort = nil
        }
    }

    fileprivate func fire(_ trigger: Trigger) {
        handler(trigger)
    }

    private func startPowerSources() -> Bool {
        for name in Self.powerSourceNames {
            var token: Int32 = 0
            let status = notify_register_dispatch(name, &token, .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.fire(.powerSource) }
            }
            if status == UInt32(NOTIFY_STATUS_OK) { notifyTokens.append(token) }
        }
        return !notifyTokens.isEmpty
    }

    private static let devicesAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    private func startAudioDevices() -> Bool {
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.fire(.audioDevices) }
        }
        var address = Self.devicesAddress
        let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main,
                                                         listener)
        guard status == noErr else { return false }
        audioListener = listener
        return true
    }

    private func startHIDServices() -> Bool {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return false }
        IONotificationPortSetDispatchQueue(port, .main)
        notificationPort = port
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var ok = false
        let callbacks: [(String, IOServiceMatchingCallback)] = [
            (kIOFirstMatchNotification, hidServiceMatched),
            (kIOTerminatedNotification, hidServiceTerminated),
        ]
        for (type, callback) in callbacks {
            var iterator: io_iterator_t = 0
            let status = IOServiceAddMatchingNotification(
                port, type, IOServiceMatching("AppleDeviceManagementHIDEventService"), callback, refcon, &iterator)
            guard status == KERN_SUCCESS else { continue }
            drainIterator(iterator) // arms the notification; the services that already exist are not reported
            hidIterators.append(iterator)
            ok = true
        }
        return ok
    }
}

// C callbacks for IOServiceAddMatchingNotification. Free functions, so that they are not isolated to the main
// actor; the notification port delivers them on the main queue, which assumeIsolated checks.

private func hidServiceMatched(_ refcon: UnsafeMutableRawPointer?, _ iterator: io_iterator_t) {
    drainIterator(iterator)
    fireHID(refcon, .hidMatched)
}

private func hidServiceTerminated(_ refcon: UnsafeMutableRawPointer?, _ iterator: io_iterator_t) {
    drainIterator(iterator)
    fireHID(refcon, .hidTerminated)
}

/// The pointer is passed to the main actor as an address (`UInt` is Sendable, a raw pointer is not).
private func fireHID(_ refcon: UnsafeMutableRawPointer?, _ trigger: ChangeNotifications.Trigger) {
    let address = UInt(bitPattern: refcon)
    guard address != 0 else { return }
    MainActor.assumeIsolated {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { return }
        Unmanaged<ChangeNotifications>.fromOpaque(pointer).takeUnretainedValue().fire(trigger)
    }
}

/// Releases every service in the iterator; IOKit sends the next notification only after this.
private func drainIterator(_ iterator: io_iterator_t) {
    var service = IOIteratorNext(iterator)
    while service != 0 {
        IOObjectRelease(service)
        service = IOIteratorNext(iterator)
    }
}
