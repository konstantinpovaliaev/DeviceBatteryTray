import Foundation

/// Evidence counters for the open questions of the hardware check (docs: section 10 of the macOS plan).
/// Updated on every snapshot, also when the snapshot is not stored because nothing changed; kept in
/// UserDefaults so they survive restarts and the update test.
struct Stats: Codable {
    var firstLaunch = Date()
    /// The build that started this test. nil in data written by builds before this field existed. A different
    /// build at generation 1 means a new test: see `isFromEarlierTest`.
    var buildTag: String?
    var lastSnapshot: Date?
    var snapshots = 0
    var generationsSeen: [Int] = []

    // Q1: accessory power sources
    var snapshotsWithIOPS = 0
    var snapshotsWithIOPSLevel = 0
    var iopsKinds: Set<String> = [] // "kind / category / transport"

    // Q2: non-Apple headphones
    var otherAudioConnectedSnapshots = 0
    var otherAudioWithIOPS = 0
    var nonAppleIOPSHeadphoneSnapshots = 0

    // Q3: connection signal
    var appleAudioConnectedSnapshots = 0
    var appleAudioWithIOPSLevel = 0
    var consecutiveAppleAudioWithoutIOPS = 0
    var iopsHeadphoneWithoutAudio = 0

    // Q4: join keys
    var registryBatterySnapshots = 0
    var registryKinds: Set<String> = []
    var joinIOPSRegistry = 0
    var joinIOPSController = 0
    var joinRegistryController = 0

    // Q5 and Q7: game controllers
    var controllerTestOn = false
    var controllerSnapshots = 0
    var controllerWithBattery = 0
    var controllerForegroundChanges = 0
    var controllerBackgroundChanges = 0
    var lastControllerLevels: [String: String] = [:]
    var iopsGameControllerSnapshots = 0
    var controllerAnswer: String?

    // Q6: permissions, login item and the update test
    var notificationStatus: String?
    var loginItemStatus: String?
    var updateResults: [String] = []
    var promptsAfterUpdateAnswer: String?

    // Bluetooth fallback test
    var bluetoothTestAsked = false
    var bluetoothTestResult: String?

    // Reminder
    var reminderShown = false

    static let defaultsKey = "MacCheckStats"

    static func load(from defaults: UserDefaults = .standard) -> Stats? {
        guard let data = defaults.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(Stats.self, from: data)
    }

    /// True if this data belongs to an earlier test and the running copy starts a new one. Removing an app
    /// leaves its settings and its container behind, so a newer build moved to Applications would otherwise
    /// continue the old recording (old counters, "report ready" at once, no welcome or Open at login).
    /// Generation 2 of the update test keeps the build tag of generation 1, so it always continues.
    func isFromEarlierTest(buildTag current: String, generation: Int) -> Bool {
        generation == 1 && buildTag != current
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }

    /// Updates the counters from one snapshot of redacted records.
    mutating func add(_ records: [RedactedRecord], appIsActive: Bool, at time: Date = Date()) {
        snapshots += 1
        lastSnapshot = time
        let iops = records.filter { $0.source == "accessory-power-source" }
        let registry = records.filter { $0.source == "registry" }
        let audio = records.filter { $0.source == "audio" }
        let controllers = records.filter { $0.source == "controller" }

        // Q1
        if !iops.isEmpty { snapshotsWithIOPS += 1 }
        let iopsWithLevel = iops.filter { $0.properties["Current Capacity"] != nil }
        if !iopsWithLevel.isEmpty { snapshotsWithIOPSLevel += 1 }
        for record in iops {
            let p = record.properties
            iopsKinds.insert([p["Name kind"] ?? "?", p["Accessory Category"] ?? "?", p["Transport Type"] ?? "?"]
                .joined(separator: " / "))
        }

        // Q2 and Q3
        let iopsNames = Set(iopsWithLevel.compactMap { $0.properties["Name"] })
        let appleAudio = audio.filter { Self.isApple($0.properties["Name kind"]) }
        let otherAudio = audio.filter { !Self.isApple($0.properties["Name kind"]) }
        if !otherAudio.isEmpty {
            otherAudioConnectedSnapshots += 1
            if otherAudio.contains(where: { iopsNames.contains($0.properties["Name"] ?? "") }) {
                otherAudioWithIOPS += 1
            }
        }
        if iops.contains(where: { Self.isHeadphone($0) && !Self.isApple($0.properties["Name kind"]) }) {
            nonAppleIOPSHeadphoneSnapshots += 1
        }
        if !appleAudio.isEmpty {
            appleAudioConnectedSnapshots += 1
            if appleAudio.contains(where: { iopsNames.contains($0.properties["Name"] ?? "") }) {
                appleAudioWithIOPSLevel += 1
                consecutiveAppleAudioWithoutIOPS = 0
            } else {
                consecutiveAppleAudioWithoutIOPS += 1
            }
        } else {
            consecutiveAppleAudioWithoutIOPS = 0
        }
        let audioNames = Set(audio.compactMap { $0.properties["Name"] })
        if iopsWithLevel.contains(where: { Self.isHeadphone($0) && !audioNames.contains($0.properties["Name"] ?? "") }) {
            iopsHeadphoneWithoutAudio += 1
        }

        // Q4
        let registryWithBattery = registry.filter {
            $0.properties["BatteryPercent"] != nil || $0.properties["BatteryLevel"] != nil
        }
        if !registryWithBattery.isEmpty { registryBatterySnapshots += 1 }
        for record in registryWithBattery {
            registryKinds.insert([record.properties["Product kind"] ?? "?", record.properties["ServiceClass"] ?? "?",
                                  record.properties["Transport"] ?? "?"].joined(separator: " / "))
        }
        let allIOPSNames = Set(iops.compactMap { $0.properties["Name"] })
        let registryNames = Set(registry.compactMap { $0.properties["Product"] })
        let controllerNames = Set(controllers.compactMap { $0.properties["VendorName"] })
        if !allIOPSNames.isDisjoint(with: registryNames) { joinIOPSRegistry += 1 }
        if !allIOPSNames.isDisjoint(with: controllerNames) { joinIOPSController += 1 }
        if !registryNames.isDisjoint(with: controllerNames) { joinRegistryController += 1 }

        // Q5 and Q7
        if iops.contains(where: { ($0.properties["Accessory Category"] ?? "").lowercased().contains("game")
                                  || Self.isControllerKind($0.properties["Name kind"]) }) {
            iopsGameControllerSnapshots += 1
        }
        if !controllers.isEmpty {
            controllerSnapshots += 1
            if controllers.contains(where: { $0.properties["BatteryLevel"] != nil }) { controllerWithBattery += 1 }
        }
        var levels: [String: String] = [:]
        for record in controllers {
            levels[record.key] = (record.properties["BatteryLevel"] ?? "") + " " + (record.properties["BatteryState"] ?? "")
        }
        for (key, level) in levels where lastControllerLevels[key] != nil && lastControllerLevels[key] != level {
            if appIsActive { controllerForegroundChanges += 1 } else { controllerBackgroundChanges += 1 }
        }
        lastControllerLevels = levels
    }

    static func isApple(_ kind: String?) -> Bool {
        ["AirPods", "AirPods Pro", "AirPods Max", "Beats"].contains(kind ?? "")
    }

    static func isControllerKind(_ kind: String?) -> Bool {
        ["DualSense", "DualShock", "Xbox controller", "Switch Pro", "Joy-Con", "controller"].contains(kind ?? "")
    }

    static func isHeadphone(_ record: RedactedRecord) -> Bool {
        let category = (record.properties["Accessory Category"] ?? "").lowercased()
        let kind = record.properties["Name kind"] ?? ""
        return category.contains("head") || category.contains("audio") || category.contains("ear")
            || isApple(kind) || kind == "headphones" || kind == "earbuds"
    }
}
