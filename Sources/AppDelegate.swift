import Cocoa
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var permissionPollTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var defaultCenterObservers: [NSObjectProtocol] = []

    private var enabledMenuItem: NSMenuItem!
    private var permissionMenuItem: NSMenuItem!
    private var automationPermissionMenuItem: NSMenuItem!
    private var speedMenuItems: [Double: NSMenuItem] = [:]
    private var accelerateMenuItem: NSMenuItem!
    private var launchMusicMenuItem: NSMenuItem!
    private var launchAtLoginMenuItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupWorkspaceObservers()
        setupAutomationObserver()
        startTapOrPromptForPermission()
        UpdateChecker.shared.startPeriodicChecks()
        updateUIState()
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionPollTimer?.invalidate()
        permissionPollTimer = nil
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        for observer in defaultCenterObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        defaultCenterObservers.removeAll()
        MediaKeyTap.shared.stop()
    }

    private func setupWorkspaceObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        let wakeNames: [Notification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification
        ]
        for name in wakeNames {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    MediaKeyTap.shared.ensureTapEnabled()
                    self?.updateUIState()
                }
            }
            workspaceObservers.append(token)
        }

        let sleepToken = nc.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { _ in
            MediaKeyTap.shared.cancelActiveHold()
        }
        workspaceObservers.append(sleepToken)
    }

    private func setupAutomationObserver() {
        let token = NotificationCenter.default.addObserver(
            forName: MusicController.automationStatusChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateUIState()
            }
        }
        defaultCenterObservers.append(token)
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self

        enabledMenuItem = NSMenuItem(
            title: L("menu.active"),
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        enabledMenuItem.target = self
        menu.addItem(enabledMenuItem)

        permissionMenuItem = NSMenuItem(
            title: L("menu.permission_missing"),
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        permissionMenuItem.target = self
        menu.addItem(permissionMenuItem)

        automationPermissionMenuItem = NSMenuItem(
            title: L("menu.automation_missing"),
            action: #selector(openAutomationSettings),
            keyEquivalent: ""
        )
        automationPermissionMenuItem.target = self
        menu.addItem(automationPermissionMenuItem)

        menu.addItem(.separator())

        let speedSubmenu = NSMenu()
        for preset in Settings.speedPresets {
            let item = NSMenuItem(
                title: L(preset.labelKey),
                action: #selector(selectSeekSpeed(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = preset.speed
            speedMenuItems[preset.speed] = item
            speedSubmenu.addItem(item)
        }
        let speedRootItem = NSMenuItem(title: L("menu.seek_speed"), action: nil, keyEquivalent: "")
        speedRootItem.submenu = speedSubmenu
        menu.addItem(speedRootItem)

        accelerateMenuItem = NSMenuItem(
            title: L("menu.accelerate"),
            action: #selector(toggleAccelerateSeek),
            keyEquivalent: ""
        )
        accelerateMenuItem.target = self
        menu.addItem(accelerateMenuItem)

        launchMusicMenuItem = NSMenuItem(
            title: L("menu.launch_music"),
            action: #selector(toggleLaunchMusic),
            keyEquivalent: ""
        )
        launchMusicMenuItem.target = self
        menu.addItem(launchMusicMenuItem)

        launchAtLoginMenuItem = NSMenuItem(
            title: L("menu.launch_at_login"),
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchAtLoginMenuItem.target = self
        menu.addItem(launchAtLoginMenuItem)

        menu.addItem(.separator())

        let updateItem = NSMenuItem(
            title: L("menu.check_updates"),
            action: #selector(checkForUpdates),
            keyEquivalent: ""
        )
        updateItem.target = self
        menu.addItem(updateItem)

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let versionItem = NSMenuItem(title: L("menu.version", version), action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)

        let quitItem = NSMenuItem(
            title: L("menu.quit"),
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func startTapOrPromptForPermission() {
        if MediaKeyTap.hasAccessibilityPermission() {
            MediaKeyTap.shared.start()
        } else {
            MediaKeyTap.requestAccessibilityPermission()
            startPermissionPolling()
        }
    }

    private func startPermissionPolling() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if MediaKeyTap.hasAccessibilityPermission() {
                    MediaKeyTap.shared.start()
                    self.permissionPollTimer?.invalidate()
                    self.permissionPollTimer = nil
                    self.updateUIState()
                }
            }
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        if MediaKeyTap.hasAccessibilityPermission() {
            if Settings.shared.isEnabled && !MediaKeyTap.shared.isRunning {
                MediaKeyTap.shared.start()
            }
        } else if permissionPollTimer == nil {
            startPermissionPolling()
        }
        updateUIState()
    }

    private func updateUIState() {
        let hasPermission = MediaKeyTap.hasAccessibilityPermission()
        let isAutomationDenied = MusicController.shared.isAutomationDenied
        let isEnabled = Settings.shared.isEnabled

        permissionMenuItem.isHidden = hasPermission
        automationPermissionMenuItem.isHidden = !isAutomationDenied
        enabledMenuItem.state = isEnabled ? .on : .off

        let currentSpeed = Settings.shared.seekSpeedSecondsPerSecond
        for (speed, item) in speedMenuItems {
            item.state = (abs(speed - currentSpeed) < 0.01) ? .on : .off
        }

        accelerateMenuItem.state = Settings.shared.accelerateSeek ? .on : .off
        launchMusicMenuItem.state = Settings.shared.launchMusicOnPlay ? .on : .off
        launchAtLoginMenuItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off

        if let button = statusItem.button {
            let hasIssue = !hasPermission || isAutomationDenied
            let symbolName = hasIssue ? "exclamationmark.triangle" : "music.note"
            let description: String
            if !hasPermission {
                description = L("a11y.permission_missing")
            } else if isAutomationDenied {
                description = L("tooltip.automation_missing")
            } else {
                description = "MusicKeyController"
            }

            let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: description)
            image?.isTemplate = true
            button.image = image
            button.appearsDisabled = !hasIssue && !isEnabled

            if !hasPermission {
                button.toolTip = L("tooltip.permission_missing")
            } else if isAutomationDenied {
                button.toolTip = L("tooltip.automation_missing")
            } else {
                button.toolTip = isEnabled ? L("tooltip.active") : L("tooltip.paused")
            }
        }
    }

    @objc private func toggleEnabled() {
        Settings.shared.isEnabled.toggle()
        if !Settings.shared.isEnabled {
            MediaKeyTap.shared.cancelActiveHold()
        } else if MediaKeyTap.hasAccessibilityPermission() && !MediaKeyTap.shared.isRunning {
            MediaKeyTap.shared.start()
        }
        updateUIState()
    }

    @objc private func openAccessibilitySettings() {
        MediaKeyTap.requestAccessibilityPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        startPermissionPolling()
    }

    @objc private func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func selectSeekSpeed(_ sender: NSMenuItem) {
        guard let speed = sender.representedObject as? Double else { return }
        Settings.shared.seekSpeedSecondsPerSecond = speed
        updateUIState()
    }

    @objc private func toggleAccelerateSeek() {
        Settings.shared.accelerateSeek.toggle()
        updateUIState()
    }

    @objc private func toggleLaunchMusic() {
        Settings.shared.launchMusicOnPlay.toggle()
        updateUIState()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            AlertPanel.show(
                title: L("alert.login_item.title"),
                body: L("alert.login_item.body", error.localizedDescription),
                primaryButtonTitle: L("alert.ok")
            )
        }
        updateUIState()
    }

    @objc private func checkForUpdates() {
        UpdateChecker.shared.checkForUpdates(userInitiated: true)
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}
