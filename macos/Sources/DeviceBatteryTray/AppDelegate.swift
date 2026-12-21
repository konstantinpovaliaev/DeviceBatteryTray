import AppKit
import BatteryCore
import MacSources
import ServiceManagement
@preconcurrency import UserNotifications

/// The menu bar item and its menu. Everything is opt-in: Open at login only from the menu, notification
/// permission only when the first low-battery warning is due.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// How long to wait after a change notification before reading, so that macOS settles first.
    static let settleDelay: TimeInterval = 2
    static let warningsKey = "LowBatteryWarnings"

    private let reader = DeviceReader()
    private let thresholds = BatteryThresholds()
    private var notifier = LowBatteryNotifier()
    private var devices: [BatteryDevice] = []
    private var lastRead: Date?
    private var statusItem: NSStatusItem!
    private var changeNotifications: ChangeNotifications?
    private var pollTimer: Timer?
    private var expiryTimer: Timer?
    private var refreshScheduled = false

    private var warningsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.warningsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.warningsKey) }
    }

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        changeNotifications = ChangeNotifications { [weak self] _ in self?.scheduleRefresh() }
        changeNotifications?.start()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        pollTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(PollInterval.defaultMinutes * 60),
                                         repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        changeNotifications?.stop()
    }

    @objc private func didWake(_ notification: Notification) { scheduleRefresh() }

    // MARK: Reading

    private func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay) { [weak self] in
            MainActor.assumeIsolated {
                self?.refreshScheduled = false
                self?.refresh()
            }
        }
    }

    private func refresh() {
        devices = reader.read()
        lastRead = Date()
        if let button = statusItem.button {
            StatusIcon.apply(to: button, devices: devices, thresholds: thresholds)
        }
        warnIfLow()
        scheduleExpiryRefresh()
    }

    /// Reads again when a part kept from an earlier read expires, so that a device that is gone disappears.
    private func scheduleExpiryRefresh() {
        expiryTimer?.invalidate()
        expiryTimer = nil
        guard let expiry = reader.nextChange else { return }
        let delay = max(expiry.timeIntervalSinceNow + 1, 1)
        expiryTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    // MARK: Low-battery warning

    private func warnIfLow() {
        // While warnings are off, nothing is marked as warned: a device that is already low is warned as soon
        // as they are turned on again.
        guard warningsEnabled, Bundle.main.bundleIdentifier != nil else { return }
        let readings = devices.map { DeviceReading(key: $0.key, percent: $0.percent) }
        let due = notifier.check(readings, lowPercent: thresholds.low)
        guard !due.isEmpty else { return }
        let warned = devices.filter { due.contains($0.key) }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            for device in warned {
                let content = UNMutableNotificationContent()
                content.title = "\(device.name): battery low"
                content.body = "\(DeviceText.percent(device.percent)) left. Charge it soon."
                content.sound = .default
                center.add(UNNotificationRequest(identifier: "low-" + device.key, content: content, trigger: nil))
            }
        }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
        menu.removeAllItems()
        if devices.isEmpty {
            menu.addItem(info("No devices with a battery level"))
            menu.addItem(info("Connect AirPods or a Magic Keyboard, Mouse or Trackpad"))
        }
        for device in devices {
            let item = NSMenuItem(title: DeviceText.title(of: device), action: nil, keyEquivalent: "")
            item.isEnabled = true
            if let tint = StatusIcon.tint(for: thresholds.level(of: device.percent)) {
                item.attributedTitle = NSAttributedString(
                    string: item.title, attributes: [.foregroundColor: tint, .font: NSFont.menuFont(ofSize: 0)])
            }
            menu.addItem(item)
            let details = DeviceText.details(of: device)
            if !details.isEmpty {
                let detailItem = info(details)
                detailItem.indentationLevel = 1
                menu.addItem(detailItem)
            }
        }
        if let lastRead {
            let time = DateFormatter.localizedString(from: lastRead, dateStyle: .none, timeStyle: .short)
            menu.addItem(info("Updated \(time)"))
        }
        menu.addItem(.separator())
        menu.addItem(action("Refresh", #selector(refreshFromMenu), key: "r"))
        let warnings = action("Warn When Battery Is Low (\(thresholds.low)%)", #selector(toggleWarnings))
        warnings.state = warningsEnabled ? .on : .off
        menu.addItem(warnings)
        addLoginItem(to: menu)
        menu.addItem(.separator())
        menu.addItem(info("DeviceBatteryTray \(Self.version) (beta)"))
        menu.addItem(action("Quit DeviceBatteryTray", #selector(quit), key: "q"))
    }

    private func addLoginItem(to menu: NSMenu) {
        if Bundle.main.bundlePath.contains("/AppTranslocation/") {
            menu.addItem(info("Move the app to Applications to open it at login"))
            return
        }
        let item = action("Open at Login", #selector(toggleLogin))
        switch SMAppService.mainApp.status {
        case .enabled: item.state = .on
        case .requiresApproval:
            item.state = .mixed
            item.title = "Open at Login (allow it in System Settings)"
        default: item.state = .off
        }
        menu.addItem(item)
    }

    private func info(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func action(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        item.isEnabled = true
        return item
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "?"
        let tag = info["DeviceBatteryTrayBuildTag"] as? String ?? "local"
        return "\(short), build \(tag)"
    }

    // MARK: Actions

    @objc private func refreshFromMenu() { refresh() }

    @objc private func toggleWarnings() {
        warningsEnabled.toggle()
        if warningsEnabled { warnIfLow() } else { notifier = LowBatteryNotifier() }
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Open at Login could not be changed"
            alert.informativeText = error.localizedDescription
            NSApp.activate()
            alert.runModal()
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
