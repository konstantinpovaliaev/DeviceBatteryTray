import BatteryCore
import Foundation
import XCTest
@testable import MacSources

final class PropertyValueTests: XCTestCase {
    func testConvertsCoreFoundationValues() {
        XCTAssertEqual(PropertyValue(kCFBooleanTrue as Any), .bool(true))
        XCTAssertEqual(PropertyValue(NSNumber(value: 42)), .integer(42))
        XCTAssertEqual(PropertyValue(NSNumber(value: 0.5)), .double(0.5))
        XCTAssertEqual(PropertyValue("AirPods" as NSString), .string("AirPods"))
        XCTAssertEqual(PropertyValue(Data([1, 2, 3]) as NSData), .data(byteCount: 3))
        XCTAssertEqual(PropertyValue([1, "a"] as NSArray), .array([.integer(1), .string("a")]))
        XCTAssertEqual(PropertyValue(["k": 1] as NSDictionary), .dictionary(["k": .integer(1)]))
    }

    func testAccessors() {
        XCTAssertEqual(PropertyValue.integer(7).intValue, 7)
        XCTAssertEqual(PropertyValue.double(6.6).intValue, 7)
        XCTAssertNil(PropertyValue.string("7").intValue)
        XCTAssertEqual(PropertyValue.integer(1).boolValue, true)
        XCTAssertEqual(PropertyValue.bool(false).boolValue, false)
        XCTAssertEqual(PropertyValue.string("x").stringValue, "x")
    }
}

final class AccessoryPowerSourceTests: XCTestCase {
    /// Shaped like one entry of `pmset -g accps`; the hardware check replaces it with recorded fixtures.
    private func record(_ properties: [String: Any], key: String = "ps:1") -> SourceRecord {
        SourceRecord(source: .accessoryPowerSource, key: key,
                     properties: PropertyValue.dictionary(from: properties as [AnyHashable: Any]))
    }

    func testPercentFromCapacity() {
        XCTAssertEqual(AccessoryPowerSource.percent(of: record(["Current Capacity": 80, "Max Capacity": 100])), 80)
        XCTAssertEqual(AccessoryPowerSource.percent(of: record(["Current Capacity": 1, "Max Capacity": 2])), 50)
        XCTAssertEqual(AccessoryPowerSource.percent(of: record(["Current Capacity": 120])), 100)
        XCTAssertNil(AccessoryPowerSource.percent(of: record(["Current Capacity": 50, "Max Capacity": 0])))
        XCTAssertNil(AccessoryPowerSource.percent(of: record(["Name": "x"])))
    }

    func testPartsFromRecords() {
        let parts = AccessoryPowerSource.parts(from: [
            record(["Name": "AirPods", "Current Capacity": 70, "Max Capacity": 100, "Is Charging": false,
                    "Part Identifier": "Left", "Group Identifier": "G", "Accessory Category": "Headphone"],
                   key: "ps:1"),
            record(["Name": "AirPods", "Current Capacity": 40, "Max Capacity": 100, "Is Charging": true,
                    "Part Identifier": "Case", "Group Identifier": "G"], key: "ps:2"),
        ])
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[0].part, .left)
        XCTAssertEqual(parts[0].percent, 70)
        XCTAssertEqual(parts[1].part, .caseUnit)
        XCTAssertTrue(parts[1].isCharging)
        let devices = AccessoryGrouping.devices(from: parts)
        XCTAssertEqual(devices.count, 1)
        XCTAssertEqual(devices[0].percent, 70)
    }

    func testRegistryBatteries() {
        func registry(_ properties: [String: Any], key: String) -> SourceRecord {
            SourceRecord(source: .registry, key: key,
                         properties: PropertyValue.dictionary(from: properties as [AnyHashable: Any]))
        }
        let batteries = RegistrySource.batteries(from: [
            registry(["BatteryPercent": 61, "Product": "Magic Mouse", "SerialNumber": "SN1"], key: "reg:1"),
            registry(["Product": "DualSense", "Transport": "Bluetooth"], key: "reg:2"),
            registry(["BatteryPercent": 140, "Product": "Trackpad", "SerialNumber": ""], key: "reg:3"),
        ])
        XCTAssertEqual(batteries, [
            RegistryBattery(key: "serial:SN1", name: "Magic Mouse", percent: 61, serialNumber: "SN1"),
            RegistryBattery(key: "reg:3", name: "Trackpad", percent: 100, serialNumber: nil),
        ])
    }

    func testAccessoryIdentifierIsKept() {
        let parts = AccessoryPowerSource.parts(from: [
            record(["Name": "Magic Mouse", "Current Capacity": 60, "Accessory Identifier": "SN1"], key: "ps:9"),
        ])
        XCTAssertEqual(parts.first?.accessoryID, "SN1")
        XCTAssertEqual(AccessoryGrouping.deviceKey(of: parts[0]), "accessory:SN1")
    }

    /// Runs on the CI runner, which has no accessories: the call must succeed and return quickly.
    func testReadersRunWithoutDevices() {
        _ = AccessoryPowerSource.read()
        _ = RegistrySource.read()
        _ = AudioConnectionSource.read()
    }
}
