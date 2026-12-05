// swift-tools-version:6.0
// The macOS version of DeviceBatteryTray (see docs/TECHNICAL.md). No dependencies, no binary targets and no
// plugins: Scripts/check-package.sh keeps it that way. On Linux only BatteryCore is declared, so that its
// tests run on Ubuntu too.
import PackageDescription

var products: [Product] = [
    .library(name: "BatteryCore", targets: ["BatteryCore"]),
]

var targets: [Target] = [
    // Swift standard library only: no Foundation, no Apple modules.
    .target(name: "BatteryCore"),
    .testTarget(name: "BatteryCoreTests", dependencies: ["BatteryCore"]),
]

#if os(macOS)
products += [
    .executable(name: "MacCheck", targets: ["MacCheck"]),
]

targets += [
    // Declares IOPSCopyPowerSourcesByType from Apple's private IOPowerSourcesPrivate.h.
    .target(
        name: "CIOKitPrivate",
        linkerSettings: [.linkedFramework("IOKit")]),
    // Read-only readers of the battery sources and their change notifications.
    .target(
        name: "MacSources",
        dependencies: ["BatteryCore", "CIOKitPrivate"],
        linkerSettings: [
            .linkedFramework("IOKit"),
            .linkedFramework("CoreAudio"),
            .linkedFramework("GameController"),
        ]),
    .testTarget(name: "MacSourcesTests", dependencies: ["BatteryCore", "MacSources"]),
    // Hardware-check tool for testers (Phase 0). Never part of a release.
    .executableTarget(
        name: "MacCheck",
        dependencies: ["BatteryCore", "MacSources"],
        swiftSettings: [.swiftLanguageMode(.v5)],
        linkerSettings: [
            .linkedFramework("AppKit"),
            .linkedFramework("CoreBluetooth"),
            .linkedFramework("ServiceManagement"),
            .linkedFramework("UserNotifications"),
        ]),
]
#endif

let package = Package(
    name: "DeviceBatteryTray",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
