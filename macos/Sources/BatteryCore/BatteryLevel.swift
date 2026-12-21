// Battery thresholds and level classification, copied from the Windows app
// (src/DeviceBatteryTray/Services/Settings.cs and Battery/Models.cs) so both platforms behave the same.
//
// BatteryCore uses the Swift standard library only: no Foundation, no Apple modules. It is tested on macOS
// and on Ubuntu (see .github/workflows/build.yml, job "swift-core-linux").

/// How full a battery is, relative to the user's thresholds.
public enum BatteryLevel: Equatable, Sendable {
    case unknown
    case normal
    case low
    case critical
}

/// The user's low and critical thresholds, clamped into safe ranges like on Windows.
public struct BatteryThresholds: Equatable, Sendable {
    public static let defaultLow = 20
    public static let defaultCritical = 10

    /// At or below this percentage a device counts as low (1–99).
    public let low: Int
    /// At or below this percentage a device counts as critical (0…low).
    public let critical: Int

    public init(low: Int = BatteryThresholds.defaultLow, critical: Int = BatteryThresholds.defaultCritical) {
        let clampedLow = min(max(low, 1), 99)
        self.low = clampedLow
        self.critical = min(max(critical, 0), clampedLow)
    }

    /// Classifies a percentage; `nil` (no reading) is `.unknown`.
    public func level(of percent: Int?) -> BatteryLevel {
        guard let percent else { return .unknown }
        if percent <= critical { return .critical }
        if percent <= low { return .low }
        return .normal
    }
}

/// How often the app polls, in minutes, clamped like on Windows (5–240, default 30).
public enum PollInterval {
    public static let defaultMinutes = 30

    public static func clamp(_ minutes: Int) -> Int {
        min(max(minutes, 5), 240)
    }
}
