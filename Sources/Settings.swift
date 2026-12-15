import Foundation

/// Persisted user preferences for MusicKeyController.
final class Settings: @unchecked Sendable {
    static let shared = Settings()

    static let speedPresets: [(speed: Double, labelKey: String)] = [
        (5.0, "speed.5"),
        (10.0, "speed.10"),
        (15.0, "speed.15"),
        (20.0, "speed.20"),
        (30.0, "speed.30")
    ]

    private enum Keys {
        static let isEnabled = "isEnabled"
        static let seekSpeed = "seekSpeedSecondsPerSecond"
        static let accelerateSeek = "accelerateSeek"
        static let launchMusicOnPlay = "launchMusicOnPlay"
    }

    private let defaults = UserDefaults.standard
    private let lock = NSLock()

    private var _isEnabled: Bool
    private var _seekSpeedSecondsPerSecond: Double
    private var _accelerateSeek: Bool
    private var _launchMusicOnPlay: Bool

    private init() {
        defaults.register(defaults: [
            Keys.isEnabled: true,
            Keys.seekSpeed: 10.0,
            Keys.accelerateSeek: false,
            Keys.launchMusicOnPlay: true
        ])
        _isEnabled = defaults.bool(forKey: Keys.isEnabled)
        let savedSpeed = defaults.double(forKey: Keys.seekSpeed)
        _seekSpeedSecondsPerSecond = savedSpeed > 0 ? savedSpeed : 10.0
        _accelerateSeek = defaults.bool(forKey: Keys.accelerateSeek)
        _launchMusicOnPlay = defaults.bool(forKey: Keys.launchMusicOnPlay)
    }

    var isEnabled: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _isEnabled
        }
        set {
            lock.lock()
            _isEnabled = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.isEnabled)
        }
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
}
