import XCTest
@testable import BatteryCore

final class LowBatteryNotifierTests: XCTestCase {
    private func reading(_ percent: Int?) -> [DeviceReading] {
        [DeviceReading(key: "mouse", percent: percent)]
    }

    func testWarnsOnceAtThreshold() {
        var notifier = LowBatteryNotifier()
        XCTAssertEqual(notifier.check(reading(50), lowPercent: 20), [])
        XCTAssertEqual(notifier.check(reading(20), lowPercent: 20), ["mouse"])
        XCTAssertEqual(notifier.check(reading(15), lowPercent: 20), [])
        XCTAssertEqual(notifier.check(reading(5), lowPercent: 20), [])
    }

    func testRearmsOnlyAboveHysteresis() {
        var notifier = LowBatteryNotifier()
        XCTAssertEqual(notifier.check(reading(19), lowPercent: 20), ["mouse"])
        // 25 = low + hysteresis: still armed off.
        XCTAssertEqual(notifier.check(reading(25), lowPercent: 20), [])
        XCTAssertEqual(notifier.check(reading(18), lowPercent: 20), [])
        // 26 > low + hysteresis: re-armed.
        XCTAssertEqual(notifier.check(reading(26), lowPercent: 20), [])
        XCTAssertEqual(notifier.check(reading(20), lowPercent: 20), ["mouse"])
    }

    func testMissingReadingKeepsState() {
        var notifier = LowBatteryNotifier()
        XCTAssertEqual(notifier.check(reading(10), lowPercent: 20), ["mouse"])
        XCTAssertEqual(notifier.check(reading(nil), lowPercent: 20), [])
        XCTAssertEqual(notifier.check(reading(10), lowPercent: 20), [])
    }

    func testDevicesAreIndependentAndKeepInputOrder() {
        var notifier = LowBatteryNotifier()
        let readings = [
            DeviceReading(key: "b", percent: 5),
            DeviceReading(key: "a", percent: 90),
            DeviceReading(key: "c", percent: 12),
        ]
        XCTAssertEqual(notifier.check(readings, lowPercent: 20), ["b", "c"])
    }
}
