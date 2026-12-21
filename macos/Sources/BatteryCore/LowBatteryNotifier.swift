// Same rule as src/DeviceBatteryTray/Services/LowBatteryNotifier.cs: warn once when a device drops to the
// low threshold, and again only after it has been charged noticeably above it.

/// One device reading, as the notifier needs it.
public struct DeviceReading: Equatable, Sendable {
    public let key: String
    public let percent: Int?

    public init(key: String, percent: Int?) {
        self.key = key
        self.percent = percent
    }
}

/// Decides when to warn about a low battery.
public struct LowBatteryNotifier: Sendable {
    /// A warned device is warned again only after it rose above `low + hysteresis`.
    public static let hysteresis = 5

    private var warned: Set<String> = []

    public init() {}

    /// Returns the keys of the devices to warn about now, in input order.
    public mutating func check(_ readings: [DeviceReading], lowPercent: Int) -> [String] {
        var toWarn: [String] = []
        for reading in readings {
            guard let percent = reading.percent else { continue }
            if percent <= lowPercent {
                if warned.insert(reading.key).inserted {
                    toWarn.append(reading.key)
                }
            } else if percent > lowPercent + Self.hysteresis {
                warned.remove(reading.key)
            }
        }
        return toWarn
    }
}
