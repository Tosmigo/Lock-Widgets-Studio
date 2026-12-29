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

    @Published public var state: AutoUpdateState = .idle
    @Published public var latestRelease: GitHubReleaseInfo? = nil
    @Published public var lastCheckedAt: Date? = nil

    public var currentVersionString: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "3.1.0"
    }

    public var currentVersion: SemanticVersion {
        SemanticVersion(parsing: currentVersionString) ?? SemanticVersion(3, 1, 0)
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

    private var periodicTimer: Timer?
    private var initialCheckTask: Task<Void, Never>?
    private var prefsProvider: (() -> (autoCheck: Bool, autoInstall: Bool, skippedVersion: String))?

    public init() {}

    deinit {
        periodicTimer?.invalidate()
        initialCheckTask?.cancel()
    }

    public func startBackgroundChecks(
        prefs: @escaping () -> (autoCheck: Bool, autoInstall: Bool, skippedVersion: String)
    ) {
        self.prefsProvider = prefs
        periodicTimer?.invalidate()
        initialCheckTask?.cancel()

        // Gentle startup check 15s after launch so startup stays instant
        initialCheckTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled, let self else { return }
            let p = prefs()
            if p.autoCheck {
                await self.checkForUpdates(userInitiated: false, autoInstallIfAllowed: p.autoInstall, skippedVersion: p.skippedVersion)
            }
        }

        // Periodic background check every 6 hours
        periodicTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                let p = strongSelf.prefsProvider?() ?? (autoCheck: true, autoInstall: false, skippedVersion: "")
                if p.autoCheck {
                    await strongSelf.checkForUpdates(userInitiated: false, autoInstallIfAllowed: p.autoInstall, skippedVersion: p.skippedVersion)
                }
            }
        }
    }

    public func stop() {
        periodicTimer?.invalidate()
        periodicTimer = nil
        initialCheckTask?.cancel()
        initialCheckTask = nil
    }

    public func checkForUpdates(
        userInitiated: Bool,
        autoInstallIfAllowed: Bool = false,
        skippedVersion: String = ""
    ) async {
        guard !isBusy else { return }
        state = .checking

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
                lastCheckedAt = Date()
                state = .upToDate(Date())
                return
            }

            guard (200...299).contains(statusCode) else {
                if userInitiated {
                    state = .error("GitHub API returned HTTP \(statusCode)")
                } else {
                    state = .idle
                }
                return
            }

            guard let release = Self.parseGitHubReleaseJSON(data) else {
                if userInitiated {
                    state = .error("No installable macOS release zip found yet.")
                } else {
                    state = .upToDate(Date())
                }
                return
            }

            lastCheckedAt = Date()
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
            }
        } catch {
            if userInitiated {
                state = .error("Update check failed: \(error.localizedDescription)")
            } else {
                state = .idle
            }
        }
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
                launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
                launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null || open -n "$DST"
            else
                open -n "$DST"
            fi
        else
            if [ -d "$BACKUP" ]; then
                mv "$BACKUP" "$DST"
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
