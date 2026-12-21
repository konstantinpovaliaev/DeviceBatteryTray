import BatteryCore
import CIOKitPrivate
import Foundation
import IOKit.ps

/// Reads the accessory power sources (AirPods, Beats, other earbuds, some controllers): the list behind
/// `pmset -g accps`. Read-only: one snapshot per call, nothing is sent to any device. This is the only file
/// that may use `CIOKitPrivate`.
public enum AccessoryPowerSource {
    /// Property names in each power-source description (IOPSKeys.h and IOPowerSourcesPrivate.h).
    public enum Key {
        public static let name = "Name"
        public static let currentCapacity = "Current Capacity"
        public static let maxCapacity = "Max Capacity"
        public static let isCharging = "Is Charging"
        public static let partIdentifier = "Part Identifier"
        public static let groupIdentifier = "Group Identifier"
        public static let accessoryCategory = "Accessory Category"
        public static let accessoryIdentifier = "Accessory Identifier"
        public static let powerSourceID = "Power Source ID"
        public static let transportType = "Transport Type"
    }

    /// Returns every accessory power source with all its properties.
    public static func read() -> [SourceRecord] {
        guard let snapshot = IOPSCopyPowerSourcesByType(Int32(CIOKitAccessoryPowerSourceType)) else { return [] }
        guard let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() else { return [] }
        let sources = list as [CFTypeRef]
        var records: [SourceRecord] = []
        for (index, source) in sources.enumerated() {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue(),
                  let bridged = description as? [AnyHashable: Any]
            else { continue }
            let properties = PropertyValue.dictionary(from: bridged)
            records.append(SourceRecord(source: .accessoryPowerSource, key: key(for: properties, index: index),
                                        properties: properties))
        }
        return records
    }

    /// Converts records into parts for `AccessoryGrouping`.
    public static func parts(from records: [SourceRecord]) -> [AccessoryPart] {
        records.filter { $0.source == .accessoryPowerSource }.map { record in
            AccessoryPart(
                key: record.key,
                name: record[Key.name]?.stringValue ?? "",
                percent: percent(of: record),
                isCharging: record[Key.isCharging]?.boolValue ?? false,
                part: PartKind(identifier: record[Key.partIdentifier]?.stringValue),
                groupID: record[Key.groupIdentifier]?.stringValue,
                category: record[Key.accessoryCategory]?.stringValue,
                accessoryID: record[Key.accessoryIdentifier]?.stringValue)
        }
    }

    /// `Current Capacity` as a percentage of `Max Capacity` (usually 100), clamped to 0–100.
    public static func percent(of record: SourceRecord) -> Int? {
        guard let current = record[Key.currentCapacity]?.intValue else { return nil }
        let maximum = record[Key.maxCapacity]?.intValue ?? 100
        guard maximum > 0 else { return nil }
        return min(max((current * 100 + maximum / 2) / maximum, 0), 100)
    }

    private static func key(for properties: [String: PropertyValue], index: Int) -> String {
        if let id = properties[Key.powerSourceID]?.intValue { return "ps:\(id)" }
        if let id = properties[Key.accessoryIdentifier]?.stringValue {
            let part = properties[Key.partIdentifier]?.stringValue ?? ""
            return "acc:\(id):\(part)"
        }
        return "index:\(index)"
    }
}
