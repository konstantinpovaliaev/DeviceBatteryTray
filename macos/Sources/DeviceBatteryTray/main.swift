import AppKit
import Foundation

// DeviceBatteryTray for macOS (beta): battery levels of wireless accessories in the menu bar. Read-only:
// it reads the accessory power sources and the IORegistry, writes nothing but its own settings, has no
// network access and never sends anything to a device. Scripts/check-binary.sh --profile product checks this
// on the built binary.

MainActor.assumeIsolated {
    if CommandLine.arguments.contains("--self-test") {
        // Reads every source once and prints the device list; asks for nothing, stores nothing.
        exit(SelfTest.run())
    }

    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
    application.run()
}
