import XCTest
@testable import BatteryCore

final class AccessoryGroupingTests: XCTestCase {
    private func part(_ key: String, _ kind: PartKind, _ percent: Int?, group: String?,
                      name: String = "AirPods Pro", charging: Bool = false,
                      category: String? = "Headphone") -> AccessoryPart {
        AccessoryPart(key: key, name: name, percent: percent, isCharging: charging, part: kind,
                      groupID: group, category: category)
    }

    func testPartIdentifierMapping() {
        XCTAssertEqual(PartKind(identifier: "Left"), .left)
        XCTAssertEqual(PartKind(identifier: "Right"), .right)
        XCTAssertEqual(PartKind(identifier: "Case"), .caseUnit)
        XCTAssertEqual(PartKind(identifier: "Combined"), .combined)
        XCTAssertEqual(PartKind(identifier: "Single"), .single)
        XCTAssertEqual(PartKind(identifier: nil), .single)
        XCTAssertEqual(PartKind(identifier: "Something new"), .single)
    }

    func testBudsAndCaseFormOneDeviceShowingLowerBud() {
        let devices = AccessoryGrouping.devices(from: [
            part("1", .left, 80, group: "g1"),
            part("2", .right, 60, group: "g1", charging: true),
            part("3", .caseUnit, 10, group: "g1"),
        ])
        XCTAssertEqual(devices.count, 1)
        let device = devices[0]
        XCTAssertEqual(device.percent, 60, "the icon shows the lower bud, never the case")
        XCTAssertTrue(device.isCharging)
        XCTAssertEqual(device.caseUnit?.percent, 10)
        XCTAssertEqual(device.category, "Headphone")
    }

    func testCaseOnlyDeviceHasNoIconLevel() {
        let devices = AccessoryGrouping.devices(from: [part("3", .caseUnit, 40, group: "g1")])
        XCTAssertEqual(devices.count, 1)
        XCTAssertNil(devices[0].percent)
        XCTAssertFalse(devices[0].isCharging)
    }

    func testCombinedEntryNamesTheDevice() {
        let devices = AccessoryGrouping.devices(from: [
            part("1", .left, 70, group: "g1", name: "Left"),
            part("4", .combined, 70, group: "g1", name: "Sam's AirPods"),
        ])
        XCTAssertEqual(devices.count, 1)
        XCTAssertEqual(devices[0].name, "Sam's AirPods")
        XCTAssertEqual(devices[0].percent, 70)
    }

    func testUngroupedPartsAreSeparateDevicesInInputOrder() {
        let devices = AccessoryGrouping.devices(from: [
            part("10", .single, 55, group: nil, name: "CMF Buds"),
            part("1", .left, 80, group: "g1"),
            part("11", .single, 30, group: nil, name: "Controller", category: "Game Controller"),
            part("2", .right, 90, group: "g1"),
        ])
        XCTAssertEqual(devices.map(\.name), ["CMF Buds", "AirPods Pro", "Controller"])
        XCTAssertEqual(devices.map(\.percent), [55, 80, 30])
        XCTAssertEqual(devices[2].category, "Game Controller")
    }

    func testTwoGroupsStaySeparate() {
        let devices = AccessoryGrouping.devices(from: [
            part("1", .left, 80, group: "g1"),
            part("5", .left, 40, group: "g2", name: "AirPods"),
        ])
        XCTAssertEqual(devices.count, 2)
        XCTAssertNotEqual(devices[0].key, devices[1].key)
    }
}
