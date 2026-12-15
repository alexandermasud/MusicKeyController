import Foundation

/// Controls Apple Music (`Music.app`) via AppleScript on a dedicated serial background queue.
final class MusicController: @unchecked Sendable {
    static let shared = MusicController()
    static let automationStatusChangedNotification = Notification.Name("MusicControllerAutomationStatusChanged")

    private let queue = DispatchQueue(label: "io.github.alexandermasud.MusicKeyController.applescript", qos: .userInteractive)
    private let seekLock = NSLock()
    private let statusLock = NSLock()
    private var isSeekInFlight = false
    private var _isAutomationDenied = false

    private init() {}

    var isAutomationDenied: Bool {
        statusLock.lock()
        defer { statusLock.unlock() }
        return _isAutomationDenied
    }

    func playPause(launchIfClosed: Bool) {
        let source: String
        if launchIfClosed {
            source = """
            tell application "Music" to playpause
            """
        } else {
            source = """
            if application "Music" is running then
                tell application "Music" to playpause
            end if
            """
        }
        runScript(source)
    }

    func nextTrack() {
        let source = """
        if application "Music" is running then
            tell application "Music" to next track
        end if
        """
        runScript(source)
    }

    func backTrack() {
        let source = """
        if application "Music" is running then
            tell application "Music" to back track
        end if
        """
        runScript(source)
    }

    func seek(by delta: Double) {
        seekLock.lock()
        if isSeekInFlight {
            seekLock.unlock()
            return
        }
        isSeekInFlight = true
        seekLock.unlock()

        // Always format with POSIX dot decimal separator regardless of system locale.
        let deltaStr = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), delta)
        let source = """
        if application "Music" is running then
            tell application "Music"
                if player state is playing or player state is paused then
                    try
                        set curPos to player position
                        set trackDur to duration of current track
                        set newPos to curPos + (\(deltaStr))
                        if newPos < 0 then set newPos to 0
                        if trackDur > 0.5 and newPos > (trackDur - 0.5) then
                            set newPos to trackDur - 0.5
                        end if
                        set player position to newPos
                    end try
                end if
            end tell
        end if
        """

        queue.async { [weak self] in
            defer {
                if let self {
                    self.seekLock.lock()
                    self.isSeekInFlight = false
                    self.seekLock.unlock()
                }
            }
            self?.executeSync(source)
        }
    }

    private func runScript(_ source: String) {
        queue.async { [weak self] in
            self?.executeSync(source)
        }
    }

    private func executeSync(_ source: String) {
        var errorInfo: NSDictionary?
        if let script = NSAppleScript(source: source) {
            script.executeAndReturnError(&errorInfo)
            if let errorInfo {
                let errorNumber = (errorInfo[NSAppleScript.errorNumber] as? NSNumber)?.intValue
                if errorNumber == -1743 {
                    setAutomationDenied(true)
                }
            } else {
                setAutomationDenied(false)
            }
        }
    }

    private func setAutomationDenied(_ denied: Bool) {
        statusLock.lock()
        let changed = (_isAutomationDenied != denied)
        _isAutomationDenied = denied
        statusLock.unlock()

        if changed {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Self.automationStatusChangedNotification, object: nil)
            }
        }
    }
}
