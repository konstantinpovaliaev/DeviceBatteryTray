// The devices the app shows, built from both battery sources of macOS:
//   - accessory power sources (AirPods, Beats, other earbuds; on some Macs also the Magic devices), grouped and
//     stabilized by AccessoryGrouping and AccessoryStabilizer;
//   - IORegistry `BatteryPercent` (Magic Keyboard, Mouse and Trackpad).
// A Magic device usually appears in both; the hardware check showed that its `Accessory Identifier` equals
// the IORegistry `SerialNumber`, so the IORegistry copy is dropped then (the power source also says whether
// it is charging).

/// A battery read from the IORegistry.
public struct RegistryBattery: Equatable, Sendable {
    /// Stable while the device is paired: built from the serial number if there is one.
    public let key: String
    public let name: String
    public let percent: Int
    public let serialNumber: String?

    public init(key: String, name: String, percent: Int, serialNumber: String?) {
        self.key = key
        self.name = name
        self.percent = percent
        self.serialNumber = serialNumber
    }
}

/// One part of a device, for the details line (each bud and the case).
public struct PartReading: Equatable, Sendable {
    public enum Label: Equatable, Sendable {
        case left
        case right
        case buds
        case caseUnit
    }

    public let label: Label
    public let percent: Int
    public let isCharging: Bool

    public init(label: Label, percent: Int, isCharging: Bool) {
        self.label = label
        self.percent = percent
        self.isCharging = isCharging
    }
}

/// One device as the app shows it.
public struct BatteryDevice: Equatable, Sendable {
    public let key: String
    public let name: String
    /// The level of the device: the lower bud for earbuds, never the case. `nil` if only the case is known.
    public let percent: Int?
    public let isCharging: Bool
    /// Each bud and the case, for devices made of parts; empty otherwise.
    public let parts: [PartReading]

    public init(key: String, name: String, percent: Int?, isCharging: Bool, parts: [PartReading]) {
        self.key = key
        self.name = name
        self.percent = percent
        self.isCharging = isCharging
        self.parts = parts
    }
}

public enum DeviceList {
    /// Merges both sources, drops IORegistry duplicates, and sorts by name (then key) so that the menu order
    /// does not depend on the order macOS lists the devices in.
    public static func build(accessories: [AccessoryDevice], registry: [RegistryBattery]) -> [BatteryDevice] {
        var devices = accessories.map(device(from:))
        var knownIDs = Set(accessories.flatMap(\.accessoryIDs))
        var registryKeys = Set<String>()
        for battery in registry {
            if let serial = battery.serialNumber {
                guard knownIDs.insert(serial).inserted else { continue }
            }
            guard registryKeys.insert(battery.key).inserted else { continue }
            devices.append(BatteryDevice(key: battery.key, name: battery.name, percent: battery.percent,
                                         isCharging: false, parts: []))
        }
        return devices.sorted {
            let left = $0.name.lowercased(), right = $1.name.lowercased()
            return left != right ? left < right : $0.key < $1.key
        }
    }

    /// The device shown on the menu bar icon: the one with the lowest level.
    public static func lowest(_ devices: [BatteryDevice]) -> BatteryDevice? {
        devices.filter { $0.percent != nil }.min { $0.percent! < $1.percent! }
    }

    private static func device(from accessory: AccessoryDevice) -> BatteryDevice {
        var parts: [PartReading] = []
        func add(_ part: AccessoryPart?, _ label: PartReading.Label) {
            guard let part, let percent = part.percent else { return }
            parts.append(PartReading(label: label, percent: percent, isCharging: part.isCharging))
        }
        add(accessory.left, .left)
        add(accessory.right, .right)
        if accessory.left == nil && accessory.right == nil { add(accessory.combined, .buds) }
        add(accessory.caseUnit, .caseUnit)
        // A device of one part needs no details line.
        if accessory.left == nil && accessory.right == nil && accessory.caseUnit == nil { parts = [] }
        let name = accessory.name.isEmpty ? "Accessory" : accessory.name
        return BatteryDevice(key: accessory.key, name: name, percent: accessory.percent,
                             isCharging: accessory.isCharging, parts: parts)
    }
}

/// The texts of the menu. English only in the beta.
public enum DeviceText {
    public static func percent(_ value: Int?) -> String {
        value.map { "\($0)%" } ?? "—"
    }

    /// "Magic Mouse  60%", "AirPods  99% ⚡".
    public static func title(of device: BatteryDevice) -> String {
        "\(device.name)  \(percent(device.percent))" + (device.isCharging ? " ⚡" : "")
    }

    /// "Left 99% · Right 100% ⚡ · Case 88%"; empty for devices without parts.
    public static func details(of device: BatteryDevice) -> String {
        device.parts.map { part in
            let label: String
            switch part.label {
            case .left: label = "Left"
            case .right: label = "Right"
            case .buds: label = "Buds"
            case .caseUnit: label = "Case"
            }
            return "\(label) \(part.percent)%" + (part.isCharging ? " ⚡" : "")
        }.joined(separator: " · ")
    }
}
