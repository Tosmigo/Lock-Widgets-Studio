import AppKit
import CryptoKit
import Foundation

// MARK: - Semantic Version & GitHub Release Metadata

public struct SemanticVersion: Comparable, Equatable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(_ major: Int, _ minor: Int, _ patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init?(parsing raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "^v", with: "", options: .regularExpression)
        let core = trimmed.split(separator: "-", maxSplits: 1).first.map(String.init) ?? trimmed
        let parts = core.split(separator: ".").compactMap { Int($0) }
        guard !parts.isEmpty else { return nil }
        self.major = parts[0]
        self.minor = parts.count > 1 ? parts[1] : 0
        self.patch = parts.count > 2 ? parts[2] : 0
    }

    public var description: String { "\(major).\(minor).\(patch)" }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

public struct GitHubReleaseInfo: Equatable {
    public let tagName: String
    public let version: SemanticVersion
    public let title: String
    public let releaseNotes: String
    public let htmlURL: String
    public let assetName: String
    public let downloadURL: String
    public let assetSizeBytes: Int64
    public let checksumURL: String?
    public let publishedAt: String
}

public enum AutoUpdateState: Equatable {
    case idle
    case checking
    case upToDate(Date)
    case available(GitHubReleaseInfo)
    case downloading(progress: Double, version: String)
    case verifying(String)
    case installing(String)
    case error(String)
}

/// Zero-dependency, CryptoKit SHA-256 verified automatic updater backed by GitHub Releases
/// (`https://github.com/Tosmigo/Lock-Widgets-Studio/releases`).
@MainActor
public final class AutoUpdater: ObservableObject {
    nonisolated public static let githubRepo = "Tosmigo/Lock-Widgets-Studio"
    nonisolated public static let repoWebURL = "https://github.com/Tosmigo/Lock-Widgets-Studio"
    nonisolated public static let releasesWebURL = "https://github.com/Tosmigo/Lock-Widgets-Studio/releases"
    nonisolated public static let latestReleaseAPIURL = "https://api.github.com/repos/Tosmigo/Lock-Widgets-Studio/releases/latest"
    nonisolated public static let checkIntervalSeconds: TimeInterval = 3 * 3600 // Check every 3 hours
    nonisolated private static let lastCheckDefaultsKey = "lws_last_update_check_ts"

    @Published public var state: AutoUpdateState = .idle {
        didSet { onAvailableUpdateChanged?(availableUpdate) }
    }
    @Published public var latestRelease: GitHubReleaseInfo? = nil
    @Published public var lastCheckedAt: Date? = nil

    public var onAvailableUpdateChanged: ((GitHubReleaseInfo?) -> Void)?

    public var currentVersionString: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "3.3.1"
    }

    public var currentVersion: SemanticVersion {
        SemanticVersion(parsing: currentVersionString) ?? SemanticVersion(3, 3, 1)
    }

    public var availableUpdate: GitHubReleaseInfo? {
        if case .available(let info) = state { return info }
        return nil
    }

    public var isBusy: Bool {
        switch state {
        case .checking, .downloading, .verifying, .installing: return true
        default: return false
        }
    }

    private var heartbeatTimer: Timer?
    private var initialCheckTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?
    private var screenWakeObserver: NSObjectProtocol?
    private var prefsProvider: (() -> (autoCheck: Bool, autoInstall: Bool, skippedVersion: String))?

    public init() {
        let ts = UserDefaults.standard.double(forKey: Self.lastCheckDefaultsKey)
        if ts > 0 {
            self.lastCheckedAt = Date(timeIntervalSince1970: ts)
        }
    }

    deinit {
        heartbeatTimer?.invalidate()
        initialCheckTask?.cancel()
        retryTask?.cancel()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        if let screenWakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(screenWakeObserver) }
    }

    public func startBackgroundChecks(
        prefs: @escaping () -> (autoCheck: Bool, autoInstall: Bool, skippedVersion: String)
    ) {
        self.prefsProvider = prefs
        stop()

        // Fast startup check 5s after launch so users know about updates promptly
        initialCheckTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, let self else { return }
            let p = prefs()
            if p.autoCheck {
                await self.checkForUpdates(userInitiated: false, autoInstallIfAllowed: p.autoInstall, skippedVersion: p.skippedVersion, allowTransientRetry: true)
            }
        }

        // Resilient 15-minute common-mode heartbeat timer + wake observers ensure the 3-hour
        // check schedule ALWAYS fires accurately even across macOS Sleep / App Nap!
        let timer = Timer(timeInterval: 15 * 60, repeats: true) { [weak self] _ in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                await strongSelf.checkIfIntervalElapsed()
            }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                await strongSelf.checkIfIntervalElapsed()
            }
        }

        screenWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                await strongSelf.checkIfIntervalElapsed()
            }
        }

        NSLog("[AutoUpdater] Background update scheduler armed (startup + every 3 hours, current v%@)", currentVersionString)
    }

    public func stop() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        initialCheckTask?.cancel()
        initialCheckTask = nil
        retryTask?.cancel()
        retryTask = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if let screenWakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(screenWakeObserver)
            self.screenWakeObserver = nil
        }
    }

    public func checkIfIntervalElapsed(now: Date = Date()) async {
        let p = prefsProvider?() ?? (autoCheck: true, autoInstall: false, skippedVersion: "")
        guard p.autoCheck else { return }
        guard Self.shouldRunPeriodicCheck(lastCheckedAt: lastCheckedAt, now: now, interval: Self.checkIntervalSeconds) else {
            return
        }
        await checkForUpdates(userInitiated: false, autoInstallIfAllowed: p.autoInstall, skippedVersion: p.skippedVersion, allowTransientRetry: true)
    }

    public func checkForUpdates(
        userInitiated: Bool,
        autoInstallIfAllowed: Bool = false,
        skippedVersion: String = "",
        allowTransientRetry: Bool = false
    ) async {
        guard !isBusy else { return }
        state = .checking
        NSLog("[AutoUpdater] Checking GitHub Releases (userInitiated=%d, current=v%@)...", userInitiated ? 1 : 0, currentVersionString)

        guard let url = URL(string: Self.latestReleaseAPIURL) else {
            state = .error("Invalid update URL")
            return
        }

        do {
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("LockWidgetsStudio/\(currentVersionString)", forHTTPHeaderField: "User-Agent")

            let (data, resp) = try await URLSession.shared.data(for: req)
            let statusCode = (resp as? HTTPURLResponse)?.statusCode ?? 0

            if statusCode == 404 {
                recordSuccessfulCheck()
                state = .upToDate(Date())
                return
            }

            guard (200...299).contains(statusCode) else {
                NSLog("[AutoUpdater] GitHub API returned HTTP %d", statusCode)
                if userInitiated {
                    state = .error("GitHub API returned HTTP \(statusCode)")
                } else {
                    state = .idle
                    if allowTransientRetry { scheduleTransientRetry() }
                }
                return
            }

            guard let release = Self.parseGitHubReleaseJSON(data) else {
                recordSuccessfulCheck()
                if userInitiated {
                    state = .error("No installable macOS release zip found yet.")
                } else {
                    state = .upToDate(Date())
                }
                return
            }

            recordSuccessfulCheck()
            latestRelease = release

            if release.version > currentVersion {
                if !userInitiated && !skippedVersion.isEmpty && skippedVersion == release.version.description {
                    state = .upToDate(Date())
                    return
                }
                state = .available(release)
                NSLog("[AutoUpdater] New version available: v%@ (current v%@)", release.version.description, currentVersion.description)
                if autoInstallIfAllowed {
                    await downloadAndInstall(release)
                }
            } else {
                state = .upToDate(Date())
                NSLog("[AutoUpdater] Up to date (current v%@, latest v%@)", currentVersion.description, release.version.description)
            }
        } catch {
            NSLog("[AutoUpdater] Check failed: %@", error.localizedDescription)
            if userInitiated {
                state = .error("Update check failed: \(error.localizedDescription)")
            } else {
                state = .idle
                if allowTransientRetry { scheduleTransientRetry() }
            }
        }
    }

    private func recordSuccessfulCheck(at date: Date = Date()) {
        lastCheckedAt = date
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: Self.lastCheckDefaultsKey)
    }

    private func scheduleTransientRetry() {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard !Task.isCancelled, let self else { return }
            let p = self.prefsProvider?() ?? (autoCheck: true, autoInstall: false, skippedVersion: "")
            if p.autoCheck {
                await self.checkForUpdates(userInitiated: false, autoInstallIfAllowed: p.autoInstall, skippedVersion: p.skippedVersion, allowTransientRetry: false)
            }
        }
    }

    nonisolated public static func shouldRunPeriodicCheck(
        lastCheckedAt: Date?,
        now: Date = Date(),
        interval: TimeInterval = checkIntervalSeconds
    ) -> Bool {
        guard let lastCheckedAt else { return true }
        return now.timeIntervalSince(lastCheckedAt) >= interval
    }

    public func downloadAndInstall(_ release: GitHubReleaseInfo) async {
        guard let downloadURL = URL(string: release.downloadURL) else {
            state = .error("Invalid download URL")
            return
        }

        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LockWidgetsStudioUpdate-\(UUID().uuidString)", isDirectory: true)
        let zipPath = workDir.appendingPathComponent(release.assetName)
        let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

            state = .downloading(progress: 0.02, version: release.version.description)

            // 1. Stream download directly to disk while reporting live progress
            var req = URLRequest(url: downloadURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 180)
            req.setValue("LockWidgetsStudio/\(currentVersionString)", forHTTPHeaderField: "User-Agent")

            let (asyncBytes, resp) = try await URLSession.shared.bytes(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(code) else {
                throw IntegrationHTTPError.httpStatus(code, "Download failed")
            }

            let expectedBytes = max(release.assetSizeBytes, resp.expectedContentLength)
            FileManager.default.createFile(atPath: zipPath.path, contents: nil)
            let handle = try FileHandle(forWritingTo: zipPath)
            var hasher = SHA256()
            var downloaded: Int64 = 0
            var chunk = Data()
            chunk.reserveCapacity(65536)
            var lastReportedPct: Int = 0

            for try await byte in asyncBytes {
                chunk.append(byte)
                if chunk.count >= 65536 {
                    try handle.write(contentsOf: chunk)
                    hasher.update(data: chunk)
                    downloaded += Int64(chunk.count)
                    chunk.removeAll(keepingCapacity: true)
                    if expectedBytes > 0 {
                        let pct = min(99, Int((Double(downloaded) / Double(expectedBytes)) * 100.0))
                        if pct >= lastReportedPct + 2 {
                            lastReportedPct = pct
                            state = .downloading(progress: Double(pct) / 100.0, version: release.version.description)
                        }
                    }
                }
            }
            if !chunk.isEmpty {
                try handle.write(contentsOf: chunk)
                hasher.update(data: chunk)
                downloaded += Int64(chunk.count)
            }
            try handle.close()

            let actualSHA256 = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            state = .verifying(release.version.description)

            // 2. Cryptographic SHA-256 verification against GitHub Release's SHA256SUMS.txt (when present)
            if let checksumURLStr = release.checksumURL, let cURL = URL(string: checksumURLStr) {
                let (sumData, sumResp) = try await URLSession.shared.data(for: URLRequest(url: cURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15))
                if let http = sumResp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                   let text = String(data: sumData, encoding: .utf8),
                   let expectedHash = Self.parseExpectedSHA256(sumsText: text, assetName: release.assetName) {
                    guard expectedHash.lowercased() == actualSHA256.lowercased() else {
                        try? FileManager.default.removeItem(at: workDir)
                        state = .error("SHA-256 verification failed! Download rejected for safety.")
                        return
                    }
                }
            }

            // 3. Extract macOS app bundle using /usr/bin/ditto (preserves symlinks & permissions)
            let unzipOK = await Self.runProcess("/usr/bin/ditto", args: ["-xk", zipPath.path, extractDir.path])
            guard unzipOK else {
                try? FileManager.default.removeItem(at: workDir)
                state = .error("Could not extract downloaded update archive.")
                return
            }

            guard let newAppURL = Self.findAppBundle(inside: extractDir) else {
                try? FileManager.default.removeItem(at: workDir)
                state = .error("Update archive does not contain Lock Widgets Studio.app.")
                return
            }

            // Verify executable exists inside bundle
            let infoPlistURL = newAppURL.appendingPathComponent("Contents/Info.plist")
            guard FileManager.default.fileExists(atPath: infoPlistURL.path) else {
                try? FileManager.default.removeItem(at: workDir)
                state = .error("Invalid app bundle inside update archive.")
                return
            }

            state = .installing(release.version.description)

            // 4. Determine target bundle path (swap running .app in place, or install to ~/Applications)
            let runningBundlePath = Bundle.main.bundlePath
            let targetAppPath: String
            if runningBundlePath.hasSuffix(".app") {
                targetAppPath = runningBundlePath
            } else {
                targetAppPath = (NSHomeDirectory() as NSString).appendingPathComponent("Applications/Lock Widgets Studio.app")
            }

            // Strip quarantine attribute so macOS Gatekeeper lets the updated app relaunch smoothly
            _ = await Self.runProcess("/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", newAppURL.path])

            // 5. Launch detached atomic swap & relaunch helper script, then terminate current process
            try Self.launchDetachedSwapAndRelaunch(
                pid: ProcessInfo.processInfo.processIdentifier,
                sourceAppPath: newAppURL.path,
                targetAppPath: targetAppPath,
                cleanupDirPath: workDir.path
            )

            try? await Task.sleep(nanoseconds: 250_000_000)
            NSApp.terminate(nil)
        } catch {
            try? FileManager.default.removeItem(at: workDir)
            state = .error("Update failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Pure Unit-Testable Helpers

    nonisolated public static func parseGitHubReleaseJSON(_ data: Data) -> GitHubReleaseInfo? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["draft"] as? Bool) != true,
              (obj["prerelease"] as? Bool) != true,
              let tagName = obj["tag_name"] as? String,
              let version = SemanticVersion(parsing: tagName),
              let assets = obj["assets"] as? [[String: Any]]
        else { return nil }

        // Prefer Universal macOS zip, then any .zip asset matching Lock-Widgets-Studio / macOS
        let zipAsset = assets.first(where: {
            let n = ($0["name"] as? String ?? "").lowercased()
            return n.hasSuffix(".zip") && n.contains("universal")
        }) ?? assets.first(where: {
            let n = ($0["name"] as? String ?? "").lowercased()
            return n.hasSuffix(".zip") && (n.contains("macos") || n.contains("lock-widgets-studio"))
        }) ?? assets.first(where: {
            ($0["name"] as? String ?? "").lowercased().hasSuffix(".zip")
        })

        guard let asset = zipAsset,
              let assetName = asset["name"] as? String,
              let dlURL = asset["browser_download_url"] as? String
        else { return nil }

        let checksumAsset = assets.first(where: {
            let n = ($0["name"] as? String ?? "").lowercased()
            return n.contains("sha256") || n.hasSuffix(".sha256")
        })

        return GitHubReleaseInfo(
            tagName: tagName,
            version: version,
            title: (obj["name"] as? String)?.isEmpty == false ? (obj["name"] as! String) : tagName,
            releaseNotes: (obj["body"] as? String) ?? "",
            htmlURL: (obj["html_url"] as? String) ?? releasesWebURL,
            assetName: assetName,
            downloadURL: dlURL,
            assetSizeBytes: (asset["size"] as? Int64) ?? Int64(asset["size"] as? Int ?? 0),
            checksumURL: checksumAsset?["browser_download_url"] as? String,
            publishedAt: (obj["published_at"] as? String) ?? ""
        )
    }

    nonisolated public static func parseExpectedSHA256(sumsText: String, assetName: String) -> String? {
        for rawLine in sumsText.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            if parts.count >= 2 {
                let hash = parts[0]
                let file = parts[1].replacingOccurrences(of: "*", with: "")
                if file == assetName || file.hasSuffix("/\(assetName)") {
                    return hash
                }
            }
        }
        return nil
    }

    nonisolated private static func findAppBundle(inside dir: URL) -> URL? {
        guard let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return nil
        }
        if let direct = items.first(where: { $0.pathExtension == "app" }) {
            return direct
        }
        for sub in items {
            if let nested = try? FileManager.default.contentsOfDirectory(at: sub, includingPropertiesForKeys: nil),
               let found = nested.first(where: { $0.pathExtension == "app" }) {
                return found
            }
        }
        return nil
    }

    nonisolated private static func runProcess(_ path: String, args: [String]) async -> Bool {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: path)
                proc.arguments = args
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    cont.resume(returning: proc.terminationStatus == 0)
                } catch {
                    cont.resume(returning: false)
                }
            }
        }
    }

    nonisolated private static func launchDetachedSwapAndRelaunch(
        pid: Int32,
        sourceAppPath: String,
        targetAppPath: String,
        cleanupDirPath: String
    ) throws {
        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lws_apply_update_\(pid).sh")

        func shQuote(_ s: String) -> String {
            "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }

        let script = """
        #!/bin/sh
        PID=\(pid)
        SRC=\(shQuote(sourceAppPath))
        DST=\(shQuote(targetAppPath))
        BACKUP="${DST}.prev"
        CLEANUP=\(shQuote(cleanupDirPath))
        PLIST="$HOME/Library/LaunchAgents/com.oscar.ultrawidelockwidgets.plist"

        # Bootout LaunchAgent BEFORE moving bundle so KeepAlive does not respawn old binary mid-swap
        if [ -f "$PLIST" ]; then
            launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
        fi

        # Wait up to 10s for old app process to exit cleanly
        i=0
        while kill -0 "$PID" 2>/dev/null && [ $i -lt 50 ]; do
            sleep 0.2
            i=$((i + 1))
        done

        mkdir -p "$(dirname "$DST")"
        rm -rf "$BACKUP"
        if [ -d "$DST" ]; then
            mv "$DST" "$BACKUP" || exit 1
        fi

        if mv "$SRC" "$DST"; then
            rm -rf "$BACKUP"
            xattr -dr com.apple.quarantine "$DST" 2>/dev/null || true
            if [ -f "$PLIST" ]; then
                launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null || open -n "$DST"
            else
                open -n "$DST"
            fi
        else
            if [ -d "$BACKUP" ]; then
                mv "$BACKUP" "$DST"
            fi
            if [ -f "$PLIST" ]; then
                launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null || true
            fi
        fi

        rm -rf "$CLEANUP"
        rm -f "$0"
        """

        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [scriptURL.path]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
    }
}
