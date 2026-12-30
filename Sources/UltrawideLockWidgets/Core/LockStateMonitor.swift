import AppKit
import CoreGraphics
import Foundation

/// Tracks macOS lock-screen and screen-saver state using DistributedNotifications,
/// NSWorkspace notifications, and a lightweight CGSessionCopyCurrentDictionary safety check.
@MainActor
final class LockStateMonitor: ObservableObject {
    @Published private(set) var isLocked: Bool = false
    @Published private(set) var isScreenSaverActive: Bool = false

    var shouldShowLockLayer: Bool {
        isLocked || isScreenSaverActive
    }

    var onStateChange: ((Bool) -> Void)?

    private var pollTimer: Timer?
    private var dncObservers: [NSObjectProtocol] = []
    private var wsObservers: [NSObjectProtocol] = []

    init() {
        isLocked = Self.querySessionLocked()
        setupObservers()
        startSafetyPoller()
    }

    deinit {
        pollTimer?.invalidate()
        let dnc = DistributedNotificationCenter.default()
        for obs in dncObservers { dnc.removeObserver(obs) }
        let ws = NSWorkspace.shared.notificationCenter
        for obs in wsObservers { ws.removeObserver(obs) }
    }

    private func setupObservers() {
        let dnc = DistributedNotificationCenter.default()

        dncObservers.append(
            dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                guard let strongSelf = self else { return }
                Task { @MainActor in
                    strongSelf.updateState(locked: true, saver: nil, reason: "screenIsLocked")
                }
            }
        )

        dncObservers.append(
            dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                guard let strongSelf = self else { return }
                Task { @MainActor in
                    strongSelf.updateState(locked: false, saver: false, reason: "screenIsUnlocked")
                }
            }
        )

        dncObservers.append(
            dnc.addObserver(forName: NSNotification.Name("com.apple.screensaver.didstart"), object: nil, queue: .main) { [weak self] _ in
                guard let strongSelf = self else { return }
                Task { @MainActor in
                    strongSelf.updateState(locked: nil, saver: true, reason: "screensaver.didstart")
                }
            }
        )

        dncObservers.append(
            dnc.addObserver(forName: NSNotification.Name("com.apple.screensaver.didstop"), object: nil, queue: .main) { [weak self] _ in
                guard let strongSelf = self else { return }
                Task { @MainActor in
                    let sessionLocked = Self.querySessionLocked()
                    strongSelf.updateState(locked: sessionLocked, saver: false, reason: "screensaver.didstop")
                }
            }
        )

        let ws = NSWorkspace.shared.notificationCenter
        wsObservers.append(
            ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                guard let strongSelf = self else { return }
                Task { @MainActor in
                    let sessionLocked = Self.querySessionLocked()
                    strongSelf.updateState(locked: sessionLocked, saver: nil, reason: "screensDidWake")
                }
            }
        )

        wsObservers.append(
            ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                guard let strongSelf = self else { return }
                Task { @MainActor in
                    strongSelf.updateState(locked: true, saver: nil, reason: "sessionDidResignActive")
                }
            }
        )

        wsObservers.append(
            ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                guard let strongSelf = self else { return }
                Task { @MainActor in
                    let sessionLocked = Self.querySessionLocked()
                    strongSelf.updateState(locked: sessionLocked, saver: false, reason: "sessionDidBecomeActive")
                }
            }
        )
    }

    private func startSafetyPoller() {
        // Lightweight fallback poll every 5s (with 1s coalescing tolerance) since DistributedNotifications already deliver lock/unlock instantly.
        let timer = Timer(timeInterval: 5.0, repeats: true) { [weak self] _ in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                let actualLocked = Self.querySessionLocked()
                if actualLocked != strongSelf.isLocked {
                    strongSelf.updateState(locked: actualLocked, saver: actualLocked ? nil : false, reason: "CGSessionPoll")
                }
            }
        }
        timer.tolerance = 1.0
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func updateState(locked: Bool?, saver: Bool?, reason: String) {
        let previous = shouldShowLockLayer
        if let locked { isLocked = locked }
        if let saver { isScreenSaverActive = saver }
        let current = shouldShowLockLayer

        if current != previous {
            NSLog("[LockStateMonitor] %@ -> isLocked=%d isSaver=%d showLockLayer=%d",
                  reason, isLocked ? 1 : 0, isScreenSaverActive ? 1 : 0, current ? 1 : 0)
            onStateChange?(current)
        }
    }

    static func querySessionLocked() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else {
            return false
        }
        if let locked = dict["CGSSessionScreenIsLocked"] as? Bool {
            return locked
        }
        if let lockedNum = dict["CGSSessionScreenIsLocked"] as? NSNumber {
            return lockedNum.boolValue
        }
        return false
    }
}
