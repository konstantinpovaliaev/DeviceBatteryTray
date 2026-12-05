import AppKit

/// "Test an update" (only in the copy without the sandbox): replaces both copies with the version N+1
/// embedded in their bundles (same signing identity as N, different version), relaunches them, and lets
/// generation 2 record which permissions and data survived. MacCheck-only: the product has nothing like it.
@MainActor
enum UpdateTest {
    enum Failure: Error, CustomStringConvertible {
        case noEmbeddedUpdate(String)
        case siblingStillRunning
        case replaceFailed(String, String)
        case extractFailed(String)

        var description: String {
            switch self {
            case let .noEmbeddedUpdate(name): return "no embedded update in \(name)"
            case .siblingStillRunning: return "the other copy did not quit"
            case let .replaceFailed(name, error): return "replacing \(name) failed: \(error)"
            case let .extractFailed(name): return "extracting the update of \(name) failed"
            }
        }
    }

    /// Replaces the sibling (if installed) and this copy, then launches both and quits this process.
    static func run(log: @escaping (String) -> Void) {
        let ownURL = Bundle.main.bundleURL
        let siblingURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Variant.siblingBundleID)
        do {
            if let siblingURL {
                try quit(bundleID: Variant.siblingBundleID)
                try replace(siblingURL)
                log("replaced \(siblingURL.lastPathComponent)")
            } else {
                log("the other copy is not installed; only this copy is updated")
            }
            try replace(ownURL)
            log("replaced \(ownURL.lastPathComponent)")
        } catch {
            log("update test failed: \(error)")
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        let group = DispatchGroup()
        for url in [siblingURL, ownURL].compactMap({ $0 }) {
            group.enter()
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
                let message = error.map { "relaunching \(url.lastPathComponent) failed: \($0.localizedDescription)" }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { if let message { log(message) } }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { MainActor.assumeIsolated { NSApp.terminate(nil) } }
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
