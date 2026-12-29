import AppKit
import Foundation

/// Temporarily hides all other visible regular apps while in Studio Customize Mode
/// so you can preview exact widget placement and glass translucency against your raw wallpaper,
/// and cleanly restores the exact apps it hid when toggled off or when exiting Studio Mode.
@MainActor
final class ScreenClearManager: ObservableObject {
    @Published private(set) var isScreenCleared: Bool = false

    private var hiddenPIDs: [pid_t] = []

    func setCleared(_ cleared: Bool) {
        if cleared == isScreenCleared { return }
        if cleared {
            clearScreen()
        } else {
            restoreApps()
        }
    }

    func clearScreen() {
        guard !isScreenCleared else { return }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        var newlyHidden: [pid_t] = []

        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                  app.processIdentifier != selfPID,
                  app.bundleIdentifier != "com.apple.finder",
                  !app.isHidden,
                  !app.isTerminated
            else { continue }

            if app.hide() {
                newlyHidden.append(app.processIdentifier)
            }
        }

        hiddenPIDs = newlyHidden
        isScreenCleared = true
        NSLog("[ScreenClearManager] Cleared screen by hiding %d app(s)", newlyHidden.count)
    }

    func restoreApps() {
        guard isScreenCleared || !hiddenPIDs.isEmpty else { return }
        let pids = hiddenPIDs
        hiddenPIDs = []
        isScreenCleared = false

        for pid in pids {
            if let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated {
                app.unhide()
            }
        }
        NSLog("[ScreenClearManager] Restored %d previously hidden app(s)", pids.count)
    }
}
