import Foundation

/// Controls Apple Music (`Music.app`) or Spotify (`Spotify.app`) via AppleScript
/// on a dedicated serial background queue.
final class MusicController: @unchecked Sendable {
    static let shared = MusicController()
    static let automationStatusChangedNotification = Notification.Name("MusicControllerAutomationStatusChanged")

    private let queue = DispatchQueue(label: "io.github.alexandermasud.MusicKeyController.applescript", qos: .userInteractive)
    private let seekLock = NSLock()
    private let statusLock = NSLock()
    private var isSeekInFlight = false
    private var deniedPlayers: Set<TargetPlayer> = []

    private init() {}

    var isAutomationDenied: Bool {
        let player = Settings.shared.targetPlayer
        statusLock.lock()
        defer { statusLock.unlock() }
        return deniedPlayers.contains(player)
    }

    func playPause(launchIfClosed: Bool) {
        let player = Settings.shared.targetPlayer
        let appName = player.appleScriptAppName
        let source: String
        if launchIfClosed {
            source = """
            tell application "\(appName)" to playpause
            """
        } else {
            source = """
            if application "\(appName)" is running then
                tell application "\(appName)" to playpause
            end if
            """
        }
        runScript(source, for: player)
    }

    func nextTrack() {
        let player = Settings.shared.targetPlayer
        let appName = player.appleScriptAppName
        let source = """
        if application "\(appName)" is running then
            tell application "\(appName)" to next track
        end if
        """
        runScript(source, for: player)
    }

    func backTrack() {
        let player = Settings.shared.targetPlayer
        let source: String
        switch player {
        case .appleMusic:
            source = """
            if application "Music" is running then
                tell application "Music" to back track
            end if
            """
        case .spotify:
            source = """
            if application "Spotify" is running then
                tell application "Spotify"
                    try
                        if player state is playing or player state is paused then
                            if player position > 3 then
                                set player position to 0
                            else
                                previous track
                            end if
                        else
                            previous track
                        end if
                    on error errMsg number errNum
                        if errNum is -1743 then error errMsg number errNum
                        previous track
                    end try
                end tell
            end if
            """
        }
        runScript(source, for: player)
    }

    func seek(by delta: Double) {
        seekLock.lock()
        if isSeekInFlight {
            seekLock.unlock()
            return
        }
        isSeekInFlight = true
        seekLock.unlock()

        let player = Settings.shared.targetPlayer
        let appName = player.appleScriptAppName
        let durationExpression = (player == .spotify)
            ? "(duration of current track) / 1000"
            : "duration of current track"

        // Always format with POSIX dot decimal separator regardless of system locale.
        let deltaStr = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), delta)
        let source = """
        if application "\(appName)" is running then
            tell application "\(appName)"
                if player state is playing or player state is paused then
                    try
                        set curPos to player position
                        set trackDur to \(durationExpression)
                        set newPos to curPos + (\(deltaStr))
                        if newPos < 0 then set newPos to 0
                        if trackDur > 0.5 and newPos > (trackDur - 0.5) then
                            set newPos to trackDur - 0.5
                        end if
                        set player position to newPos
                    on error errMsg number errNum
                        if errNum is -1743 then error errMsg number errNum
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
            self?.executeSync(source, for: player)
        }
    }

    private func runScript(_ source: String, for player: TargetPlayer) {
        queue.async { [weak self] in
            self?.executeSync(source, for: player)
        }
    }

    private func executeSync(_ source: String, for player: TargetPlayer) {
        var errorInfo: NSDictionary?
        if let script = NSAppleScript(source: source) {
            script.executeAndReturnError(&errorInfo)
            if let errorInfo {
                let errorNumber = (errorInfo[NSAppleScript.errorNumber] as? NSNumber)?.intValue
                if errorNumber == -1743 {
                    setAutomationDenied(true, for: player)
                }
            } else {
                setAutomationDenied(false, for: player)
            }
        }
    }

    private func setAutomationDenied(_ denied: Bool, for player: TargetPlayer) {
        statusLock.lock()
        let changed: Bool
        if denied {
            changed = deniedPlayers.insert(player).inserted
        } else {
            changed = (deniedPlayers.remove(player) != nil)
        }
        statusLock.unlock()

        if changed {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Self.automationStatusChangedNotification, object: nil)
            }
        }
    }
}
