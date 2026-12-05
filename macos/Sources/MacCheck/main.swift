import AppKit
import Foundation

// MacCheck: the hardware-check recorder for testers (Phase 0 of the macOS plan). It is a diagnostic tool,
// never part of a release; its automations (Open at login at first launch, reminders, recording, reports,
// the Bluetooth and update tests) must not reach the product (see docs/TECHNICAL.md).

if CommandLine.arguments.contains("--self-test") {
    // Reads every source once and prints the redacted result; asks for nothing, stores nothing.
    exit(SelfTest.run())
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
