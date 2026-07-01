import AppKit

final class StatusBarController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: 18)
    private let monitor = MemoryMonitor()
    private let menu = NSMenu()

    private var timer: Timer?
    private var latestSnapshot: MemorySnapshot?
    private var pressureItem = NSMenuItem()
    private var usageItem = NSMenuItem()
    private var processHeaderItem = NSMenuItem()
    private var processItems: [NSMenuItem] = []
    private var launchAtLoginItem = NSMenuItem()
    private var activityMonitorItem = NSMenuItem()

    override init() {
        super.init()
        configureStatusItem()
        configureMenu()
        refresh()

        monitor.onPressureChange = { [weak self] _ in
            self?.refresh()
        }

        timer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    deinit {
        timer?.invalidate()
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else {
            return
        }

        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.toolTip = "Memory Pressure"
        statusItem.menu = menu
    }

    private func configureMenu() {
        menu.delegate = self

        pressureItem = NSMenuItem(title: "Memory Pressure: --", action: nil, keyEquivalent: "")
        usageItem = NSMenuItem(title: "Memory Used: --", action: nil, keyEquivalent: "")
        processHeaderItem = NSMenuItem(title: "Top Processes by Memory", action: nil, keyEquivalent: "")
        processItems = (0..<5).map { _ in
            NSMenuItem(title: "Loading...", action: nil, keyEquivalent: "")
        }
        launchAtLoginItem = NSMenuItem(
            title: "Open at Login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        activityMonitorItem = NSMenuItem(
            title: "Open Activity Monitor",
            action: #selector(openActivityMonitor),
            keyEquivalent: ""
        )

        launchAtLoginItem.target = self
        activityMonitorItem.target = self
        processHeaderItem.isEnabled = false
        processItems.forEach { $0.isEnabled = false }

        let quitItem = NSMenuItem(
            title: "Quit MemoryPressureBar",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self

        menu.addItem(pressureItem)
        menu.addItem(usageItem)
        menu.addItem(.separator())
        menu.addItem(processHeaderItem)
        processItems.forEach { menu.addItem($0) }
        menu.addItem(.separator())
        menu.addItem(activityMonitorItem)
        menu.addItem(launchAtLoginItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)
    }

    private func refresh() {
        let snapshot = monitor.currentSnapshot()
        latestSnapshot = snapshot

        statusItem.button?.image = StatusBarIconRenderer.makeImage(
            usedRatio: snapshot.usedRatio,
            pressure: snapshot.pressure
        )
        statusItem.button?.toolTip = "Memory \(snapshot.percentageDescription) used, \(snapshot.pressure.displayName) pressure"

        updateMenu()
    }

    private func updateMenu() {
        guard let snapshot = latestSnapshot else {
            return
        }

        pressureItem.title = "Memory Pressure: \(snapshot.pressure.displayName)"
        usageItem.title = "Memory Used: \(snapshot.usedDescription) / \(snapshot.totalDescription) (\(snapshot.percentageDescription))"
        updateProcessItems()

        if LaunchAtLoginController.requiresApproval {
            launchAtLoginItem.state = .mixed
            launchAtLoginItem.title = "Open at Login: Needs Approval"
        } else {
            launchAtLoginItem.state = LaunchAtLoginController.isEnabled ? .on : .off
            launchAtLoginItem.title = "Open at Login"
        }

        launchAtLoginItem.isEnabled = LaunchAtLoginController.isSupported
    }

    private func updateProcessItems() {
        let processes = monitor.topProcessMemoryUsage(limit: processItems.count)

        for (index, item) in processItems.enumerated() {
            guard index < processes.count else {
                item.title = index == 0 ? "No Process Data" : ""
                item.isHidden = index != 0
                item.toolTip = nil
                continue
            }

            let process = processes[index]
            item.title = "\(process.name) - \(process.sizeDescription) (\(process.percentageDescription))"
            item.toolTip = "PID \(process.pid)"
            item.isHidden = false
        }
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            try LaunchAtLoginController.setEnabled(!LaunchAtLoginController.isEnabled)
            updateMenu()
        } catch {
            showError(error)
        }
    }

    @objc private func openActivityMonitor() {
        let applicationURL = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true

        NSWorkspace.shared.openApplication(
            at: applicationURL,
            configuration: configuration,
            completionHandler: nil
        )
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Could Not Update Login Item"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}

extension StatusBarController: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        refresh()
    }
}
