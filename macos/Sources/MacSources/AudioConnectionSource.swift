import CoreAudio
import Foundation

/// Lists the Bluetooth audio devices that CoreAudio knows (candidate signal for "connected to this Mac").
/// Read-only: only property reads on the system object and its devices; no device is started.
public enum AudioConnectionSource {
    /// Returns one record per Bluetooth or Bluetooth LE audio device.
    public static func read() -> [SourceRecord] {
        deviceIDs().compactMap { id in
            guard let transport = uint32(id, kAudioDevicePropertyTransportType),
                  transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
            else { return nil }
            var properties: [String: PropertyValue] = [
                "Transport": .string(transport == kAudioDeviceTransportTypeBluetoothLE ? "blea" : "blue"),
                "InputStreams": .integer(Int64(streamCount(id, scope: kAudioObjectPropertyScopeInput))),
                "OutputStreams": .integer(Int64(streamCount(id, scope: kAudioObjectPropertyScopeOutput))),
            ]
            if let name = string(id, kAudioObjectPropertyName) { properties["Name"] = .string(name) }
            if let uid = string(id, kAudioDevicePropertyDeviceUID) { properties["UID"] = .string(uid) }
            if let alive = uint32(id, kAudioDevicePropertyDeviceIsAlive) { properties["Alive"] = .bool(alive != 0) }
            if let running = uint32(id, kAudioDevicePropertyDeviceIsRunningSomewhere) {
                properties["RunningSomewhere"] = .bool(running != 0)
            }
            return SourceRecord(source: .audio, key: "audio:\(id)", properties: properties)
        }
    }

    private static func propertyAddress(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func deviceIDs() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = propertyAddress(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func uint32(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = propertyAddress(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = propertyAddress(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func streamCount(_ id: AudioObjectID, scope: AudioObjectPropertyScope) -> Int {
        var address = propertyAddress(kAudioDevicePropertyStreams, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr else { return 0 }
        return Int(size) / MemoryLayout<AudioStreamID>.size
    }
}
