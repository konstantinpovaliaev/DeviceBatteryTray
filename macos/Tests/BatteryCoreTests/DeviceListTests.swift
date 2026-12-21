import XCTest
@testable import BatteryCore

final class DeviceListTests: XCTestCase {
    private func accessory(_ key: String, _ kind: PartKind, _ percent: Int?, group: String? = nil,
                           name: String, accessory: String? = nil, charging: Bool = false) -> AccessoryPart {
        AccessoryPart(key: key, name: name, percent: percent, isCharging: charging, part: kind, groupID: group,
                      category: nil, accessoryID: accessory)
    }

    func testRegistryDuplicateOfAccessoryIsDropped() {
        let accessories = AccessoryGrouping.devices(from: [
            accessory("ps:1", .single, 60, name: "Magic Mouse", accessory: "SN1", charging: true),
        ])
        let devices = DeviceList.build(accessories: accessories, registry: [
            RegistryBattery(key: "reg:SN1", name: "Magic Mouse", percent: 60, serialNumber: "SN1"),
            RegistryBattery(key: "reg:SN2", name: "Magic Keyboard", percent: 80, serialNumber: "SN2"),
            RegistryBattery(key: "reg:SN2", name: "Magic Keyboard", percent: 80, serialNumber: "SN2"),
        ])
        XCTAssertEqual(devices.map(\.name), ["Magic Keyboard", "Magic Mouse"])
        XCTAssertTrue(devices[1].isCharging, "the power-source copy is kept")
    }

    func testRegistryWithoutSerialIsKept() {
        let devices = DeviceList.build(accessories: [], registry: [
            RegistryBattery(key: "reg:1", name: "Trackpad", percent: 30, serialNumber: nil),
        ])
        XCTAssertEqual(devices.count, 1)
        XCTAssertEqual(devices[0].parts, [])
        XCTAssertEqual(DeviceText.title(of: devices[0]), "Trackpad  30%")
    }

    func testCombinedBudsAndCase() {
        let accessories = AccessoryGrouping.devices(from: [
            accessory("1", .combined, 70, group: "g", name: "AirPods"),
            accessory("2", .caseUnit, 40, group: "g", name: "AirPods", charging: true),
        ])
        let device = DeviceList.build(accessories: accessories, registry: [])[0]
        XCTAssertEqual(device.percent, 70)
        XCTAssertFalse(device.isCharging, "a charging case does not make the buds charging")
        XCTAssertEqual(DeviceText.details(of: device), "Buds 70% · Case 40% ⚡")
        XCTAssertEqual(DeviceText.title(of: device), "AirPods  70%")
    }

    func testCaseOnly() {
        let accessories = AccessoryGrouping.devices(from: [
            accessory("2", .caseUnit, 40, group: "g", name: "AirPods"),
        ])
        let device = DeviceList.build(accessories: accessories, registry: [])[0]
        XCTAssertNil(device.percent)
        XCTAssertEqual(DeviceText.title(of: device), "AirPods  —")
        XCTAssertEqual(DeviceText.details(of: device), "Case 40%")
        XCTAssertNil(DeviceList.lowest([device]))
    }

    func testLowest() {
        let devices = [
            BatteryDevice(key: "a", name: "A", percent: 50, isCharging: false, parts: []),
            BatteryDevice(key: "b", name: "B", percent: nil, isCharging: false, parts: []),
            BatteryDevice(key: "c", name: "C", percent: 20, isCharging: false, parts: []),
        ]
        XCTAssertEqual(DeviceList.lowest(devices)?.key, "c")
        XCTAssertNil(DeviceList.lowest([]))
    }
}
