import Cocoa

@MainActor
final class UpdateChecker {
    static let shared = UpdateChecker()

    private static let repoOwner = "alexandermasud"
    private static let repoName = "MusicKeyController"
    private static let latestReleaseURL = URL(
        string: "https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/latest"
    )!
    private static let checkInterval: TimeInterval = 24 * 60 * 60
    private static let lastCheckKey = "lastUpdateCheckDate"

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
    }

    private var initialTimer: Timer?
    private var periodicTimer: Timer?
    private var isChecking = false

    private init() {}

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    func startPeriodicChecks() {
        initialTimer?.invalidate()
        periodicTimer?.invalidate()

        initialTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.checkIfDue()
            }
        }

        periodicTimer = Timer.scheduledTimer(withTimeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkIfDue()
            }
        }
    }

    private func checkIfDue() {
        if let lastCheck = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date,
           Date().timeIntervalSince(lastCheck) < Self.checkInterval {
            return
        }
        checkForUpdates(userInitiated: false)
    }

    func checkForUpdates(userInitiated: Bool) {
        guard !isChecking else { return }
        isChecking = true

        Task { @MainActor in
            defer { self.isChecking = false }

            do {
                var request = URLRequest(url: Self.latestReleaseURL)
                request.timeoutInterval = 15.0
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("MusicKeyController/\(self.currentVersion)", forHTTPHeaderField: "User-Agent")

                let (data, response) = try await URLSession.shared.data(for: request)
                UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)

                guard let httpResponse = response as? HTTPURLResponse else {
                    throw URLError(.badServerResponse)
                }

                if httpResponse.statusCode == 404 {
                    if userInitiated {
                        self.showInfoAlert(
                            title: L("alert.update.uptodate.title"),
                            body: L("alert.update.no_release.body")
                        )
                    }
                    return
                }

                guard (200...299).contains(httpResponse.statusCode) else {
                    throw NSError(
                        domain: "UpdateChecker",
                        code: httpResponse.statusCode,
                        userInfo: [NSLocalizedDescriptionKey: "HTTP \(httpResponse.statusCode)"]
                    )
                }

                let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
                let cleanLatest = Self.stripLeadingV(release.tag_name)

                if Self.isVersion(cleanLatest, newerThan: self.currentVersion) {
                    self.showUpdateAvailableAlert(release: release, cleanLatest: cleanLatest)
                } else if userInitiated {
                    self.showInfoAlert(
                        title: L("alert.update.uptodate.title"),
                        body: L("alert.update.uptodate.body", self.currentVersion)
                    )
                }
            } catch {
                if userInitiated {
                    self.showInfoAlert(
                        title: L("alert.update.error.title"),
                        body: L("alert.update.error.body", error.localizedDescription)
                    )
                }
            }
        }
    }

    private func showUpdateAvailableAlert(release: GitHubRelease, cleanLatest: String) {
        var bodyText = L("alert.update.available.body", cleanLatest, currentVersion)
        if let notes = release.body?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            let truncated = notes.count > 400 ? String(notes.prefix(400)) + "…" : notes
            bodyText += "\n\n\(truncated)"
        }

        let response = presentDialog(
            title: L("alert.update.available.title"),
            body: bodyText,
            primaryButtonTitle: L("alert.update.download"),
            secondaryButtonTitle: L("alert.update.later")
        )

        if response == .alertFirstButtonReturn,
           let url = URL(string: release.html_url) {
            NSWorkspace.shared.open(url)
        }
    }

    private func showInfoAlert(title: String, body: String) {
        _ = presentDialog(
            title: title,
            body: body,
            primaryButtonTitle: L("alert.ok"),
            secondaryButtonTitle: nil
        )
    }

    @MainActor
    private final class ModalDialogController: NSObject, NSWindowDelegate {
        @objc func primaryAction() {
            NSApp.stopModal(withCode: .alertFirstButtonReturn)
        }

        @objc func secondaryAction() {
            NSApp.stopModal(withCode: .alertSecondButtonReturn)
        }

        func windowWillClose(_ notification: Notification) {
            if NSApp.modalWindow === notification.object as? NSWindow {
                NSApp.stopModal(withCode: .cancel)
            }
        }
    }

    private func presentDialog(
        title: String,
        body: String,
        primaryButtonTitle: String,
        secondaryButtonTitle: String?
    ) -> NSApplication.ModalResponse {
        let controller = ModalDialogController()

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 220),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = ""
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = false
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.delegate = controller

        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = NSApp.applicationIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown

        let titleLabel = NSTextField(wrappingLabelWithString: title)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .boldSystemFont(ofSize: 14)
        titleLabel.alignment = .center
        titleLabel.maximumNumberOfLines = 0

        let bodyLabel = NSTextField(wrappingLabelWithString: body)
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false
        bodyLabel.font = .systemFont(ofSize: 12)
        bodyLabel.textColor = .secondaryLabelColor
        bodyLabel.alignment = .center
        bodyLabel.maximumNumberOfLines = 0

        let primaryButton = NSButton(
            title: primaryButtonTitle,
            target: controller,
            action: #selector(ModalDialogController.primaryAction)
        )
        primaryButton.bezelStyle = .rounded
        primaryButton.controlSize = .large
        primaryButton.keyEquivalent = "\r"

        var arrangedButtons: [NSView] = []
        if let secondaryButtonTitle {
            let secondaryButton = NSButton(
                title: secondaryButtonTitle,
                target: controller,
                action: #selector(ModalDialogController.secondaryAction)
            )
            secondaryButton.bezelStyle = .rounded
            secondaryButton.controlSize = .large
            secondaryButton.keyEquivalent = "\u{1b}"
            arrangedButtons.append(secondaryButton)
        }
        arrangedButtons.append(primaryButton)

        let buttonStack = NSStackView(views: arrangedButtons)
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        buttonStack.orientation = .horizontal
        buttonStack.spacing = 10
        buttonStack.distribution = .fillEqually

        container.addSubview(iconView)
        container.addSubview(titleLabel)
        container.addSubview(bodyLabel)
        container.addSubview(buttonStack)

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 320),

            iconView.topAnchor.constraint(equalTo: container.topAnchor, constant: 18),
            iconView.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 64),
            iconView.heightAnchor.constraint(equalToConstant: 64),

            titleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 14),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 24),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -24),
            titleLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            bodyLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            bodyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 24),
            bodyLabel.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -24),
            bodyLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            buttonStack.topAnchor.constraint(equalTo: bodyLabel.bottomAnchor, constant: 18),
            buttonStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            buttonStack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            buttonStack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20)
        ])

        panel.contentView = container
        panel.layoutIfNeeded()
        panel.center()
        NSApp.activate(ignoringOtherApps: true)

        let response = withExtendedLifetime(controller) {
            NSApp.runModal(for: panel)
        }
        panel.orderOut(nil)
        return response
    }

    private static func stripLeadingV(_ version: String) -> String {
        if version.hasPrefix("v") || version.hasPrefix("V") {
            return String(version.dropFirst())
        }
        return version
    }

    private static func parseVersionComponents(_ version: String) -> [Int] {
        stripLeadingV(version)
            .split(separator: ".")
            .map { part in
                let digits = part.prefix(while: \.isNumber)
                return Int(digits) ?? 0
            }
    }

    private static func isVersion(_ latest: String, newerThan current: String) -> Bool {
        let lhs = parseVersionComponents(latest)
        let rhs = parseVersionComponents(current)
        let count = max(lhs.count, rhs.count)

        for i in 0..<count {
            let l = i < lhs.count ? lhs[i] : 0
            let r = i < rhs.count ? rhs[i] : 0
            if l != r {
                return l > r
            }
        }
        return false
    }
}
