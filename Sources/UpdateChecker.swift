import Cocoa

@MainActor
final class UpdateChecker {
    static let shared = UpdateChecker()

    private static let repoOwner = "alexandermasud"
    private static let repoName = "MusicKeyController"
    private static let latestReleaseURL = URL(
        string: "https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/latest"
    )!
    private static let checkInterval: TimeInterval = 7 * 24 * 60 * 60
    private static let lastCheckKey = "lastUpdateCheckDate"
    private static let dismissedVersionKey = "dismissedUpdateVersion"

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
                    if !userInitiated,
                       UserDefaults.standard.string(forKey: Self.dismissedVersionKey) == cleanLatest {
                        return
                    }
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

        let response = AlertPanel.show(
            title: L("alert.update.available.title"),
            body: bodyText,
            primaryButtonTitle: L("alert.update.download"),
            secondaryButtonTitle: L("alert.update.later")
        )

        if response == .alertFirstButtonReturn,
           let url = URL(string: release.html_url) {
            NSWorkspace.shared.open(url)
        } else if response == .alertSecondButtonReturn {
            UserDefaults.standard.set(cleanLatest, forKey: Self.dismissedVersionKey)
        }
    }

    private func showInfoAlert(title: String, body: String) {
        AlertPanel.show(
            title: title,
            body: body,
            primaryButtonTitle: L("alert.ok")
        )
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
