import Foundation
import XCTest
@testable import BatteryCore

/// Replays a recording of the hardware check (MacCheck 1.3.2, 2026-12-21): a MacBook Pro M1 with AirPods,
/// a Magic Mouse and a DualSense. Names and identifiers were replaced by tags on the tester's Mac; the fixture
/// keeps only what the app reads (Tests/BatteryCoreTests/Fixtures).
final class RecordedFixtureTests: XCTestCase {
    private struct Snapshot: Decodable {
        struct Part: Decodable {
            let key: String
            let name: String
            let percent: Int
            let charging: Bool
            let part: String?
            let group: String?
            let category: String?
            let accessory: String?
        }

        struct Registry: Decodable {
            let key: String
            let name: String
            let percent: Int
            let serial: String?
        }

        let time: String
        let seconds: Double
        let parts: [Part]
        let registry: [Registry]

        var accessoryParts: [AccessoryPart] {
            parts.map {
                AccessoryPart(key: $0.key, name: $0.name, percent: $0.percent, isCharging: $0.charging,
                              part: PartKind(identifier: $0.part), groupID: $0.group, category: $0.category,
                              accessoryID: $0.accessory)
            }
        }

        var registryBatteries: [RegistryBattery] {
            registry.map { RegistryBattery(key: $0.key, name: $0.name, percent: $0.percent, serialNumber: $0.serial) }
        }
    }

    private func load(_ name: String) throws -> [Snapshot] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures").appendingPathComponent(name)
        let text = try String(contentsOf: url, encoding: .utf8)
        return try text.split(separator: "\n").map { try JSONDecoder().decode(Snapshot.self, from: Data($0.utf8)) }
    }

    /// The device list after each snapshot, as the app would show it.
    private func replay(_ snapshots: [Snapshot]) -> [(Snapshot, [BatteryDevice])] {
        var stabilizer = AccessoryStabilizer()
        return snapshots.map { snapshot in
            let parts = stabilizer.stabilize(snapshot.accessoryParts, at: snapshot.seconds)
            let devices = DeviceList.build(accessories: AccessoryGrouping.devices(from: parts),
                                           registry: snapshot.registryBatteries)
            return (snapshot, devices)
        }
    }

    func testMagicMouseIsShownOnce() throws {
        let snapshot = try load("macbook-m1-airpods-magic-mouse.jsonl").first { $0.time == "2026-12-21T09:11:45Z" }!
        XCTAssertEqual(snapshot.parts.count, 1)
        XCTAssertEqual(snapshot.registry.count, 1, "the same mouse is also in the IORegistry")
        let devices = replay([snapshot])[0].1
        XCTAssertEqual(devices.map(\.name), ["Magic Mouse"])
        XCTAssertEqual(devices[0].percent, 61)
    }

    func testMagicMouseKeepsItsKeyAfterSleep() throws {
        // The power-source id of the mouse changes after sleep (09:46 -> 09:52).
        let results = replay(try load("macbook-m1-airpods-magic-mouse.jsonl"))
        let keys = Set(results.flatMap { $0.1.filter { $0.name == "Magic Mouse" }.map(\.key) })
        XCTAssertEqual(keys.count, 1)
    }

    func testAirPodsDoNotFlickerWhileInUse() throws {
        let results = replay(try load("macbook-m1-airpods-magic-mouse.jsonl"))
        // Both periods with AirPods connected; macOS re-adds their entries every few seconds.
        for (first, last) in [("2026-12-21T09:37:59Z", "2026-12-21T09:46:13Z"),
                              ("2026-12-21T10:26:03Z", "2026-12-21T10:33:47Z")] {
            let window = results.filter { $0.0.time >= first && $0.0.time <= last }
            XCTAssertGreaterThan(window.count, 5)
            var caseSeen = false
            for (snapshot, devices) in window {
                let airPods = devices.filter { $0.name == "AirPods" }
                XCTAssertEqual(airPods.count, 1, "AirPods shown once at \(snapshot.time)")
                guard let device = airPods.first else { continue }
                XCTAssertNotNil(device.percent, "buds level known at \(snapshot.time)")
                let labels = device.parts.map(\.label)
                XCTAssertFalse(labels.contains(.left) != labels.contains(.right),
                               "never a single bud at \(snapshot.time): \(labels)")
                if labels.contains(.caseUnit) { caseSeen = true }
                if caseSeen { XCTAssertTrue(labels.contains(.caseUnit), "case kept at \(snapshot.time)") }
            }
        }
    }

    func testAirPodsInTheCaseShowTheSameLineWhileMacOSAlternates() throws {
        // 10:29-10:33: macOS switches every ~5 s between Left + Right and Combined (16 switches).
        let window = replay(try load("macbook-m1-airpods-magic-mouse.jsonl"))
            .filter { $0.0.time >= "2026-12-21T10:29:10Z" && $0.0.time <= "2026-12-21T10:33:06Z" }
        XCTAssertGreaterThan(window.filter { $0.0.parts.contains { $0.part == "Combined" } }.count, 5)
        let airPods = window.compactMap { $0.1.first { $0.name == "AirPods" } }
        XCTAssertEqual(airPods.count, window.count)
        XCTAssertEqual(Set(airPods.map { $0.parts.map(\.label) }), [[.left, .right, .caseUnit]],
                       "the same parts on every read")
        // The level may move, but not back and forth.
        let levels = airPods.compactMap(\.percent)
        let changes = zip(levels, levels.dropFirst()).filter { $0 != $1 }.count
        XCTAssertLessThanOrEqual(changes, 1, "levels: \(levels)")
    }

    func testAirPodsDisappearAfterGrace() throws {
        let results = replay(try load("macbook-m1-airpods-magic-mouse.jsonl"))
        // Last AirPods entry at 09:45:28; 09:52:19 is more than five minutes later.
        let later = results.first { $0.0.time == "2026-12-21T09:52:19Z" }!
        XCTAssertEqual(later.1.map(\.name), ["Magic Mouse"])
    }

    func testIconShowsTheLowestDevice() throws {
        let results = replay(try load("macbook-m1-airpods-magic-mouse.jsonl"))
        let snapshot = results.first { $0.0.time == "2026-12-21T10:29:10Z" }!
        let lowest = DeviceList.lowest(snapshot.1)
        XCTAssertEqual(lowest?.name, "Magic Mouse")
        XCTAssertEqual(lowest?.percent, 60)
        let airPods = snapshot.1.first { $0.name == "AirPods" }!
        XCTAssertEqual(airPods.percent, 99, "the lower bud, not the case")
        XCTAssertEqual(DeviceText.details(of: airPods), "Left 99% · Right 100% ⚡ · Case 88%")
    }
}
