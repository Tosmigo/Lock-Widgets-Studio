import AppKit
import Foundation

struct SpotifyTrackState: Equatable {
    var isRunning: Bool = false
    var isPlaying: Bool = false
    var trackID: String = ""
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var artworkURL: String = ""
    var durationSeconds: Double = 0
    var positionSeconds: Double = 0
    var lastSyncDate: Date = Date()

    var hasTrack: Bool {
        !title.isEmpty
    }

    func interpolatedPosition(at now: Date) -> Double {
        guard durationSeconds > 0 else { return 0 }
        if !isPlaying {
            return min(durationSeconds, max(0, positionSeconds))
        }
        let elapsed = now.timeIntervalSince(lastSyncDate)
        return min(durationSeconds, max(0, positionSeconds + elapsed))
    }
}

/// Observes Spotify playback via DistributedNotificationCenter (`com.spotify.client.PlaybackStateChanged`),
/// queries initial/periodic state and executes playback/seek commands via AppleScript while Spotify is running,
/// and fetches album artwork with automatic Spotify oEmbed fallback + dominant color extraction.
final class SpotifyProvider {
    private var dncObserver: NSObjectProtocol?
    private var artworkCache: [String: (NSImage, DominantColorExtractor.AdaptivePalette)] = [:]
    private let appleScriptQueue = DispatchQueue(label: "com.oscar.ultrawidelockwidgets.spotify", qos: .utility)

    var onStateUpdate: ((SpotifyTrackState) -> Void)?
    var onArtworkReady: ((String, NSImage, DominantColorExtractor.AdaptivePalette) -> Void)?

    private var currentTrackID: String = ""

    init() {
        dncObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.handleNotification(notification)
        }
    }

    deinit {
        if let dncObserver {
            DistributedNotificationCenter.default().removeObserver(dncObserver)
        }
    }

    static func isSpotifyRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty
    }

    private func handleNotification(_ notification: Notification) {
        guard let info = notification.userInfo else {
            refreshViaAppleScript()
            return
        }

        let playerState = (info["Player State"] as? String ?? "").lowercased()
        if playerState == "stopped" {
            let stopped = SpotifyTrackState(isRunning: Self.isSpotifyRunning(), isPlaying: false)
            currentTrackID = ""
            onStateUpdate?(stopped)
            return
        }

        let title = info["Name"] as? String ?? ""
        let artist = info["Artist"] as? String ?? ""
        let album = info["Album"] as? String ?? ""
        let trackID = info["Track ID"] as? String ?? ""

        let rawDuration = (info["Duration"] as? NSNumber)?.doubleValue ?? 0
        let durationSeconds = rawDuration > 1800 ? rawDuration / 1000.0 : rawDuration
        let positionSeconds = (info["Playback Position"] as? NSNumber)?.doubleValue ?? 0

        let state = SpotifyTrackState(
            isRunning: true,
            isPlaying: playerState == "playing",
            trackID: trackID,
            title: title,
            artist: artist,
            album: album,
            artworkURL: "",
            durationSeconds: durationSeconds,
            positionSeconds: positionSeconds,
            lastSyncDate: Date()
        )

        onStateUpdate?(state)

        if !trackID.isEmpty {
            let changed = (trackID != currentTrackID)
            currentTrackID = trackID
            if changed || artworkCache[trackID] == nil {
                resolveArtwork(trackID: trackID, directArtworkURL: nil)
            }
        }
    }

    func refreshViaAppleScript() {
        guard Self.isSpotifyRunning() else {
            DispatchQueue.main.async { [weak self] in
                self?.currentTrackID = ""
                self?.onStateUpdate?(SpotifyTrackState(isRunning: false, isPlaying: false))
            }
            return
        }

        let script = """
        tell application "Spotify"
            set pState to player state as string
            if pState is "stopped" then
                return "STOPPED"
            end if
            set tName to name of current track
            set tArtist to artist of current track
            set tAlbum to album of current track
            set tID to id of current track
            set tArt to artwork url of current track
            set tDur to duration of current track
            set tPos to player position
            return pState & "\t" & tName & "\t" & tArtist & "\t" & tAlbum & "\t" & tID & "\t" & tArt & "\t" & (tDur as string) & "\t" & (tPos as string)
        end tell
        """

        appleScriptQueue.async { [weak self] in
            guard let self else { return }
            guard let output = Self.runOsascript(script) else { return }
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed == "STOPPED" || trimmed.isEmpty {
                DispatchQueue.main.async {
                    self.currentTrackID = ""
                    self.onStateUpdate?(SpotifyTrackState(isRunning: true, isPlaying: false))
                }
                return
            }

            let parts = trimmed.components(separatedBy: "\t")
            guard parts.count >= 8 else { return }

            let pState = parts[0].lowercased()
            let title = parts[1]
            let artist = parts[2]
            let album = parts[3]
            let trackID = parts[4]
            let artworkURL = parts[5]
            let rawDur = Double(parts[6].replacingOccurrences(of: ",", with: ".")) ?? 0
            let pos = Double(parts[7].replacingOccurrences(of: ",", with: ".")) ?? 0
            let durationSeconds = rawDur > 1800 ? rawDur / 1000.0 : rawDur

            let state = SpotifyTrackState(
                isRunning: true,
                isPlaying: pState == "playing",
                trackID: trackID,
                title: title,
                artist: artist,
                album: album,
                artworkURL: artworkURL,
                durationSeconds: durationSeconds,
                positionSeconds: pos,
                lastSyncDate: Date()
            )

            DispatchQueue.main.async {
                self.onStateUpdate?(state)
                if !trackID.isEmpty {
                    let needsArt = (trackID != self.currentTrackID) || (self.artworkCache[trackID] == nil)
                    self.currentTrackID = trackID
                    if needsArt {
                        self.resolveArtwork(trackID: trackID, directArtworkURL: artworkURL.isEmpty ? nil : artworkURL)
                    }
                }
            }
        }
    }

    func togglePlayPause() { runControlCommand("playpause") }
    func nextTrack() { runControlCommand("next track") }
    func previousTrack() { runControlCommand("previous track") }

    /// Seeks Spotify playback to an exact position in seconds.
    func seek(to seconds: Double) {
        guard Self.isSpotifyRunning() else { return }
        let clamped = max(0, seconds)
        let cmd = String(format: "set player position to %.2f", clamped)
        appleScriptQueue.async { [weak self] in
            _ = Self.runOsascript("tell application \"Spotify\" to \(cmd)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self?.refreshViaAppleScript()
            }
        }
    }

    private func runControlCommand(_ command: String) {
        guard Self.isSpotifyRunning() else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Spotify.app"))
            return
        }
        appleScriptQueue.async { [weak self] in
            _ = Self.runOsascript("tell application \"Spotify\" to \(command)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self?.refreshViaAppleScript()
            }
        }
    }

    private func resolveArtwork(trackID: String, directArtworkURL: String?) {
        if let cached = artworkCache[trackID] {
            onArtworkReady?(trackID, cached.0, cached.1)
            return
        }

        Task { [weak self] in
            guard let self else { return }
            var finalURLString = directArtworkURL

            if finalURLString == nil || finalURLString?.isEmpty == true {
                finalURLString = await Self.fetchOEmbedArtworkURL(trackID: trackID)
            }

            guard let urlStr = finalURLString, let url = URL(string: urlStr) else { return }
            var req = URLRequest(url: url)
            req.timeoutInterval = 10

            guard let (data, _) = try? await URLSession.shared.data(for: req) else { return }

            await MainActor.run {
                guard let image = NSImage(data: data) else { return }
                let palette = DominantColorExtractor.extract(from: image)
                if self.artworkCache.count > 40 {
                    self.artworkCache.removeAll()
                }
                self.artworkCache[trackID] = (image, palette)
                self.onArtworkReady?(trackID, image, palette)
            }
        }
    }

    private static func fetchOEmbedArtworkURL(trackID: String) async -> String? {
        let cleanID: String
        if trackID.hasPrefix("spotify:track:") {
            cleanID = String(trackID.dropFirst("spotify:track:".count))
        } else if trackID.hasPrefix("spotify:episode:") {
            let ep = String(trackID.dropFirst("spotify:episode:".count))
            guard let url = URL(string: "https://open.spotify.com/oembed?url=https://open.spotify.com/episode/\(ep)") else { return nil }
            return await fetchThumbnail(from: url)
        } else {
            return nil
        }
        guard let url = URL(string: "https://open.spotify.com/oembed?url=https://open.spotify.com/track/\(cleanID)") else {
            return nil
        }
        return await fetchThumbnail(from: url)
    }

    private static func fetchThumbnail(from url: URL) async -> String? {
        struct OEmbed: Decodable { let thumbnail_url: String? }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let parsed = try? JSONDecoder().decode(OEmbed.self, from: data)
        else { return nil }
        return parsed.thumbnail_url
    }

    private static func runOsascript(_ source: String) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", source]
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}
