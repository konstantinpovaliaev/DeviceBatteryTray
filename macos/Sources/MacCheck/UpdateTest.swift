import AppKit

/// "Test an update" (only in the copy without the sandbox): replaces both copies with the version N+1
/// embedded in their bundles (same signing identity as N, different version), relaunches them, and lets
/// generation 2 record which permissions and data survived. MacCheck-only: the product has nothing like it.
@MainActor
enum UpdateTest {
    enum Failure: Error, CustomStringConvertible {
        case translocated(String)
        case notWritable(String)
        case noEmbeddedUpdate(String)
        case siblingStillRunning
        case replaceFailed(String, String)
        case extractFailed(String)

        var description: String {
            switch self {
            case let .translocated(name): return "\(name) runs from a read-only App Translocation copy"
            case let .notWritable(name): return "the folder of \(name) is not writable"
            case let .noEmbeddedUpdate(name): return "no embedded update in \(name)"
            case .siblingStillRunning: return "the other copy did not quit"
            case let .replaceFailed(name, error): return "replacing \(name) failed: \(error)"
            case let .extractFailed(name): return "extracting the update of \(name) failed"
            }
        }

        /// What the tester can do about it.
        var advice: String {
            switch self {
            case .translocated, .notWritable:
                return "Nothing was changed. Quit both copies, drag MacCheck and MacCheck Sandbox (each app, not "
                    + "only their folder) to Applications in Finder, open them from there and run the test again. "
                    + "The recording is kept."
            case .noEmbeddedUpdate:
                return "Nothing was changed: this copy has already been updated, or it is not the complete build."
            case .siblingStillRunning:
                return "Nothing was changed: MacCheck Sandbox did not quit. Try again."
            case .replaceFailed, .extractFailed:
                return "The test stopped. Both copies keep recording, and the report includes this error."
            }
        }
    }

    /// Replaces the sibling (if installed) and this copy, then launches both and quits this process. Nothing is
    /// changed unless both copies can be replaced; after a failure the other copy is started again, so that it
    /// keeps recording.
    static func run(log: @escaping (String) -> Void, failed: @escaping (Failure) -> Void) {
        let ownURL = Bundle.main.bundleURL
        let siblingURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Variant.siblingBundleID)
        if siblingURL == nil { log("the other copy is not installed; only this copy is updated") }
        for url in [siblingURL, ownURL].compactMap({ $0 }) {
            if let problem = check(url) {
                log("update test not started: \(problem)")
                failed(problem)
                return
            }
        }

        do {
            if let siblingURL {
                try quit(bundleID: Variant.siblingBundleID)
                try replace(siblingURL)
                log("replaced \(siblingURL.lastPathComponent)")
            }
            try replace(ownURL)
            log("replaced \(ownURL.lastPathComponent)")
        } catch {
            let failure = error as? Failure ?? .replaceFailed(ownURL.lastPathComponent, "\(error)")
            log("update test failed: \(failure)")
            if let siblingURL, !isRunning(Variant.siblingBundleID) {
                launch([siblingURL], log: log) {}
            }
            failed(failure)
            return
        }

        launch([siblingURL, ownURL].compactMap { $0 }, log: log) { NSApp.terminate(nil) }
    }

    /// Checks, without changing anything, that the copy at `appURL` can be replaced.
    private static func check(_ appURL: URL) -> Failure? {
        let name = appURL.lastPathComponent
        if Variant.isTranslocated(appURL) { return .translocated(name) }
        if Variant.embeddedUpdate(in: appURL) == nil { return .noEmbeddedUpdate(name) }
        if !FileManager.default.isWritableFile(atPath: appURL.deletingLastPathComponent().path) {
            return .notWritable(name)
        }
        return nil
    }

    private static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// Opens each app as a new instance, then calls `done` on the main queue.
    private static func launch(_ urls: [URL], log: @escaping (String) -> Void, done: @escaping () -> Void) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        let group = DispatchGroup()
        for url in urls {
            group.enter()
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
                let message = error.map { "relaunching \(url.lastPathComponent) failed: \($0.localizedDescription)" }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { if let message { log(message) } }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { MainActor.assumeIsolated { done() } }
    }

    private static func quit(bundleID: String) throws {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        running.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(5)
        while running.contains(where: { !$0.isTerminated }) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        if running.contains(where: { !$0.isTerminated }) { throw Failure.siblingStillRunning }
    }

    /// Extracts the embedded N+1 next to the app (same volume), then swaps it in with `replaceItemAt`.
    private static func replace(_ appURL: URL) throws {
        guard let update = Variant.embeddedUpdate(in: appURL) else {
            throw Failure.noEmbeddedUpdate(appURL.lastPathComponent)
        }
        let fileManager = FileManager.default
        let staging: URL
        do {
            staging = try fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                          appropriateFor: appURL, create: true)
        } catch {
            throw Failure.replaceFailed(appURL.lastPathComponent, error.localizedDescription)
        }
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", update.path, staging.path]
        do {
            try ditto.run()
            ditto.waitUntilExit()
        } catch {
            throw Failure.extractFailed(appURL.lastPathComponent)
        }
        let copy = staging.appendingPathComponent(appURL.lastPathComponent)
        guard ditto.terminationStatus == 0, fileManager.fileExists(atPath: copy.path) else {
            throw Failure.extractFailed(appURL.lastPathComponent)
        }
        do {
            _ = try fileManager.replaceItemAt(appURL, withItemAt: copy)
            try? fileManager.removeItem(at: staging)
        } catch {
            throw Failure.replaceFailed(appURL.lastPathComponent, error.localizedDescription)
        }
    }
}
