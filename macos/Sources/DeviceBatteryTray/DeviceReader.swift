import BatteryCore
import Foundation
import MacSources

/// Reads both battery sources and turns them into the device list, keeping parts that macOS drops for a
/// moment (see AccessoryStabilizer).
@MainActor
final class DeviceReader {
    private var stabilizer = AccessoryStabilizer()

    /// The time the stabilizer works with: wall-clock seconds, so that time spent asleep counts.
    static func now() -> Double { Date().timeIntervalSinceReferenceDate }

    func read() -> [BatteryDevice] {
        let parts = stabilizer.stabilize(AccessoryPowerSource.parts(from: AccessoryPowerSource.read()), at: Self.now())
        return DeviceList.build(accessories: AccessoryGrouping.devices(from: parts),
                                registry: RegistrySource.batteries(from: RegistrySource.read()))
    }

    /// When the list changes without a new read (a kept part expires), so that it can be read again then.
    var nextChange: Date? {
        stabilizer.nextChange(after: Self.now()).map { Date(timeIntervalSinceReferenceDate: $0) }
    }
}

@MainActor
enum SelfTest {
    static func run() -> Int32 {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let tag = info["DeviceBatteryTrayBuildTag"] as? String ?? "local"
        print("DeviceBatteryTray \(version) build \(tag)")
        let devices = DeviceReader().read()
        print("\(devices.count) device(s)")
        for device in devices {
            let details = DeviceText.details(of: device)
            print("  " + DeviceText.title(of: device) + (details.isEmpty ? "" : " (\(details))"))
        }
        print("self-test passed")
        return 0
    }
}
