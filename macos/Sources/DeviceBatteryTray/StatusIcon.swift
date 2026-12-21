import AppKit
import BatteryCore

/// The menu bar icon: a battery symbol filled to the level of the lowest device, its percentage next to it,
/// amber when low and red when critical (like the Windows icons).
@MainActor
enum StatusIcon {
    /// The symbol shows the level; charging is shown with ⚡ in the title, because the only symbol with a bolt
    /// (`battery.100percent.bolt`) looks full.
    static func symbolName(percent: Int?) -> String {
        guard let percent else { return "battery.0percent" }
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    static func tint(for level: BatteryLevel) -> NSColor? {
        switch level {
        case .low: return .systemOrange
        case .critical: return .systemRed
        case .normal, .unknown: return nil
        }
    }

    static func apply(to button: NSStatusBarButton, devices: [BatteryDevice], thresholds: BatteryThresholds) {
        let lowest = DeviceList.lowest(devices)
        let name = symbolName(percent: lowest?.percent)
        let description = lowest.map { DeviceText.title(of: $0) } ?? "No devices with a battery level"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description)
            ?? NSImage(systemSymbolName: "battery.0percent", accessibilityDescription: description)
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading
        button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        button.title = lowest.map { " " + DeviceText.percent($0.percent) + ($0.isCharging ? " ⚡" : "") } ?? ""
        button.contentTintColor = tint(for: thresholds.level(of: lowest?.percent))
        button.appearsDisabled = lowest == nil
        button.toolTip = devices.isEmpty ? "DeviceBatteryTray: no devices with a battery level"
            : devices.map { device in
                let details = DeviceText.details(of: device)
                return DeviceText.title(of: device) + (details.isEmpty ? "" : " (\(details))")
            }.joined(separator: "\n")
    }
}
