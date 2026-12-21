import GameController

/// Reads the battery of game controllers through GameController. Read-only: this file never sets the
/// player index, light, haptics, motion sensors or adaptive triggers, and never starts wireless discovery
/// (checked by Scripts/check-binary.sh). The product uses it only behind the opt-in menu option
/// "Game controllers (experimental)"; MacCheck only after the tester turns on "Test game controllers".
@MainActor
public enum ControllerSource {
    public static func read() -> [SourceRecord] {
        GCController.controllers().enumerated().map { index, controller in
            var properties: [String: PropertyValue] = [
                "ProductCategory": .string(controller.productCategory),
                "HasBattery": .bool(controller.battery != nil),
            ]
            if let vendor = controller.vendorName { properties["VendorName"] = .string(vendor) }
            if let battery = controller.battery {
                properties["BatteryLevel"] = .double(Double(battery.batteryLevel))
                properties["BatteryState"] = .string(stateName(battery.batteryState))
            }
            return SourceRecord(source: .controller, key: "gc:\(index)", properties: properties)
        }
    }

    private static func stateName(_ state: GCDeviceBattery.State) -> String {
        switch state {
        case .discharging: return "discharging"
        case .charging: return "charging"
        case .full: return "full"
        case .unknown: return "unknown"
        @unknown default: return "other"
        }
    }
}
