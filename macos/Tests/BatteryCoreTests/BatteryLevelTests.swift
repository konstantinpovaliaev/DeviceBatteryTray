import XCTest
@testable import BatteryCore

final class BatteryLevelTests: XCTestCase {
    func testDefaultsMatchWindows() {
        let thresholds = BatteryThresholds()
        XCTAssertEqual(thresholds.low, 20)
        XCTAssertEqual(thresholds.critical, 10)
    }

    func testClassificationBoundaries() {
        let thresholds = BatteryThresholds()
        XCTAssertEqual(thresholds.level(of: nil), .unknown)
        XCTAssertEqual(thresholds.level(of: 0), .critical)
        XCTAssertEqual(thresholds.level(of: 10), .critical)
        XCTAssertEqual(thresholds.level(of: 11), .low)
        XCTAssertEqual(thresholds.level(of: 20), .low)
        XCTAssertEqual(thresholds.level(of: 21), .normal)
        XCTAssertEqual(thresholds.level(of: 100), .normal)
    }

    func testThresholdsAreClampedLikeOnWindows() {
        XCTAssertEqual(BatteryThresholds(low: 0, critical: 0).low, 1)
        XCTAssertEqual(BatteryThresholds(low: 150, critical: 10).low, 99)
        XCTAssertEqual(BatteryThresholds(low: 30, critical: -5).critical, 0)
        XCTAssertEqual(BatteryThresholds(low: 30, critical: 50).critical, 30)
    }

    func testPollIntervalIsClamped() {
        XCTAssertEqual(PollInterval.defaultMinutes, 30)
        XCTAssertEqual(PollInterval.clamp(1), 5)
        XCTAssertEqual(PollInterval.clamp(60), 60)
        XCTAssertEqual(PollInterval.clamp(1000), 240)
    }
}
