import Cocoa
import ApplicationServices

/// Intercepts hardware media keys (F7, F8, F9) globally via a dedicated
/// background-thread CGEventTap and routes them exclusively to Apple Music.
final class MediaKeyTap: @unchecked Sendable {
    static let shared = MediaKeyTap()

    // NX_SYSDEFINED (14) subtype and media key codes from IOKit/hidsystem/ev_keymap.h
    private static let sysDefinedEventMask = CGEventMask(1 << 14)
    private static let auxControlButtonSubtype: Int16 = 8

    private static let keyPlay: Int32 = 16      // NX_KEYTYPE_PLAY (F8)
    private static let keyNext: Int32 = 17      // NX_KEYTYPE_NEXT
    private static let keyPrevious: Int32 = 18  // NX_KEYTYPE_PREVIOUS
    private static let keyFast: Int32 = 19      // NX_KEYTYPE_FAST (F9)
    private static let keyRewind: Int32 = 20    // NX_KEYTYPE_REWIND (F7)

    private static let keyStateDown = 0x0A
    private static let keyStateUp = 0x0B

    private static let holdThreshold: TimeInterval = 0.30
    private static let seekTickInterval: TimeInterval = 0.40
    private static let maxContinuousHoldDuration: TimeInterval = 60.0

    private let lifecycleLock = NSLock()
    private let mediaKeyQueue = DispatchQueue(
        label: "io.github.alexandermasud.MusicKeyController.mediakey",
        qos: .userInteractive
    )

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?

    // Hold-to-seek state (accessed exclusively on mediaKeyQueue)
    private var activeDirection: Double = 0
    private var activeKeyCode: Int32?
    private var holdStartTime: Date?
    private var holdThresholdTimer: DispatchSourceTimer?
    private var seekRepeatTimer: DispatchSourceTimer?
    private var didStartSeeking = false

    private init() {}

    deinit {
        stop()
    }

    var isRunning: Bool {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        return eventTap != nil
    }

    static func hasAccessibilityPermission() -> Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func requestAccessibilityPermission() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    @discardableResult
    func start() -> Bool {
        guard Self.hasAccessibilityPermission() else {
            return false
        }

        lifecycleLock.lock()
        if eventTap != nil {
            lifecycleLock.unlock()
            return true
        }

        let readySemaphore = DispatchSemaphore(value: 0)
        final class StartResult: @unchecked Sendable {
            var succeeded = false
        }
        let result = StartResult()

        let thread = Thread { [weak self] in
            guard let self else {
                readySemaphore.signal()
                return
            }

            let callback: CGEventTapCallBack = { _, type, event, userInfo in
                guard let userInfo else {
                    return Unmanaged.passUnretained(event)
                }
                let instance = Unmanaged<MediaKeyTap>.fromOpaque(userInfo).takeUnretainedValue()
                return instance.handleCGEvent(type: type, event: event)
            }

            guard let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: Self.sysDefinedEventMask,
                callback: callback,
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                readySemaphore.signal()
                return
            }

            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            let currentRunLoop = CFRunLoopGetCurrent()

            self.eventTap = tap
            self.runLoopSource = source
            self.tapRunLoop = currentRunLoop

            CFRunLoopAddSource(currentRunLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)

            result.succeeded = true
            readySemaphore.signal()

            CFRunLoopRun()
        }

        thread.name = "MusicKeyController.EventTap"
        thread.qualityOfService = .userInteractive
        tapThread = thread
        thread.start()

        readySemaphore.wait()
        if !result.succeeded {
            tapThread = nil
        }
        lifecycleLock.unlock()

        return result.succeeded
    }

    func ensureTapEnabled() {
        lifecycleLock.lock()
        let tap = eventTap
        lifecycleLock.unlock()

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
        } else if Self.hasAccessibilityPermission() {
            start()
        }
    }

    func cancelActiveHold() {
        mediaKeyQueue.async { [weak self] in
            self?.cancelHoldTimers()
        }
    }

    func stop() {
        mediaKeyQueue.async { [weak self] in
            self?.cancelHoldTimers()
        }

        lifecycleLock.lock()
        let tap = eventTap
        let source = runLoopSource
        let runLoop = tapRunLoop
        eventTap = nil
        runLoopSource = nil
        tapRunLoop = nil
        tapThread = nil
        lifecycleLock.unlock()

        if let source, let runLoop {
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoop {
            CFRunLoopStop(runLoop)
        }
    }

    private func handleCGEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lifecycleLock.lock()
            let tap = eventTap
            lifecycleLock.unlock()
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        guard Settings.shared.isEnabled else {
            return Unmanaged.passUnretained(event)
        }

        guard let nsEvent = NSEvent(cgEvent: event),
              nsEvent.type == .systemDefined,
              nsEvent.subtype.rawValue == Self.auxControlButtonSubtype else {
            return Unmanaged.passUnretained(event)
        }

        let data1 = nsEvent.data1
        let keyCode = Int32((data1 & 0xFFFF0000) >> 16)
        let keyFlags = data1 & 0x0000FFFF
        let keyState = (keyFlags & 0xFF00) >> 8
        let isRepeat = (keyFlags & 0x0001) != 0

        guard Self.isHandledMediaKey(keyCode) else {
            return Unmanaged.passUnretained(event)
        }

        if keyState == Self.keyStateDown || keyState == Self.keyStateUp {
            let isDown = (keyState == Self.keyStateDown)
            mediaKeyQueue.async { [weak self] in
                self?.processMediaKey(keyCode: keyCode, isDown: isDown, isRepeat: isRepeat)
            }
        }

        // Swallow F7/F8/F9 completely so browsers and other apps never see them.
        return nil
    }

    private static func isHandledMediaKey(_ keyCode: Int32) -> Bool {
        switch keyCode {
        case keyPlay, keyNext, keyPrevious, keyFast, keyRewind:
            return true
        default:
            return false
        }
    }

    private func processMediaKey(keyCode: Int32, isDown: Bool, isRepeat: Bool) {
        if keyCode == Self.keyPlay {
            if isDown && !isRepeat {
                MusicController.shared.playPause(launchIfClosed: Settings.shared.launchMusicOnPlay)
            }
            return
        }

        let direction: Double
        switch keyCode {
        case Self.keyRewind, Self.keyPrevious:
            direction = -1.0
        case Self.keyFast, Self.keyNext:
            direction = 1.0
        default:
            return
        }

        if isDown {
            guard !isRepeat else {
                // Ignore macOS auto-repeats; our own seek timer drives the speed.
                return
            }

            cancelHoldTimers()
            activeDirection = direction
            activeKeyCode = keyCode
            holdStartTime = Date()
            didStartSeeking = false

            let timer = DispatchSource.makeTimerSource(queue: mediaKeyQueue)
            timer.schedule(deadline: .now() + Self.holdThreshold)
            timer.setEventHandler { [weak self] in
                self?.beginSeeking()
            }
            holdThresholdTimer = timer
            timer.resume()
        } else {
            let wasSeeking = didStartSeeking
            let releasedDirection = activeDirection
            cancelHoldTimers()

            if !wasSeeking {
                let effectiveDirection = releasedDirection != 0 ? releasedDirection : direction
                if effectiveDirection < 0 {
                    MusicController.shared.backTrack()
                } else {
                    MusicController.shared.nextTrack()
                }
            }
        }
    }

    private func beginSeeking() {
        guard activeKeyCode != nil else { return }
        didStartSeeking = true
        performSeekStep()

        let timer = DispatchSource.makeTimerSource(queue: mediaKeyQueue)
        timer.schedule(deadline: .now() + Self.seekTickInterval, repeating: Self.seekTickInterval)
        timer.setEventHandler { [weak self] in
            self?.performSeekStep()
        }
        seekRepeatTimer = timer
        timer.resume()
    }

    private func performSeekStep() {
        guard activeDirection != 0 else { return }

        var multiplier = 1.0
        if let start = holdStartTime {
            let elapsed = Date().timeIntervalSince(start)
            if elapsed >= Self.maxContinuousHoldDuration {
                cancelHoldTimers()
                return
            }
            if Settings.shared.accelerateSeek {
                if elapsed >= 4.0 {
                    multiplier = 2.5
                } else if elapsed >= 2.0 {
                    multiplier = 1.5
                }
            }
        }

        let speed = Settings.shared.seekSpeedSecondsPerSecond
        let netStep = speed * Self.seekTickInterval * multiplier
        // Compensate for normal forward playback during each 0.40s audible snippet.
        let delta: Double
        if activeDirection < 0 {
            delta = -(netStep + Self.seekTickInterval)
        } else {
            delta = max(1.0, netStep - Self.seekTickInterval)
        }
        MusicController.shared.seek(by: delta)
    }

    private func cancelHoldTimers() {
        holdThresholdTimer?.cancel()
        holdThresholdTimer = nil
        seekRepeatTimer?.cancel()
        seekRepeatTimer = nil
        activeDirection = 0
        activeKeyCode = nil
        holdStartTime = nil
        didStartSeeking = false
    }
}
