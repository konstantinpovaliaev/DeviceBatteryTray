import BatteryCore
import Foundation
import IOKit

/// Reads battery properties of HID devices from the IORegistry (Magic Keyboard, Mouse and Trackpad report
/// `BatteryPercent` there). Read-only: only `IORegistryEntryCreateCFProperty`; no device is opened.
public enum RegistrySource {
    /// Service classes that are searched. `AppleDeviceManagementHIDEventService` is where the Magic devices
    /// publish `BatteryPercent`; `IOHIDDevice` is searched to learn which other devices report it.
    public static let serviceClasses = ["AppleDeviceManagementHIDEventService", "IOHIDDevice"]

    /// Properties that are read; no other property is touched.
    public static let keys = [
        "BatteryPercent", "BatteryStatusFlags", "BatteryLevel", "Product", "Transport", "VendorID", "ProductID",
        "PrimaryUsagePage", "PrimaryUsage", "Built-In", "SerialNumber", "DeviceAddress",
    ]

    /// Returns the services of `serviceClasses` that report a battery or use a Bluetooth transport.
    public static func read() -> [SourceRecord] {
        var records: [SourceRecord] = []
        for serviceClass in serviceClasses {
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(serviceClass), &iterator)
                    == KERN_SUCCESS
            else { continue }
            defer { IOObjectRelease(iterator) }
            var service = IOIteratorNext(iterator)
            while service != 0 {
                if let record = record(for: service, serviceClass: serviceClass) {
                    records.append(record)
                }
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
        }
        return records
    }

    private static func record(for service: io_registry_entry_t, serviceClass: String) -> SourceRecord? {
        var properties: [String: PropertyValue] = [:]
        for key in keys {
            guard let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue()
            else { continue }
            properties[key] = PropertyValue(value)
        }
        let transport = properties["Transport"]?.stringValue?.lowercased() ?? ""
        guard properties["BatteryPercent"] != nil || properties["BatteryLevel"] != nil
                || transport.contains("bluetooth")
        else { return nil }
        properties["ServiceClass"] = .string(serviceClass)
        var entryID: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(service, &entryID)
        return SourceRecord(source: .registry, key: "reg:\(entryID)", properties: properties)
    }

    /// The batteries among the records: services that report `BatteryPercent` (the Magic devices). Services
    /// without it are only searched to learn which devices report a battery.
    public static func batteries(from records: [SourceRecord]) -> [RegistryBattery] {
        records.filter { $0.source == .registry }.compactMap { record in
            guard let percent = record["BatteryPercent"]?.intValue else { return nil }
            let serial = record["SerialNumber"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
            return RegistryBattery(
                key: serial.map { "serial:" + $0 } ?? record.key,
                name: record["Product"]?.stringValue ?? "Bluetooth device",
                percent: min(max(percent, 0), 100),
                serialNumber: serial)
        }
    }
}
