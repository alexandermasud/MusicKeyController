import Cocoa
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var permissionPollTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []

    private var enabledMenuItem: NSMenuItem!
    private var permissionMenuItem: NSMenuItem!
    private var speedMenuItems: [Double: NSMenuItem] = [:]
    private var accelerateMenuItem: NSMenuItem!
    private var launchMusicMenuItem: NSMenuItem!
    private var launchAtLoginMenuItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupWorkspaceObservers()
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
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()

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

    private func updateUIState() {
        let hasPermission = MediaKeyTap.hasAccessibilityPermission()
        let isEnabled = Settings.shared.isEnabled

        permissionMenuItem.isHidden = hasPermission
        enabledMenuItem.state = isEnabled ? .on : .off

        let currentSpeed = Settings.shared.seekSpeedSecondsPerSecond
        for (speed, item) in speedMenuItems {
            item.state = (abs(speed - currentSpeed) < 0.01) ? .on : .off
        }

        accelerateMenuItem.state = Settings.shared.accelerateSeek ? .on : .off
        launchMusicMenuItem.state = Settings.shared.launchMusicOnPlay ? .on : .off
        launchAtLoginMenuItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off

        if let button = statusItem.button {
            let symbolName = hasPermission ? "music.note" : "exclamationmark.triangle"
            let description = hasPermission ? "MusicKeyController" : L("a11y.permission_missing")
            let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: description)
            image?.isTemplate = true
            button.image = image
            button.appearsDisabled = hasPermission && !isEnabled
            button.toolTip = hasPermission
                ? (isEnabled ? L("tooltip.active") : L("tooltip.paused"))
                : L("tooltip.permission_missing")
        }
    }

    @objc private func toggleEnabled() {
        Settings.shared.isEnabled.toggle()
        if Settings.shared.isEnabled && MediaKeyTap.hasAccessibilityPermission() && !MediaKeyTap.shared.isRunning {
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
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = L("alert.login_item.title")
            alert.informativeText = L("alert.login_item.body", error.localizedDescription)
            alert.alertStyle = .informational
            alert.runModal()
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
