import Foundation

enum TargetPlayer: String, CaseIterable, Sendable {
    case appleMusic = "appleMusic"
    case spotify = "spotify"

    var displayName: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        }
    }

    var appleScriptAppName: String {
        switch self {
        case .appleMusic: return "Music"
        case .spotify: return "Spotify"
        }
    }
}

/// Persisted user preferences for MusicKeyController.
final class Settings: @unchecked Sendable {
    static let shared = Settings()

    static let speedPresets: [(speed: Double, labelKey: String)] = [
        (5.0, "speed.5"),
        (10.0, "speed.10"),
        (15.0, "speed.15"),
        (25.0, "speed.25")
    ]

    private enum Keys {
        static let seekSpeed = "seekSpeedSecondsPerSecond"
        static let accelerateSeek = "accelerateSeek"
        static let launchMusicOnPlay = "launchMusicOnPlay"
        static let targetPlayer = "targetPlayer"
    }

    private let defaults = UserDefaults.standard
    private let lock = NSLock()

    private var _seekSpeedSecondsPerSecond: Double
    private var _accelerateSeek: Bool
    private var _launchMusicOnPlay: Bool
    private var _targetPlayer: TargetPlayer

    private init() {
        defaults.register(defaults: [
            Keys.seekSpeed: 10.0,
            Keys.accelerateSeek: false,
            Keys.launchMusicOnPlay: true,
            Keys.targetPlayer: TargetPlayer.appleMusic.rawValue
        ])
        let savedSpeed = defaults.double(forKey: Keys.seekSpeed)
        if Self.speedPresets.contains(where: { abs($0.speed - savedSpeed) < 0.01 }) {
            _seekSpeedSecondsPerSecond = savedSpeed
        } else if savedSpeed > 0 {
            let snapped = Self.speedPresets.min { lhs, rhs in
                let dl = abs(lhs.speed - savedSpeed)
                let dr = abs(rhs.speed - savedSpeed)
                return dl != dr ? dl < dr : lhs.speed > rhs.speed
            }?.speed ?? 10.0
            _seekSpeedSecondsPerSecond = snapped
            defaults.set(snapped, forKey: Keys.seekSpeed)
        } else {
            _seekSpeedSecondsPerSecond = 10.0
        }
        _accelerateSeek = defaults.bool(forKey: Keys.accelerateSeek)
        _launchMusicOnPlay = defaults.bool(forKey: Keys.launchMusicOnPlay)
        let savedPlayerRaw = defaults.string(forKey: Keys.targetPlayer) ?? TargetPlayer.appleMusic.rawValue
        _targetPlayer = TargetPlayer(rawValue: savedPlayerRaw) ?? .appleMusic
    }

    var seekSpeedSecondsPerSecond: Double {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _seekSpeedSecondsPerSecond
        }
        set {
            let clamped = max(1.0, newValue)
            lock.lock()
            _seekSpeedSecondsPerSecond = clamped
            lock.unlock()
            defaults.set(clamped, forKey: Keys.seekSpeed)
        }
    }

    var accelerateSeek: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _accelerateSeek
        }
        set {
            lock.lock()
            _accelerateSeek = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.accelerateSeek)
        }
    }

    var launchMusicOnPlay: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _launchMusicOnPlay
        }
        set {
            lock.lock()
            _launchMusicOnPlay = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.launchMusicOnPlay)
        }
    }

    var targetPlayer: TargetPlayer {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _targetPlayer
        }
        set {
            lock.lock()
            _targetPlayer = newValue
            lock.unlock()
            defaults.set(newValue.rawValue, forKey: Keys.targetPlayer)
        }
    }
}
