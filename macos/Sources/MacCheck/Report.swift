import Foundation

/// Builds the text the tester pastes into the issue form: header, one conclusion per open question,
/// counters, then the stored snapshots (newest last), cut to fit one issue field.
enum Report {
    /// GitHub allows 65,536 characters per issue body and the form has two report fields.
    static let maxCharacters = 30_000

    static func build(stats: Stats, recorder: Recorder) -> String {
        var lines: [String] = []
        lines.append("### \(Variant.name) \(Variant.version), build \(Variant.buildTag)")
        lines.append("")
        lines.append("- macOS \(Variant.macOSVersion), \(Variant.model), \(Variant.architecture)")
        lines.append("- Sandbox: \(Variant.isSandboxed ? "yes" : "no"); generation \(Variant.generation)"
                     + "; generations seen: \(stats.generationsSeen.map(String.init).joined(separator: ", "))")
        lines.append("- Recording since \(format(stats.firstLaunch)), \(stats.snapshots) snapshots"
                     + ", last \(stats.lastSnapshot.map(format) ?? "never")")
        lines.append("")
        lines.append("#### Conclusions")
        lines.append("")
        lines += conclusions(stats).map { "- " + $0 }
        lines.append("")
        lines.append("#### Seen")
        lines.append("")
        lines.append("- Accessory power sources (kind / category / transport): "
                     + list(stats.iopsKinds))
        lines.append("- IORegistry with battery (kind / class / transport): " + list(stats.registryKinds))
        if !stats.updateResults.isEmpty {
            lines.append("- Update test: " + stats.updateResults.joined(separator: "; "))
        }
        if let result = stats.bluetoothTestResult {
            lines.append("- Bluetooth test: " + result)
        }
        lines.append("")

        let header = lines.joined(separator: "\n")
        let events = recorder.readEvents()
        var body: [String] = []
        var used = header.count + 200
        var omitted = 0
        // Newest first while there is room, then printed oldest first.
        for event in events.reversed() {
            let text = render(event)
            if used + text.count > maxCharacters {
                omitted += 1
                continue
            }
            used += text.count + 1
            body.append(text)
        }
        var report = header + "#### Recording\n\n```text\n"
        if omitted > 0 { report += "(\(omitted) older entries omitted)\n" }
        report += body.reversed().joined(separator: "\n") + "\n```\n"
        return report
    }

    /// One line per open question: ✅ answered yes, ❌ answered no, ❓ not enough data yet.
    static func conclusions(_ s: Stats) -> [String] {
        var result: [String] = []
        let copy = Variant.isSandboxed ? "sandboxed" : "not sandboxed"

        if s.snapshotsWithIOPSLevel > 0 {
            result.append("✅ Q1 accessory power sources give levels (\(copy)): \(s.snapshotsWithIOPSLevel) snapshots")
        } else if s.appleAudioConnectedSnapshots >= 2 {
            result.append("❌ Q1 accessory power sources gave no level while AirPods/Beats were connected (\(copy)):"
                          + " \(s.appleAudioConnectedSnapshots) snapshots")
        } else {
            result.append("❓ Q1 accessory power sources (\(copy)): no accessory seen yet")
        }

        if s.otherAudioWithIOPS > 0 || s.nonAppleIOPSHeadphoneSnapshots > 0 {
            result.append("✅ Q2 non-Apple headphones appear in accessory power sources: "
                          + "\(max(s.otherAudioWithIOPS, s.nonAppleIOPSHeadphoneSnapshots)) snapshots")
        } else if s.otherAudioConnectedSnapshots >= 2 {
            result.append("❌ Q2 non-Apple Bluetooth audio connected but not in accessory power sources: "
                          + "\(s.otherAudioConnectedSnapshots) snapshots")
        } else {
            result.append("❓ Q2 non-Apple headphones: none connected yet")
        }

        if s.appleAudioWithIOPSLevel > 0 {
            result.append("✅ Q3 CoreAudio lists the same headphones as accessory power sources: "
                          + "\(s.appleAudioWithIOPSLevel) snapshots; listed by accessory power sources but not by "
                          + "CoreAudio (nearby, not connected?): \(s.iopsHeadphoneWithoutAudio) snapshots")
        } else {
            result.append("❓ Q3 connection signal: no snapshot with the same headphones in CoreAudio and accessory "
                          + "power sources yet (\(s.iopsHeadphoneWithoutAudio) with accessory power sources only)")
        }

        let joins = "IOPS+IORegistry \(s.joinIOPSRegistry), IOPS+GameController \(s.joinIOPSController), "
            + "IORegistry+GameController \(s.joinRegistryController)"
        result.append((s.joinIOPSRegistry + s.joinIOPSController + s.joinRegistryController > 0 ? "✅" : "❓")
                      + " Q4 same name in two sources: " + joins
                      + "; IORegistry battery: \(s.registryBatterySnapshots) snapshots")

        if !s.controllerTestOn {
            result.append("❓ Q5 controller updates in the background: \"Test game controllers\" is off")
        } else if s.controllerBackgroundChanges > 0 {
            result.append("✅ Q5 controller battery changed while MacCheck was in the background: "
                          + "\(s.controllerBackgroundChanges) times (foreground: \(s.controllerForegroundChanges))")
        } else {
            result.append("❓ Q5 no background change yet: \(s.controllerWithBattery) snapshots with a controller battery, "
                          + "\(s.controllerForegroundChanges) foreground changes")
        }

        let notification = s.notificationStatus ?? "not asked"
        let login = s.loginItemStatus ?? "not registered"
        let q6ok = notification == "authorized" && login == "enabled"
        var q6 = (q6ok ? "✅" : (s.notificationStatus == nil ? "❓" : "❌"))
            + " Q6 notifications: \(notification); Open at login: \(login)"
        if !s.updateResults.isEmpty { q6 += "; after update: " + s.updateResults.joined(separator: "; ") }
        if let answer = s.promptsAfterUpdateAnswer { q6 += "; prompts after update: \(answer)" }
        result.append(q6)

        var q7 = s.iopsGameControllerSnapshots > 0
            ? "✅ Q7 controllers in accessory power sources: \(s.iopsGameControllerSnapshots) snapshots"
            : "❓ Q7 no controller in accessory power sources yet"
        if let answer = s.controllerAnswer { q7 += "; changed on the controller during the test: \(answer)" }
        result.append(q7)
        return result
    }

    private static func render(_ event: RecordedEvent) -> String {
        if event.kind == "note" { return "\(format(event.time)) NOTE \(event.text ?? "")" }
        var lines = ["\(format(event.time)) SNAPSHOT \((event.triggers ?? []).joined(separator: ","))"]
        for record in event.records ?? [] {
            let properties = record.properties.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
            lines.append("  \(record.source) \(record.key): " + properties.joined(separator: "; "))
        }
        return lines.joined(separator: "\n")
    }

    private static func list(_ items: Set<String>) -> String {
        items.isEmpty ? "none" : items.sorted().joined(separator: ", ")
    }

    static func format(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}
