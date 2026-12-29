import AppKit
import CoreGraphics
import Foundation

/// Temporarily hides ALL other visible apps while in Studio Customize Mode so you can
/// inspect exact widget placement and glass translucency directly over your wallpaper,
/// and reliably restores every single hidden app (including Chrome, Finder windows,
/// Electron apps, etc.) back to the foreground in their original Z-order without needing
/// to manually click each app in the Dock.
@MainActor
final class ScreenClearManager: ObservableObject {
    @Published private(set) var isScreenCleared: Bool = false

    private var allHiddenPIDs: [pid_t] = []
    private var visiblePIDsFrontToBack: [pid_t] = []
    private var previousFrontmostPID: pid_t? = nil
    private var promotedActivationPolicy: Bool = false
    private var activeTask: Task<Void, Never>? = nil

    private static let excludedBundleIDs: Set<String> = [
        "com.apple.dock",
        "com.apple.WindowManager",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.systemuiserver",
        "com.apple.Spotlight",
        "com.apple.loginwindow"
    ]

    func setCleared(_ cleared: Bool, keepStudioInFrontOnRestore: Bool = true, onRestoreFinished: (() -> Void)? = nil) {
        if cleared == isScreenCleared { return }
        if cleared {
            clearScreen()
        } else {
            restoreApps(keepStudioInFront: keepStudioInFrontOnRestore, onFinished: onRestoreFinished)
        }
    }

    func clearScreen() {
        guard !isScreenCleared else { return }
        activeTask?.cancel()

        let selfPID = ProcessInfo.processInfo.processIdentifier

        // 1. Capture exact front-to-back order of every app currently showing a normal (layer 0) on-screen window
        let visibleOrdered = Self.captureOnScreenNormalWindowPIDs(excluding: selfPID)
        visiblePIDsFrontToBack = visibleOrdered
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != selfPID,
           !Self.excludedBundleIDs.contains(front.bundleIdentifier ?? "") {
            previousFrontmostPID = front.processIdentifier
        } else {
            previousFrontmostPID = visibleOrdered.first
        }

        // 2. macOS refuses `hide()` on the last visible `.regular` application if the caller is `.accessory`.
        // Temporarily promoting ourselves to `.regular` guarantees macOS allows EVERY other app
        // (including Chrome, VS Code, Finder windows, etc.) to hide cleanly!
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
            promotedActivationPolicy = true
        }
        NSApp.activate(ignoringOtherApps: true)

        // 3. Build complete set of apps to hide: all apps with on-screen windows + all non-hidden .regular apps
        var targetPIDs: [pid_t] = []
        var seen: Set<pid_t> = [selfPID]

        for pid in visibleOrdered where !seen.contains(pid) {
            seen.insert(pid)
            targetPIDs.append(pid)
        }
        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            guard !seen.contains(pid),
                  app.activationPolicy == .regular,
                  !app.isHidden,
                  !app.isTerminated,
                  !Self.excludedBundleIDs.contains(app.bundleIdentifier ?? "")
            else { continue }
            seen.insert(pid)
            targetPIDs.append(pid)
        }

        var newlyHidden: [pid_t] = []
        var hiddenSet: Set<pid_t> = []

        func hidePass(pids: [pid_t]) {
            for pid in pids {
                guard let app = NSRunningApplication(processIdentifier: pid),
                      !app.isTerminated,
                      !Self.excludedBundleIDs.contains(app.bundleIdentifier ?? "")
                else { continue }
                if app.hide() || app.isHidden {
                    if !hiddenSet.contains(pid) {
                        hiddenSet.insert(pid)
                        newlyHidden.append(pid)
                    }
                }
            }
        }

        hidePass(pids: targetPIDs)
        allHiddenPIDs = newlyHidden
        isScreenCleared = true

        // 4. Second verification pass after WindowServer finishes activating Lock Widgets Studio:
        // catches any previously-frontmost or stubborn app (e.g. Chrome/Electron/Finder) that
        // deferred hiding during the first pass.
        activeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !Task.isCancelled, let self, self.isScreenCleared else { return }

            NSApp.activate(ignoringOtherApps: true)
            let stillVisible = Self.captureOnScreenNormalWindowPIDs(excluding: selfPID)
            var extraHidden: [pid_t] = []
            for pid in stillVisible {
                guard let app = NSRunningApplication(processIdentifier: pid),
                      !app.isTerminated,
                      !Self.excludedBundleIDs.contains(app.bundleIdentifier ?? "")
                else { continue }
                _ = app.hide()
                if !self.allHiddenPIDs.contains(pid) {
                    self.allHiddenPIDs.append(pid)
                    extraHidden.append(pid)
                }
                if !self.visiblePIDsFrontToBack.contains(pid) {
                    self.visiblePIDsFrontToBack.append(pid)
                }
            }
            NSLog("[ScreenClearManager] Cleared screen: hid %d app(s) (+%d on verify pass)", self.allHiddenPIDs.count, extraHidden.count)
        }
    }

    func restoreApps(keepStudioInFront: Bool = false, shouldRevertActivationPolicy: Bool = true, onFinished: (() -> Void)? = nil) {
        activeTask?.cancel()
        let wasCleared = isScreenCleared
        let hiddenAll = allHiddenPIDs
        let orderedVisible = visiblePIDsFrontToBack
        let frontPID = previousFrontmostPID
        let didPromote = promotedActivationPolicy

        isScreenCleared = false
        allHiddenPIDs = []
        visiblePIDsFrontToBack = []
        previousFrontmostPID = nil
        promotedActivationPolicy = false

        guard wasCleared || !hiddenAll.isEmpty else {
            if didPromote && shouldRevertActivationPolicy {
                NSApp.setActivationPolicy(.accessory)
            }
            onFinished?()
            return
        }

        // 1. Immediately unhide every hidden app
        for pid in hiddenAll {
            if let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated {
                app.unhide()
            }
        }

        // 2. Build back-to-front activation list of apps that actually had visible windows on screen
        // (calling activate(.activateAllWindows) is REQUIRED on macOS so Chrome & multi-window apps
        // visibly return to the foreground across all monitors instead of staying hidden until clicked!)
        var restoreOrder = Self.buildRestoreOrderBackToFront(
            visibleFrontToBack: orderedVisible,
            allHidden: hiddenAll,
            previousFrontmost: frontPID
        )
        // Limit activation sequence to apps that actually had visible windows (or allHidden if none captured)
        if !orderedVisible.isEmpty {
            let visibleSet = Set(orderedVisible + (frontPID.map { [$0] } ?? []))
            restoreOrder = restoreOrder.filter { visibleSet.contains($0) }
        }

        activeTask = Task { [weak self] in
            // Give WindowServer 40ms to flush unhide state before raising windows in back-to-front Z-order
            try? await Task.sleep(nanoseconds: 40_000_000)

            for pid in restoreOrder {
                guard !Task.isCancelled else { return }
                if let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated {
                    app.unhide()
                    app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
                    try? await Task.sleep(nanoseconds: 35_000_000)
                }
            }

            if didPromote && shouldRevertActivationPolicy {
                NSApp.setActivationPolicy(.accessory)
            }

            if keepStudioInFront {
                try? await Task.sleep(nanoseconds: 40_000_000)
                NSApp.activate(ignoringOtherApps: true)
            }

            NSLog("[ScreenClearManager] Restored %d app(s) (%d visibly raised back-to-front)", hiddenAll.count, restoreOrder.count)
            _ = self
            onFinished?()
        }
    }

    // MARK: - Pure Testable Helpers

    /// Returns PIDs in exact back-to-front activation order so `previousFrontmost` finishes on top.
    nonisolated public static func buildRestoreOrderBackToFront(
        visibleFrontToBack: [pid_t],
        allHidden: [pid_t],
        previousFrontmost: pid_t?
    ) -> [pid_t] {
        var result: [pid_t] = []
        var seen: Set<pid_t> = []

        // Reverse front-to-back so deepest window is activated first
        for pid in visibleFrontToBack.reversed() where pid != previousFrontmost && !seen.contains(pid) {
            seen.insert(pid)
            result.append(pid)
        }
        for pid in allHidden where pid != previousFrontmost && !seen.contains(pid) {
            seen.insert(pid)
            result.append(pid)
        }
        if let front = previousFrontmost, !seen.contains(front) {
            result.append(front)
        }
        return result
    }

    /// Queries WindowServer for every PID currently displaying a visible layer-0 normal window, in front-to-back Z-order.
    nonisolated private static func captureOnScreenNormalWindowPIDs(excluding selfPID: pid_t) -> [pid_t] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var pids: [pid_t] = []
        var seen: Set<pid_t> = [selfPID]

        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pidNum = info[kCGWindowOwnerPID as String] as? Int32,
                  !seen.contains(pidNum)
            else { continue }

            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard alpha > 0.01 else { continue }

            if let bounds = info[kCGWindowBounds as String] as? [String: Any],
               let w = bounds["Width"] as? Double,
               let h = bounds["Height"] as? Double,
               w >= 50 && h >= 40 {
                // Skip excluded system processes
                if let app = NSRunningApplication(processIdentifier: pidNum),
                   Self.excludedBundleIDs.contains(app.bundleIdentifier ?? "") {
                    continue
                }
                seen.insert(pidNum)
                pids.append(pidNum)
            }
        }
        return pids
    }
}
