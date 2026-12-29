import Foundation
import IOKit.pwr_mgt

/// Native macOS Keep-Awake (Caffeine) controller using IOKit `IOPMAssertionCreateWithName`.
/// Supports timed durations (30m, 1h, 2h) or indefinite wake mode with automatic cleanup.
@MainActor
final class CaffeineManager: ObservableObject {
    @Published private(set) var isActive: Bool = false
    @Published private(set) var expiresAt: Date? = nil

    private var assertionID: IOPMAssertionID = 0

    deinit {
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
        }
    }

    func toggle(minutes: Int? = nil) {
        if isActive && minutes == nil {
            deactivate()
        } else {
            activate(minutes: minutes)
        }
    }

    func activate(minutes: Int? = nil) {
        deactivate()
        let reason = "Ultrawide Lock Widgets — Keep Display Awake" as CFString
        let res = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason,
            &assertionID
        )
        if res == kIOReturnSuccess {
            isActive = true
            if let minutes, minutes > 0 {
                expiresAt = Date().addingTimeInterval(TimeInterval(minutes * 60))
            } else {
                expiresAt = nil
            }
        }
    }

    func deactivate() {
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        isActive = false
        expiresAt = nil
    }

    func checkExpiration(now: Date) {
        if isActive, let exp = expiresAt, now >= exp {
            deactivate()
        }
    }

    func remainingText(at now: Date) -> String {
        guard isActive else { return "Off" }
        guard let exp = expiresAt else { return "∞ Active" }
        let rem = max(0, Int(exp.timeIntervalSince(now)))
        let h = rem / 3600
        let m = (rem % 3600) / 60
        let s = rem % 60
        if h > 0 { return "\(h)h \(m)m" }
        return String(format: "%dm %02ds", m, s)
    }
}
