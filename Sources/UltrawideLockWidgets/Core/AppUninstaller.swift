import AppKit
import Foundation

/// Handles **Reset to Fresh Install** (wipe all config/preferences and relaunch straight
/// into the first-run Setup Assistant) and **Delete App & All Data** (complete uninstall of
/// config, credentials, UserDefaults, LaunchAgent, logs, and `Lock Widgets Studio.app` itself
/// so any future reinstall behaves 100% like a brand-new installation).
public enum AppUninstaller {
    public static let bundleID = "com.oscar.ultrawidelockwidgets"

    /// Safety guard ensuring we NEVER delete an unexpected directory or system bundle.
    public static func isSafeAppBundlePath(_ path: String) -> Bool {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(".app") else { return false }
        guard !trimmed.hasPrefix("/System/"), trimmed != "/Applications" else { return false }
        let name = (trimmed as NSString).lastPathComponent.lowercased()
        return name.contains("lock widgets studio") || name.contains("ultrawidelockwidgets")
    }

    /// Generates a self-cleaning shell script that runs after the app terminates so neither
    /// running timers nor `LaunchAgents` KeepAlive can recreate config files or respawn the app.
    public static func buildCleanupScript(
        pid: Int32,
        appSupportPath: String,
        appBundlePath: String?,
        removeAppBundle: Bool,
        relaunchAfterReset: Bool
    ) -> String {
        func shQuote(_ s: String) -> String {
            "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }

        let safeAppPath: String = {
            if let p = appBundlePath, isSafeAppBundlePath(p) { return p }
            return ""
        }()

        var lines: [String] = [
            "#!/bin/sh",
            "PID=\(pid)",
            "SUPPORT_DIR=\(shQuote(appSupportPath))",
            "APP_BUNDLE=\(shQuote(safeAppPath))",
            "PLIST=\"$HOME/Library/LaunchAgents/\(bundleID).plist\"",
            "PREFS=\"$HOME/Library/Preferences/\(bundleID).plist\"",
            ""
        ]

        if removeAppBundle {
            lines.append("# Unload LaunchAgent BEFORE waiting/deleting so KeepAlive cannot respawn the app")
            lines.append("if [ -f \"$PLIST\" ]; then")
            lines.append("    launchctl bootout \"gui/$(id -u)\" \"$PLIST\" 2>/dev/null || true")
            lines.append("    rm -f \"$PLIST\"")
            lines.append("fi")
        } else if relaunchAfterReset {
            lines.append("# Temporarily unload LaunchAgent while wiping config so it restarts cleanly after wipe")
            lines.append("HAD_PLIST=0")
            lines.append("if [ -f \"$PLIST\" ]; then")
            lines.append("    HAD_PLIST=1")
            lines.append("    launchctl bootout \"gui/$(id -u)\" \"$PLIST\" 2>/dev/null || true")
            lines.append("fi")
        }

        lines.append("")
        lines.append("# Wait up to 8s for app process to exit cleanly")
        lines.append("i=0")
        lines.append("while kill -0 \"$PID\" 2>/dev/null && [ $i -lt 40 ]; do")
        lines.append("    sleep 0.2")
        lines.append("    i=$((i + 1))")
        lines.append("done")
        lines.append("if kill -0 \"$PID\" 2>/dev/null; then")
        lines.append("    kill -9 \"$PID\" 2>/dev/null || true")
        lines.append("    sleep 0.3")
        lines.append("fi")
        lines.append("")
        lines.append("# Delete all saved configuration, layouts, credentials, UserDefaults, and logs")
        lines.append("if [ -n \"$SUPPORT_DIR\" ] && [ \"$SUPPORT_DIR\" != \"/\" ] && [ \"$SUPPORT_DIR\" != \"$HOME\" ]; then")
        lines.append("    rm -rf \"$SUPPORT_DIR\"")
        lines.append("fi")
        lines.append("defaults delete \(bundleID) 2>/dev/null || true")
        lines.append("rm -f \"$PREFS\"")
        lines.append("rm -f \"$HOME/Library/Logs/LockWidgetsStudio.log\" \"$HOME/Library/Logs/UltrawideLockWidgets.log\" \"$HOME/Library/Logs/UltrawideLockWidgets.err.log\"")

        if removeAppBundle {
            lines.append("")
            lines.append("# Remove the Lock Widgets Studio.app bundle itself")
            lines.append("if [ -n \"$APP_BUNDLE\" ] && [ -d \"$APP_BUNDLE\" ]; then")
            lines.append("    rm -rf \"$APP_BUNDLE\"")
            lines.append("fi")
        } else if relaunchAfterReset {
            lines.append("")
            lines.append("# Relaunch cleanly so the First-Run Setup Assistant opens immediately")
            lines.append("if [ \"$HAD_PLIST\" = \"1\" ] && [ -f \"$PLIST\" ]; then")
            lines.append("    launchctl bootstrap \"gui/$(id -u)\" \"$PLIST\" 2>/dev/null || ( [ -n \"$APP_BUNDLE\" ] && open -n \"$APP_BUNDLE\" )")
            lines.append("elif [ -n \"$APP_BUNDLE\" ] && [ -d \"$APP_BUNDLE\" ]; then")
            lines.append("    open -n \"$APP_BUNDLE\"")
            lines.append("fi")
        }

        lines.append("")
        lines.append("rm -f \"$0\"")
        return lines.joined(separator: "\n") + "\n"
    }

    @MainActor
    public static func performFullUninstall(configStore: ConfigStore = .shared) throws {
        try runCleanup(configStore: configStore, removeAppBundle: true, relaunchAfterReset: false)
    }

    @MainActor
    public static func performFactoryResetAndRelaunch(configStore: ConfigStore = .shared) throws {
        try runCleanup(configStore: configStore, removeAppBundle: false, relaunchAfterReset: true)
    }

    @MainActor
    private static func runCleanup(
        configStore: ConfigStore,
        removeAppBundle: Bool,
        relaunchAfterReset: Bool
    ) throws {
        // Prevent any last-millisecond background timer from recreating config.json while shutting down
        configStore.suppressAllSaves = true

        // Clear UserDefaults immediately in-process
        UserDefaults.standard.removePersistentDomain(forName: bundleID)
        UserDefaults.standard.synchronize()

        // Remove support directory immediately (and again in script after process exits)
        try? FileManager.default.removeItem(at: configStore.appSupportDirectory)

        let pid = ProcessInfo.processInfo.processIdentifier
        let bundlePath = Bundle.main.bundlePath
        let script = buildCleanupScript(
            pid: pid,
            appSupportPath: configStore.appSupportDirectory.path,
            appBundlePath: isSafeAppBundlePath(bundlePath) ? bundlePath : nil,
            removeAppBundle: removeAppBundle,
            relaunchAfterReset: relaunchAfterReset
        )

        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lws_\(removeAppBundle ? "uninstall" : "reset")_\(pid).sh")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [scriptURL.path]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()

        NSLog("[AppUninstaller] Initiated %@ (pid=%d, app=%@)", removeAppBundle ? "FULL UNINSTALL" : "FACTORY RESET", pid, bundlePath)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSApp.terminate(nil)
        }
    }
}
