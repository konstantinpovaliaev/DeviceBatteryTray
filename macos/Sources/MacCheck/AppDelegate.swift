import AppKit
import GameController
import MacSources
import ServiceManagement
import UserNotifications

/// The menu bar recorder. Testers install it and keep using their Mac; everything else is automatic.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    static let issueURL = URL(string:
        "https://github.com/konstantinpovaliaev/DeviceBatteryTray/issues/new?template=device-report.yml")!
    static let reportReadyAfter: TimeInterval = 24 * 60 * 60
    static let snapshotInterval: TimeInterval = 15 * 60
    static let controllerInterval: TimeInterval = 2 * 60
    static let settleDelay: TimeInterval = 2

    // Lazy: the salt is read at first use, after a stale salt of an earlier test may have been deleted.
    private lazy var redactor = Redactor()
    private let recorder = Recorder()
    private var stats = Stats()
    private var statusItem: NSStatusItem!
    private var changeNotifications: ChangeNotifications?
    private var timer: Timer?
    private var pendingTriggers: Set<String> = []
    private var snapshotScheduled = false
    private var bluetoothTest: BluetoothTest?
    private var bluetoothSuggested = false
    private var finished = false

    // Menu items whose title or state changes
    private let summaryItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let readyItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let controllerItem = NSMenuItem(
        title: "Test game controllers", action: #selector(AppDelegate.toggleControllers), keyEquivalent: "")
    private let controllerQuestionItem = NSMenuItem(
        title: "Did anything change on the controller (lights, vibration)?", action: nil, keyEquivalent: "")
    private let bluetoothItem = NSMenuItem(
        title: "Run Bluetooth test (10 seconds)", action: #selector(AppDelegate.runBluetoothTest), keyEquivalent: "")

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        let firstLaunch: Bool
        var earlierTest: String?
        if let saved = Stats.load(),
           saved.isFromEarlierTest(buildTag: Variant.buildTag, generation: Variant.generation) {
            earlierTest = "data of an earlier test deleted at first launch: build \(saved.buildTag ?? "unknown"), "
                + "\(saved.snapshots) snapshots since \(ISO8601DateFormatter().string(from: saved.firstLaunch))"
            deleteStoredData()
        }
        if let saved = Stats.load() {
            stats = saved
            firstLaunch = false
        } else {
            stats = Stats()
            firstLaunch = true
            if Variant.generation > 1 {
                stats.updateResults.append("\(Variant.name) generation \(Variant.generation): data of generation 1 "
                                           + "not found (settings or container lost)")
            }
        }
        if stats.buildTag == nil { stats.buildTag = Variant.buildTag }
        let updated = !stats.generationsSeen.contains(Variant.generation) && !stats.generationsSeen.isEmpty
        if !stats.generationsSeen.contains(Variant.generation) { stats.generationsSeen.append(Variant.generation) }
        stats.save()

        UNUserNotificationCenter.current().delegate = self
        registerNotificationCategories()
        buildStatusItem()
        if Variant.runsTranslocated { showTranslocationWarning() }

        if firstLaunch && Variant.generation == 1 {
            showWelcome()
            requestNotifications()
            registerLoginItem()
        } else if updated || (firstLaunch && Variant.generation > 1) {
            recordAfterUpdate()
        } else {
            refreshPermissionStatus()
        }

        if let earlierTest { recorder.note(earlierTest) }
        changeNotifications = ChangeNotifications { [weak self] trigger in
            self?.scheduleSnapshot(trigger.rawValue)
        }
        let started = changeNotifications?.start() ?? []
        recorder.note("\(Variant.name) \(Variant.version) started from \(Variant.location); listeners: "
                      + started.map(\.rawValue).joined(separator: ", "))
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(controllerChanged), name: .GCControllerDidConnect, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(controllerChanged), name: .GCControllerDidDisconnect, object: nil)
        restartTimer()
        scheduleSnapshot("launch")
    }

    func applicationWillTerminate(_ notification: Notification) {
        if !finished { stats.save() }
    }

    private func showWelcome() {
        let alert = NSAlert()
        alert.messageText = "\(Variant.name) records battery sources"
        alert.informativeText = """
            Thank you for testing. \(Variant.name) now starts at login and quietly records what macOS reports \
            about your headphones, keyboards, mice and controllers. Names and addresses are replaced by \
            random tags; nothing leaves your Mac unless you choose "Send report".

            Keep using your Mac as usual. After 24 hours you will be told that the report is ready. To stop at \
            any time, choose "Finish test" in the menu.
            """
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }

    /// Shown at every launch from a translocated copy: it records, but the update test cannot replace it.
    private func showTranslocationWarning() {
        let alert = NSAlert()
        alert.messageText = "Move \(Variant.name) to Applications"
        alert.informativeText = "macOS runs this copy from a temporary read-only location, because it was opened "
            + "where it was unpacked. It records anyway, but the update test cannot work. Quit both copies, drag "
            + "MacCheck and MacCheck Sandbox (each app, not only their folder) to Applications in Finder, and open "
            + "them from there. Nothing recorded so far is lost."
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }

    // MARK: Status item and menu

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "stethoscope", accessibilityDescription: Variant.name)
        statusItem.button?.toolTip = Variant.name

        let menu = NSMenu()
        menu.delegate = self
        summaryItem.isEnabled = false
        readyItem.isEnabled = false
        menu.addItem(summaryItem)
        menu.addItem(readyItem)
        menu.addItem(.separator())
        menu.addItem(item("Send report…", #selector(sendReport)))
        menu.addItem(.separator())
        menu.addItem(controllerItem)
        controllerItem.target = self
        let answers = NSMenu()
        for answer in ["Yes", "No", "Not sure"] {
            let answerItem = item(answer, #selector(answerController(_:)))
            answerItem.representedObject = answer
            answers.addItem(answerItem)
        }
        controllerQuestionItem.submenu = answers
        menu.addItem(controllerQuestionItem)
        if Variant.runsActiveTests {
            bluetoothItem.target = self
            menu.addItem(bluetoothItem)
            if Variant.embeddedUpdate(in: Bundle.main.bundleURL) != nil {
                menu.addItem(item("Test an update", #selector(testUpdate)))
            }
        }
        menu.addItem(.separator())
        menu.addItem(item("Finish test (turn off Open at login, delete the recording)", #selector(finishTest)))
        menu.addItem(item("Quit \(Variant.name)", #selector(quit)))
        statusItem.menu = menu
        updateMark()
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
        menuItem.target = self
        return menuItem
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let size = ByteCountFormatter.string(fromByteCount: Int64(recorder.sizeBytes), countStyle: .file)
        summaryItem.title = "Recording: \(stats.snapshots) snapshots, \(size)"
        let remaining = Self.reportReadyAfter - Date().timeIntervalSince(stats.firstLaunch)
        readyItem.title = remaining <= 0 ? "Report is ready: choose \"Send report…\""
            : "Report ready in about \(Int((remaining / 3600).rounded(.up))) h (you can send it earlier)"
        controllerItem.state = stats.controllerTestOn ? .on : .off
        controllerQuestionItem.isEnabled = stats.controllerTestOn
        controllerQuestionItem.submenu?.items.forEach {
            $0.state = ($0.representedObject as? String) == stats.controllerAnswer ? .on : .off
        }
        bluetoothItem.title = "Run Bluetooth test (10 seconds)" + (bluetoothSuggested ? " — suggested" : "")
    }

    /// A small mark on the icon when the report is ready or a test is suggested and notifications are off.
    private func updateMark() {
        let ready = Date().timeIntervalSince(stats.firstLaunch) >= Self.reportReadyAfter
        statusItem.button?.title = (ready || bluetoothSuggested) ? " •" : ""
    }

    // MARK: Snapshots

    private func scheduleSnapshot(_ trigger: String) {
        pendingTriggers.insert(trigger)
        guard !snapshotScheduled else { return }
        snapshotScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay) { [weak self] in
            MainActor.assumeIsolated { self?.takeSnapshot() }
        }
    }

    private func takeSnapshot() {
        let triggers = pendingTriggers.sorted()
        pendingTriggers = []
        snapshotScheduled = false
        let redacted = SourceReader.readAll(includeControllers: stats.controllerTestOn).map(redactor.redact)
        stats.add(redacted, appIsActive: NSApp.isActive)
        recorder.recordSnapshot(redacted, triggers: triggers)
        suggestBluetoothTestIfNeeded()
        remindIfReady()
        stats.save()
        updateMark()
    }

    private func restartTimer() {
        timer?.invalidate()
        let interval = stats.controllerTestOn ? Self.controllerInterval : Self.snapshotInterval
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleSnapshot("timer") }
        }
    }

    @objc private func didWake(_ notification: Notification) { scheduleSnapshot("wake") }

    @objc private func controllerChanged(_ notification: Notification) {
        if stats.controllerTestOn { scheduleSnapshot("controller") }
    }

    // MARK: Permissions and login item

    private func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] _, error in
            Task { @MainActor in
                if let error { self?.recorder.note("notification request error: \(error.localizedDescription)") }
                self?.refreshPermissionStatus()
            }
        }
    }

    private func registerLoginItem() {
        do {
            try SMAppService.mainApp.register()
        } catch {
            recorder.note("Open at login error: \(error.localizedDescription)")
        }
        stats.loginItemStatus = Self.name(of: SMAppService.mainApp.status)
        stats.save()
    }

    private func refreshPermissionStatus(then completion: (() -> Void)? = nil) {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let status = Self.name(of: settings.authorizationStatus)
            Task { @MainActor in
                guard let self else { return }
                self.stats.notificationStatus = status
                self.stats.loginItemStatus = Self.name(of: SMAppService.mainApp.status)
                self.stats.save()
                completion?()
            }
        }
    }

    /// Generation 2 after "Test an update": records what survived and asks about prompts once.
    private func recordAfterUpdate() {
        let readable = recorder.isReadable && !recorder.readEvents().isEmpty
        refreshPermissionStatus { [weak self] in
            guard let self else { return }
            let line = "\(Variant.name) generation \(Variant.generation): recording readable \(readable ? "yes" : "no")"
                + ", notifications \(self.stats.notificationStatus ?? "?")"
                + ", Open at login \(self.stats.loginItemStatus ?? "?")"
            self.stats.updateResults.append(line)
            self.recorder.note(line)
            let alert = NSAlert()
            alert.messageText = "\(Variant.name) was updated"
            alert.informativeText = "Did macOS show any prompt during the update (Open Anyway, notifications, "
                + "login items, access to data of other apps)?"
            for answer in ["Yes", "No", "Not sure"] { alert.addButton(withTitle: answer) }
            NSApp.activate()
            let answer: String
            switch alert.runModal() {
            case .alertFirstButtonReturn: answer = "yes"
            case .alertSecondButtonReturn: answer = "no"
            default: answer = "not sure"
            }
            self.stats.promptsAfterUpdateAnswer = answer
            self.recorder.note("prompts after update: \(answer)")
            self.stats.save()
        }
    }

    nonisolated private static func name(of status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "authorized"
        case .denied: return "denied"
        case .notDetermined: return "not determined"
        case .provisional: return "provisional"
        case .ephemeral: return "ephemeral"
        @unknown default: return "other"
        }
    }

    nonisolated private static func name(of status: SMAppService.Status) -> String {
        switch status {
        case .enabled: return "enabled"
        case .requiresApproval: return "requires approval"
        case .notRegistered: return "not registered"
        case .notFound: return "not found"
        @unknown default: return "other"
        }
    }

    // MARK: Notifications

    nonisolated private static let bluetoothCategory = "BLUETOOTH_TEST"
    nonisolated private static let runAction = "RUN"

    private func registerNotificationCategories() {
        let run = UNNotificationAction(identifier: Self.runAction, title: "Run the 10-second test")
        let category = UNNotificationCategory(identifier: Self.bluetoothCategory, actions: [run], intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    private func post(_ title: String, _ body: String, category: String? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let category { content.categoryIdentifier = category }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { [weak self] error in
            guard let error else { return }
            Task { @MainActor in self?.recorder.note("notification error: \(error.localizedDescription)") }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let isBluetooth = response.notification.request.content.categoryIdentifier == Self.bluetoothCategory
        let accepted = response.actionIdentifier == Self.runAction
            || response.actionIdentifier == UNNotificationDefaultActionIdentifier
        Task { @MainActor in
            if isBluetooth && accepted { self.runBluetoothTest() }
            completionHandler()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    private func remindIfReady() {
        guard !stats.reminderShown, Date().timeIntervalSince(stats.firstLaunch) >= Self.reportReadyAfter else { return }
        stats.reminderShown = true
        recorder.note("report ready reminder")
        post("\(Variant.name) report is ready",
             "Open the \(Variant.name) menu in the menu bar and choose \"Send report…\". Thank you!")
    }

    /// Suggests the Bluetooth test once, if connected AirPods/Beats had no level in two snapshots in a row.
    private func suggestBluetoothTestIfNeeded() {
        guard Variant.runsActiveTests, !stats.bluetoothTestAsked, stats.consecutiveAppleAudioWithoutIOPS >= 2 else {
            return
        }
        stats.bluetoothTestAsked = true
        bluetoothSuggested = true
        recorder.note("Bluetooth test suggested")
        post("\(Variant.name): one more test?",
             "macOS shows no level for your connected headphones. Allow Bluetooth for one 10-second listening test?",
             category: Self.bluetoothCategory)
    }

    // MARK: Menu actions

    @objc private func sendReport() {
        let report = Report.build(stats: stats, recorder: recorder)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        recorder.note("report copied")
        NSWorkspace.shared.open(Self.issueURL)
        let alert = NSAlert()
        alert.messageText = "The report is copied"
        alert.informativeText = "A new issue page opens in your browser. Paste the report into the field "
            + "\"\(Variant.name) report\" (Command-V). The report is not sent anywhere until you submit the page."
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }

    @objc private func toggleControllers() {
        stats.controllerTestOn.toggle()
        recorder.note("game controller test \(stats.controllerTestOn ? "on" : "off")")
        stats.save()
        restartTimer()
        scheduleSnapshot("controller-test")
    }

    @objc private func answerController(_ sender: NSMenuItem) {
        stats.controllerAnswer = sender.representedObject as? String
        recorder.note("controller changed during the test: \(stats.controllerAnswer ?? "?")")
        stats.save()
    }

    @objc private func runBluetoothTest() {
        guard Variant.runsActiveTests, bluetoothTest == nil else { return }
        bluetoothSuggested = false
        updateMark()
        let ownTags = Set((recorder.lastRecords ?? [])
            .filter { $0.source == SourceKind.accessoryPowerSource.rawValue }
            .compactMap { $0.properties["Name"] })
        let test = BluetoothTest(redactor: redactor, ownNameTags: ownTags)
        bluetoothTest = test
        recorder.note("Bluetooth test started")
        test.run { [weak self] result in
            guard let self else { return }
            self.stats.bluetoothTestResult = result
            self.recorder.note("Bluetooth test: \(result)")
            self.stats.save()
            self.bluetoothTest = nil
        }
    }

    @objc private func testUpdate() {
        let alert = NSAlert()
        alert.messageText = "Test an update?"
        alert.informativeText = "Both MacCheck copies quit, are replaced by a newer build that is inside them, and "
            + "start again. If macOS asks anything (Open Anyway, notifications), answer as you would for a real "
            + "update."
        alert.addButton(withTitle: "Test an update")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        stats.save()
        UpdateTest.run(log: { [weak self] line in
            guard let self else { return }
            self.stats.updateResults.append(line)
            self.recorder.note(line)
            self.stats.save()
        }, failed: { failure in
            let alert = NSAlert()
            alert.messageText = "The update test did not finish"
            alert.informativeText = failure.advice
            alert.addButton(withTitle: "OK")
            NSApp.activate()
            alert.runModal()
        })
    }

    @objc private func finishTest() {
        let alert = NSAlert()
        alert.messageText = "Finish the test?"
        alert.informativeText = "This turns off Open at login for \(Variant.name) and deletes its recording. "
            + "Send the report first if you have not yet."
        alert.addButton(withTitle: "Finish test")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        finished = true
        try? SMAppService.mainApp.unregister()
        changeNotifications?.stop()
        timer?.invalidate()
        deleteStoredData()
        let done = NSAlert()
        done.messageText = "Done"
        done.informativeText = "\(Variant.name) will quit now. You can move it to the Trash."
        done.runModal()
        NSApp.terminate(nil)
    }

    /// Deletes the recording, the counters and the salt: "Finish test", or data of an earlier test at launch.
    private func deleteStoredData() {
        recorder.delete()
        UserDefaults.standard.removeObject(forKey: Stats.defaultsKey)
        UserDefaults.standard.removeObject(forKey: Redactor.saltKey)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
