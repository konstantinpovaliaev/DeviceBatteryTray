import XCTest
@testable import BatteryCore

final class AccessoryStabilizerTests: XCTestCase {
    private func part(_ key: String, _ kind: PartKind, _ percent: Int, group: String? = "g1",
                      accessory: String? = nil, charging: Bool = false) -> AccessoryPart {
        AccessoryPart(key: key, name: "AirPods", percent: percent, isCharging: charging, part: kind,
                      groupID: group, category: "Headset", accessoryID: accessory)
    }

    private func kinds(_ parts: [AccessoryPart]) -> [PartKind] { parts.map(\.part) }

    func testMissingPartIsKeptWithinGrace() {
        var stabilizer = AccessoryStabilizer(grace: 60)
        _ = stabilizer.stabilize([part("1", .left, 90), part("2", .right, 80), part("3", .caseUnit, 50)], at: 0)
        let shown = stabilizer.stabilize([part("2", .right, 79)], at: 10)
        XCTAssertEqual(kinds(shown), [.left, .right, .caseUnit])
        XCTAssertEqual(shown.first { $0.part == .right }?.percent, 79, "a part read now wins")
        XCTAssertEqual(shown.first { $0.part == .left }?.percent, 90)
    }

    func testMissingPartExpiresAfterGrace() {
        var stabilizer = AccessoryStabilizer(grace: 60)
        _ = stabilizer.stabilize([part("1", .left, 90), part("3", .caseUnit, 50)], at: 0)
        XCTAssertEqual(stabilizer.nextExpiry, 60)
        let shown = stabilizer.stabilize([part("1", .left, 89)], at: 61)
        XCTAssertEqual(kinds(shown), [.left])
        XCTAssertEqual(stabilizer.stabilize([], at: 200), [])
        XCTAssertNil(stabilizer.nextExpiry)
    }

    func testCombinedReplacesSeparateBudsAndBack() {
        var stabilizer = AccessoryStabilizer(grace: 60)
        _ = stabilizer.stabilize([part("1", .left, 99), part("2", .right, 100), part("3", .caseUnit, 88)], at: 0)
        XCTAssertEqual(kinds(stabilizer.stabilize([part("4", .combined, 99), part("3", .caseUnit, 88)], at: 5)),
                       [.combined, .caseUnit])
        XCTAssertEqual(kinds(stabilizer.stabilize([part("5", .left, 100), part("6", .right, 99)], at: 10)),
                       [.left, .right, .caseUnit])
    }

    func testWithoutBudsReadNowTheLatestRepresentationIsShown() {
        var stabilizer = AccessoryStabilizer(grace: 60)
        _ = stabilizer.stabilize([part("1", .left, 99), part("2", .right, 100)], at: 0)
        _ = stabilizer.stabilize([part("4", .combined, 99)], at: 5)
        XCTAssertEqual(kinds(stabilizer.stabilize([part("3", .caseUnit, 88)], at: 10)), [.combined, .caseUnit])
        XCTAssertEqual(kinds(stabilizer.stabilize([], at: 20)), [.combined, .caseUnit])
    }

    func testDeviceKeyFollowsAccessoryIdentifierWhenPowerSourceIdChanges() {
        var stabilizer = AccessoryStabilizer(grace: 60)
        let before = part("ps:1", .single, 60, group: nil, accessory: "mouse")
        let after = part("ps:2", .single, 59, group: nil, accessory: "mouse")
        _ = stabilizer.stabilize([before], at: 0)
        let shown = stabilizer.stabilize([after], at: 10)
        XCTAssertEqual(shown, [after], "one mouse, not two")
    }

    func testOrderFollowsFirstAppearance() {
        var stabilizer = AccessoryStabilizer(grace: 60)
        let mouse = part("m", .single, 60, group: nil, accessory: "mouse")
        _ = stabilizer.stabilize([mouse, part("1", .combined, 90)], at: 0)
        let shown = stabilizer.stabilize([part("2", .combined, 90), mouse], at: 5)
        XCTAssertEqual(shown.map(\.key), ["m", "2"])
    }
}
