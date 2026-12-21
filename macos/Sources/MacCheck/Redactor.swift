import CryptoKit
import Foundation
import MacSources

/// Turns source records into report-safe values. Only allowlisted properties keep their values; names,
/// identifiers, serial numbers and addresses become tags salted per installation (equal values give equal
/// tags within one installation, so sources can be joined; nothing can be looked up from a tag). Other
/// properties keep only their type.
struct Redactor {
    static let saltKey = "RedactorSalt"

    /// Properties whose values are kept: levels, states, categories and numeric ids of the model.
    static let keptKeys: Set<String> = [
        // Accessory power sources
        "Current Capacity", "Max Capacity", "Is Charging", "Is Charged", "Is Present", "Is Finishing Charge",
        "Part Identifier", "Accessory Category", "Transport Type", "Type", "Power Source State",
        "Power Source ID", "Vendor ID", "Product ID", "Time to Empty", "Time to Full Charge",
        "Battery Case Charging", "LPM Active", "Low Power Mode",
        // IORegistry
        "BatteryPercent", "BatteryStatusFlags", "BatteryLevel", "Transport", "VendorID", "ProductID",
        "PrimaryUsagePage", "PrimaryUsage", "Built-In", "ServiceClass",
        // CoreAudio
        "InputStreams", "OutputStreams", "Alive", "RunningSomewhere",
        // GameController
        "ProductCategory", "HasBattery", "BatteryState",
    ]

    /// Properties that become tags: user-chosen names, identifiers, serial numbers and addresses.
    static let taggedKeys: Set<String> = [
        "Name", "Product", "VendorName", "Accessory Identifier", "Group Identifier", "SerialNumber",
        "Hardware Serial Number", "DeviceAddress", "UID",
    ]

    /// Properties whose value is a name: they also get a "kind" (model family) without the name itself.
    static let nameKeys: Set<String> = ["Name", "Product", "VendorName"]

    private let salt: Data

    /// A fixed salt, for `--self-test` (which must not write settings).
    init(salt: Data) {
        self.salt = salt
    }

    init(defaults: UserDefaults = .standard) {
        if let salt = defaults.data(forKey: Self.saltKey), salt.count == 16 {
            self.salt = salt
        } else {
            var bytes = [UInt8](repeating: 0, count: 16)
            for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255) }
            salt = Data(bytes)
            defaults.set(salt, forKey: Self.saltKey)
        }
    }

    /// A tag such as `#3fa9c2d1` for an identifying value.
    func tag(_ value: String) -> String {
        let digest = SHA256.hash(data: salt + Data(value.utf8))
        return "#" + digest.prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    func redact(_ record: SourceRecord) -> RedactedRecord {
        var properties: [String: String] = [:]
        for (key, value) in record.properties {
            if Self.keptKeys.contains(key) {
                properties[key] = Self.scrubAddresses(Self.render(value))
            } else if Self.taggedKeys.contains(key) {
                properties[key] = value.stringValue.map(tag) ?? Self.typeName(value)
                if Self.nameKeys.contains(key), let name = value.stringValue {
                    properties[key + " kind"] = Self.kind(ofName: name)
                }
            } else {
                properties[key] = Self.typeName(value)
            }
        }
        return RedactedRecord(source: record.source.rawValue, key: tag(record.key), properties: properties)
    }

    /// The model family named in a device name, without the rest of the name.
    static func kind(ofName name: String) -> String {
        let lower = name.lowercased()
        let families: [(String, String)] = [
            ("airpods max", "AirPods Max"), ("airpods pro", "AirPods Pro"), ("airpods", "AirPods"),
            ("powerbeats", "Beats"), ("beats", "Beats"), ("magic keyboard", "Magic Keyboard"),
            ("magic mouse", "Magic Mouse"), ("magic trackpad", "Magic Trackpad"), ("keyboard", "keyboard"),
            ("mouse", "mouse"), ("trackpad", "trackpad"), ("dualsense", "DualSense"),
            ("dualshock", "DualShock"), ("xbox", "Xbox controller"), ("pro controller", "Switch Pro"),
            ("joy-con", "Joy-Con"), ("controller", "controller"), ("gamepad", "controller"),
            ("headphone", "headphones"), ("buds", "earbuds"), ("speaker", "speaker"),
        ]
        return families.first { lower.contains($0.0) }?.1 ?? "other"
    }

    static func render(_ value: PropertyValue) -> String {
        switch value {
        case let .string(text): return text
        case let .integer(number): return String(number)
        case let .double(number): return String(number)
        case let .bool(flag): return flag ? "true" : "false"
        default: return typeName(value)
        }
    }

    static func typeName(_ value: PropertyValue) -> String {
        switch value {
        case .string: return "<string>"
        case .integer, .double: return "<number>"
        case .bool: return "<bool>"
        case let .data(count): return "<data \(count) bytes>"
        case let .array(items): return "<array \(items.count)>"
        case let .dictionary(items): return "<dictionary \(items.count)>"
        case let .other(typeName): return "<\(typeName)>"
        }
    }

    /// Replaces anything shaped like a Bluetooth or MAC address.
    static func scrubAddresses(_ text: String) -> String {
        text.replacingOccurrences(of: "([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}", with: "<address>",
                                  options: .regularExpression)
    }
}

/// A record after redaction, as stored and reported.
struct RedactedRecord: Codable, Equatable {
    let source: String
    let key: String
    let properties: [String: String]
}
