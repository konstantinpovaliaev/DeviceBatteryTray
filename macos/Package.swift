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
    // Fixtures: recordings of the hardware check, read by RecordedFixtureTests from the source folder.
    .testTarget(name: "BatteryCoreTests", dependencies: ["BatteryCore"], exclude: ["Fixtures"]),
]

#if os(macOS)
products += [
    .executable(name: "DeviceBatteryTray", targets: ["DeviceBatteryTray"]),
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
    // The app (beta): the menu bar item. Released; checked with Scripts/check-binary.sh --profile product.
    .executableTarget(
        name: "DeviceBatteryTray",
        dependencies: ["BatteryCore", "MacSources"],
        swiftSettings: [.swiftLanguageMode(.v5)],
        linkerSettings: [
            .linkedFramework("AppKit"),
            .linkedFramework("ServiceManagement"),
            .linkedFramework("UserNotifications"),
        ]),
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
