import Cocoa

MainActor.assumeIsolated {
    if let bundleID = Bundle.main.bundleIdentifier {
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        if running.contains(where: { $0.processIdentifier != currentPID }) {
            exit(0)
        }
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
