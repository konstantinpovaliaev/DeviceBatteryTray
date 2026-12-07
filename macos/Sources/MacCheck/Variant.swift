import Foundation

/// Which copy of MacCheck is running. Both copies are built from the same code; build-app.sh sets the bundle
/// id, the generation and the entitlements.
enum Variant {
    static let normalBundleID = "io.github.konstantinpovaliaev.DeviceBatteryTray.MacCheck"
    static let sandboxBundleID = "io.github.konstantinpovaliaev.DeviceBatteryTray.MacCheckSandbox"

    static var bundleID: String { Bundle.main.bundleIdentifier ?? "MacCheck (not bundled)" }

    /// True inside the App Sandbox (the sandboxed copy).
    static var isSandboxed: Bool {
        ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    }

    /// The display name: "MacCheck" or "MacCheck Sandbox".
    static var name: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? "MacCheck"
    }

    static var version: String {
        let short = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "?"
        let build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "?"
        return "\(short) (\(build))"
    }

    /// 1 for the downloaded copy, 2 for the copy embedded for the update test.
    static var generation: Int {
        Int((Bundle.main.object(forInfoDictionaryKey: "MacCheckGeneration") as? String) ?? "") ?? 1
    }

    /// The build tag or commit that CI wrote into Info.plist.
    static var buildTag: String {
        (Bundle.main.object(forInfoDictionaryKey: "DeviceBatteryTrayBuildTag") as? String) ?? "local"
    }

    /// True if macOS runs the app from a temporary read-only copy (App Translocation). This happens when a
    /// downloaded app is opened where it was unpacked instead of being moved to Applications in Finder.
    static func isTranslocated(_ appURL: URL) -> Bool { appURL.path.contains("/AppTranslocation/") }

    static var runsTranslocated: Bool { isTranslocated(Bundle.main.bundleURL) }

    /// Where this copy runs from, for the recording.
    static var location: String {
        if runsTranslocated { return "translocated (read-only)" }
        return Bundle.main.bundleURL.path.hasPrefix("/Applications/") ? "Applications" : "other folder"
    }

    /// Only the copy without the sandbox runs the Bluetooth and update tests.
    static var runsActiveTests: Bool { !isSandboxed && Bundle.main.bundleIdentifier == normalBundleID }

    /// The other copy's bundle id.
    static var siblingBundleID: String { isSandboxed ? normalBundleID : sandboxBundleID }

    /// The N+1 copy embedded in an app bundle for the update test: a zip made by `ditto -c -k --keepParent`,
    /// so that macOS neither registers nor verifies it as nested code of the outer app.
    static func embeddedUpdate(in appURL: URL) -> URL? {
        let archive = appURL.appendingPathComponent("Contents/Resources/Update.zip")
        return FileManager.default.fileExists(atPath: archive.path) ? archive : nil
    }

    static var macOSVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    /// "arm64" or "x86_64" for this process, plus whether it runs translated by Rosetta.
    static var architecture: String {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif
        var translated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let isTranslated = sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0 && translated == 1
        return isTranslated ? "\(arch) (Rosetta)" : arch
    }

    /// The Mac model identifier, for example "Mac14,2".
    static var model: String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "?" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return "?" }
        return String(cString: buffer)
    }
}
