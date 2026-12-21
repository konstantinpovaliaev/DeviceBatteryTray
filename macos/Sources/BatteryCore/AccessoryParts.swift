// Grouping of accessory power-source entries into devices.
//
// macOS lists AirPods-like accessories as several power sources, one per part ("Left", "Right", "Case",
// sometimes "Combined"), joined by a shared "Group Identifier". Single-part accessories (other earbuds,
// keyboards, controllers) have no group or a group of their own. MacSources converts the IOKit dictionaries
// into `AccessoryPart` values; this file only groups them. The rules are refined with fixtures from the
// hardware check (Phase 0) before the app uses them (Phase 2).

/// Which part of a multi-part accessory an entry describes.
public enum PartKind: Equatable, Sendable {
    case left
    case right
    case caseUnit
    case combined
    case single

    /// Maps the `Part Identifier` value; unknown or missing values are `.single`.
    public init(identifier: String?) {
        switch identifier?.lowercased() {
        case "left": self = .left
        case "right": self = .right
        case "case": self = .caseUnit
        case "combined": self = .combined
        default: self = .single
        }
    }
}

/// One accessory power-source entry, already converted to plain values.
public struct AccessoryPart: Equatable, Sendable {
    /// Stable key while the process runs (for example the power-source id); never shown or logged.
    public let key: String
    public let name: String
    public let percent: Int?
    public let isCharging: Bool
    public let part: PartKind
    public let groupID: String?
    public let category: String?
    /// The accessory's own identifier (`Accessory Identifier`): stays the same when macOS gives the entry a new
    /// power-source id, for example after sleep. For Magic devices it equals the IORegistry `SerialNumber`.
    public let accessoryID: String?

    public init(key: String, name: String, percent: Int?, isCharging: Bool, part: PartKind,
                groupID: String?, category: String?, accessoryID: String? = nil) {
        self.key = key
        self.accessoryID = accessoryID
        self.name = name
        self.percent = percent
        self.isCharging = isCharging
        self.part = part
        self.groupID = groupID
        self.category = category
    }
}

/// One physical device built from one or more parts.
public struct AccessoryDevice: Equatable, Sendable {
    public let key: String
    public let name: String
    public let category: String?
    public let left: AccessoryPart?
    public let right: AccessoryPart?
    public let caseUnit: AccessoryPart?
    public let combined: AccessoryPart?
    public let single: AccessoryPart?

    /// The level shown on the icon: the lower bud (like on Windows), else the combined or single level.
    /// The case never sets the icon level; it appears in the tooltip only.
    public var percent: Int? {
        let buds = [left?.percent, right?.percent].compactMap { $0 }
        if let lowest = buds.min() { return lowest }
        return combined?.percent ?? single?.percent
    }

    /// True if any part shown on the icon is charging.
    public var isCharging: Bool {
        [left, right, combined, single].contains { $0?.isCharging == true }
    }

    /// The accessory identifiers of all parts (used to drop the same device found in the IORegistry).
    public var accessoryIDs: [String] {
        [left, right, caseUnit, combined, single].compactMap { $0?.accessoryID }
    }
}

public enum AccessoryGrouping {
    /// Groups parts by `groupID`; parts without a group become devices of their own. The order follows the
    /// first appearance of each device in the input, so the result is stable between polls.
    /// The key of the device a part belongs to: its group, else its accessory identifier, else its own key.
    /// Power-source ids change whenever macOS re-adds an entry, so they are the last choice.
    public static func deviceKey(of part: AccessoryPart) -> String {
        if let group = part.groupID { return "group:" + group }
        if let accessory = part.accessoryID { return "accessory:" + accessory }
        return "part:" + part.key
    }

    public static func devices(from parts: [AccessoryPart]) -> [AccessoryDevice] {
        var order: [String] = []
        var groups: [String: [AccessoryPart]] = [:]
        for part in parts {
            let groupKey = deviceKey(of: part)
            if groups[groupKey] == nil {
                order.append(groupKey)
                groups[groupKey] = []
            }
            groups[groupKey]!.append(part)
        }
        return order.map { groupKey in makeDevice(key: groupKey, parts: groups[groupKey]!) }
    }

    private static func makeDevice(key: String, parts: [AccessoryPart]) -> AccessoryDevice {
        func first(_ kind: PartKind) -> AccessoryPart? { parts.first { $0.part == kind } }
        let named = first(.combined) ?? first(.single) ?? parts[0]
        return AccessoryDevice(
            key: key,
            name: named.name,
            category: parts.lazy.compactMap(\.category).first,
            left: first(.left),
            right: first(.right),
            caseUnit: first(.caseUnit),
            combined: first(.combined),
            single: first(.single))
    }
}
