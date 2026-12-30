import AppKit
import Foundation
import Network

// MARK: - Category 3: Media, Entertainment & Gaming

// 3A. Native Apple Music Provider (Music.app DistributedNotification + AppleScript)

@MainActor
final class AppleMusicProvider: ObservableObject {
    @Published var trackTitle: String = ""
    @Published var artist: String = ""
    @Published var album: String = ""
    @Published var isPlaying: Bool = false
    @Published var duration: Double = 0
    @Published var position: Double = 0
    @Published var isRunning: Bool = false

    private var observer: NSObjectProtocol?

    init() {
        observer = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.Music.playerInfo"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            let info = note.userInfo ?? [:]
            let name = info["Name"] as? String ?? ""
            let artist = info["Artist"] as? String ?? ""
            let album = info["Album"] as? String ?? ""
            let state = (info["Player State"] as? String ?? "").lowercased()
            let totalMs = (info["Total Time"] as? Double) ?? 0
            Task { @MainActor in
                guard let self else { return }
                self.isRunning = (state != "stopped")
                self.trackTitle = name
                self.artist = artist
                self.album = album
                self.isPlaying = (state == "playing")
                if totalMs > 0 { self.duration = totalMs / 1000.0 }
            }
        }
    }

    deinit {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
    }

    func refresh() {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else {
            if isRunning || isPlaying {
                isRunning = false
                isPlaying = false
            }
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let script = """
            tell application "Music"
                set ps to (player state as string)
                if ps is "stopped" then return "STOPPED"
                set tName to name of current track
                set tArtist to artist of current track
                set tAlbum to album of current track
                set tDur to duration of current track
                set tPos to player position
                return ps & "||" & tName & "||" & tArtist & "||" & tAlbum & "||" & (tDur as string) & "||" & (tPos as string)
            end tell
            """
            var err: NSDictionary?
            let out = (NSAppleScript(source: script)?.executeAndReturnError(&err).stringValue ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard err == nil else { return }
            let ref = self
            DispatchQueue.main.async {
                guard let strongSelf = ref else { return }
                if out == "NOT_RUNNING" || out == "STOPPED" || out.isEmpty {
                    if strongSelf.isRunning { strongSelf.isRunning = false }
                    if strongSelf.isPlaying { strongSelf.isPlaying = false }
                    return
                }
                let p = out.components(separatedBy: "||")
                if p.count >= 6 {
                    let playing = (p[0].lowercased() == "playing")
                    let title = p[1]
                    let artist = p[2]
                    let album = p[3]
                    let dur = Double(p[4].replacingOccurrences(of: ",", with: ".")) ?? 0
                    let pos = Double(p[5].replacingOccurrences(of: ",", with: ".")) ?? 0
                    if !strongSelf.isRunning { strongSelf.isRunning = true }
                    if strongSelf.isPlaying != playing { strongSelf.isPlaying = playing }
                    if strongSelf.trackTitle != title { strongSelf.trackTitle = title }
                    if strongSelf.artist != artist { strongSelf.artist = artist }
                    if strongSelf.album != album { strongSelf.album = album }
                    if abs(strongSelf.duration - dur) > 0.5 { strongSelf.duration = dur }
                    if abs(strongSelf.position - pos) > 1.5 { strongSelf.position = pos }
                }
            }
        }
    }

    func command(_ appleScriptVerb: String) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var err: NSDictionary?
            _ = NSAppleScript(source: "tell application \"Music\" to \(appleScriptVerb)")?.executeAndReturnError(&err)
            let ref = self
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { ref?.refresh() }
        }
    }
}

// 3B. Media Servers (Plex, Tautulli, Jellyfin, Emby, Audiobookshelf)

public enum MediaServerProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "plex" : widget.settings.serviceProvider
        switch svc {
        case "plex":
            let cred = config.credential(for: "plex")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Plex", symbol: "play.tv.fill", hint: "Set Plex Server URL & X-Plex-Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "\(base)/status/sessions?X-Plex-Token=\(cred.apiKey)",
                    headers: ["Accept": "application/json"]
                ) as? [String: Any]
                let mc = obj?["MediaContainer"] as? [String: Any]
                let count = mc?["size"] as? Int ?? 0
                let videos = (mc?["Metadata"] as? [[String: Any]]) ?? []
                let rows = videos.prefix(5).map { v in
                    let title = v["title"] as? String ?? "Stream"
                    let user = (v["User"] as? [String: Any])?["title"] as? String ?? ""
                    let state = (v["Player"] as? [String: Any])?["state"] as? String ?? "playing"
                    return IntegrationRowItem(title: title, subtitle: user, badge: state.uppercased(), colorHex: "#E5A00D")
                }
                return IntegrationCardSnapshot(serviceName: "Plex", sfSymbol: "play.tv.fill", accentHex: "#E5A00D", headline: "\(count) Active Stream\(count == 1 ? "" : "s")", badge: count > 0 ? "LIVE" : "IDLE", isActiveHighlight: count > 0, rows: rows)
            } catch {
                return .failed(service: "Plex", symbol: "play.tv.fill", error: error.localizedDescription)
            }

        case "tautulli":
            let cred = config.credential(for: "tautulli")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Tautulli", symbol: "tv.fill", hint: "Set Tautulli URL & API Key in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/api/v2?apikey=\(cred.apiKey)&cmd=get_activity") as? [String: Any]
                let data = (obj?["response"] as? [String: Any])?["data"] as? [String: Any]
                let count = data?["stream_count"] as? String ?? "\(data?["stream_count"] as? Int ?? 0)"
                let bw = data?["total_bandwidth"] as? Int ?? 0
                let sessions = (data?["sessions"] as? [[String: Any]]) ?? []
                let rows = sessions.prefix(5).map { s in
                    IntegrationRowItem(title: s["full_title"] as? String ?? "Stream", subtitle: s["friendly_name"] as? String ?? "", badge: "\(s["progress_percent"] as? String ?? "0")%", colorHex: "#F59E0B")
                }
                return IntegrationCardSnapshot(serviceName: "Tautulli", sfSymbol: "tv.fill", accentHex: "#F59E0B", headline: "\(count) Watching", subheadline: "\(bw / 1000) Mbps bandwidth", isActiveHighlight: !sessions.isEmpty, rows: rows)
            } catch {
                return .failed(service: "Tautulli", symbol: "tv.fill", error: error.localizedDescription)
            }

        case "jellyfin", "emby":
            let cred = config.credential(for: svc)
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: svc.capitalized, symbol: "play.tv.fill", hint: "Set \(svc.capitalized) URL & API Key in Settings")
            }
            do {
                let arr = try await IntegrationHTTP.getJSON(url: "\(base)/Sessions", headers: ["X-Emby-Token": cred.apiKey]) as? [[String: Any]] ?? []
                let active = arr.filter { $0["NowPlayingItem"] != nil }
                let rows = active.prefix(5).map { s in
                    let item = s["NowPlayingItem"] as? [String: Any]
                    return IntegrationRowItem(title: item?["Name"] as? String ?? "Playing", subtitle: s["UserName"] as? String ?? "", badge: "LIVE", colorHex: "#A855F7")
                }
                return IntegrationCardSnapshot(serviceName: svc.capitalized, sfSymbol: "play.tv.fill", accentHex: "#A855F7", headline: "\(active.count) Active Stream\(active.count == 1 ? "" : "s")", isActiveHighlight: !active.isEmpty, rows: rows)
            } catch {
                return .failed(service: svc.capitalized, symbol: "play.tv.fill", error: error.localizedDescription)
            }

        case "audiobookshelf":
            let cred = config.credential(for: "audiobookshelf")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Audiobookshelf", symbol: "headphones", hint: "Set Audiobookshelf URL & API Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/api/me/items-in-progress", headers: ["Authorization": "Bearer \(cred.apiKey)"]) as? [String: Any]
                let items = (obj?["libraryItems"] as? [[String: Any]]) ?? []
                let rows = items.prefix(5).map { it in
                    let meta = ((it["media"] as? [String: Any])?["metadata"] as? [String: Any])
                    return IntegrationRowItem(title: meta?["title"] as? String ?? "Audiobook", subtitle: meta?["authorName"] as? String ?? "", colorHex: "#F59E0B")
                }
                return IntegrationCardSnapshot(serviceName: "Audiobookshelf", sfSymbol: "headphones", accentHex: "#F59E0B", headline: "\(items.count) In Progress", rows: rows)
            } catch {
                return .failed(service: "Audiobookshelf", symbol: "headphones", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Media Server", symbol: "play.tv.fill", hint: "Configure Plex, Tautulli, Jellyfin or Emby in Settings")
        }
    }
}

// 3C. Entertainment Tracker (Twitch, YouTube, Trakt, Letterboxd RSS, Last.fm)

public enum EntertainmentProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "letterboxd" : widget.settings.serviceProvider
        switch svc {
        case "letterboxd":
            let user = (widget.settings.serviceQuery.isEmpty ? config.credential(for: "letterboxd").username : widget.settings.serviceQuery).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !user.isEmpty else {
                return .needsSetup(service: "Letterboxd", symbol: "film.fill", hint: "Enter any Letterboxd username in Inspector (zero API key!)")
            }
            do {
                let (data, _) = try await IntegrationHTTP.requestData(url: "https://letterboxd.com/\(user)/rss/")
                let items = RSSFeedProvider.parseFeed(data: data, maxItems: 5)
                let rows = items.map { IntegrationRowItem(title: $0.title, subtitle: $0.pubDate, colorHex: "#00E054", openURL: $0.link) }
                return IntegrationCardSnapshot(serviceName: "Letterboxd • @\(user)", sfSymbol: "film.fill", accentHex: "#00E054", headline: "\(rows.count) Recent Films", rows: rows)
            } catch {
                return .failed(service: "Letterboxd", symbol: "film.fill", error: error.localizedDescription)
            }

        case "lastfm":
            let cred = config.credential(for: "lastfm")
            let user = widget.settings.serviceQuery.isEmpty ? cred.username : widget.settings.serviceQuery
            guard !cred.apiKey.isEmpty, !user.isEmpty else {
                return .needsSetup(service: "Last.fm", symbol: "waveform", hint: "Set Last.fm API Key & Username in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://ws.audioscrobbler.com/2.0/?method=user.getrecenttracks&user=\(user)&api_key=\(cred.apiKey)&format=json&limit=5") as? [String: Any]
                let tracks = ((obj?["recenttracks"] as? [String: Any])?["track"] as? [[String: Any]]) ?? []
                let rows = tracks.prefix(5).map { t in
                    let name = t["name"] as? String ?? ""
                    let artist = (t["artist"] as? [String: Any])?["#text"] as? String ?? ""
                    let nowPlaying = ((t["@attr"] as? [String: Any])?["nowplaying"] as? String) == "true"
                    return IntegrationRowItem(title: name, subtitle: artist, badge: nowPlaying ? "NOW" : "", colorHex: "#D51007")
                }
                return IntegrationCardSnapshot(serviceName: "Last.fm • \(user)", sfSymbol: "waveform", accentHex: "#D51007", headline: rows.first?.title ?? "No scrobbles", rows: rows)
            } catch {
                return .failed(service: "Last.fm", symbol: "waveform", error: error.localizedDescription)
            }

        case "twitch":
            let cred = config.credential(for: "twitch")
            guard !cred.apiKey.isEmpty, !cred.extra.isEmpty else {
                return .needsSetup(service: "Twitch", symbol: "video.badge.waveform.fill", hint: "Set Twitch OAuth Token & Client ID in Settings")
            }
            let logins = (widget.settings.serviceQuery.isEmpty ? cred.username : widget.settings.serviceQuery)
                .split(separator: ",").map { "user_login=\($0.trimmingCharacters(in: .whitespaces))" }.joined(separator: "&")
            let queryStr = logins.isEmpty ? "first=5" : logins
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "https://api.twitch.tv/helix/streams?\(queryStr)",
                    headers: ["Authorization": "Bearer \(cred.apiKey)", "Client-Id": cred.extra]
                ) as? [String: Any]
                let streams = (obj?["data"] as? [[String: Any]]) ?? []
                let rows = streams.prefix(5).map { s in
                    IntegrationRowItem(title: s["user_name"] as? String ?? "", subtitle: s["game_name"] as? String ?? "", badge: "\(s["viewer_count"] as? Int ?? 0) 👁", colorHex: "#9146FF")
                }
                return IntegrationCardSnapshot(serviceName: "Twitch Live", sfSymbol: "video.badge.waveform.fill", accentHex: "#9146FF", headline: "\(streams.count) Live Now", isActiveHighlight: !streams.isEmpty, rows: rows)
            } catch {
                return .failed(service: "Twitch", symbol: "video.badge.waveform.fill", error: error.localizedDescription)
            }

        case "trakt":
            let cred = config.credential(for: "trakt")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Trakt", symbol: "tv.and.mediabox", hint: "Add Trakt Client ID in Settings")
            }
            do {
                let arr = try await IntegrationHTTP.getJSON(
                    url: "https://api.trakt.tv/shows/trending?limit=5",
                    headers: ["trakt-api-version": "2", "trakt-api-key": cred.apiKey]
                ) as? [[String: Any]] ?? []
                let rows = arr.map { item in
                    let show = item["show"] as? [String: Any]
                    return IntegrationRowItem(title: show?["title"] as? String ?? "Show", subtitle: "\(show?["year"] as? Int ?? 0)", badge: "\(item["watchers"] as? Int ?? 0) 👁", colorHex: "#ED1C24")
                }
                return IntegrationCardSnapshot(serviceName: "Trakt", sfSymbol: "tv.and.mediabox", accentHex: "#ED1C24", headline: "Trending Shows", rows: rows)
            } catch {
                return .failed(service: "Trakt", symbol: "tv.and.mediabox", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Entertainment", symbol: "sparkles.tv.fill", hint: "Pick Letterboxd (free), Last.fm, Twitch or Trakt")
        }
    }
}

// 3D. Gaming Hub (Pure-Swift Minecraft Java SLP TCP Port 25565 + Steam + Riot + Generic TCP Ping)

public enum GamingProvider {
    public struct MinecraftServerStatus: Equatable {
        public let host: String
        public let versionName: String
        public let onlinePlayers: Int
        public let maxPlayers: Int
        public let motd: String
        public let latencyMs: Int
    }

    // Pure-Swift VarInt framing for Minecraft Java Server List Ping (Unit-Testable!)
    public static func encodeVarInt(_ value: Int) -> Data {
        var v = UInt32(bitPattern: Int32(value))
        var out = Data()
        repeat {
            var temp = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 { temp |= 0x80 }
            out.append(temp)
        } while v != 0
        return out
    }

    public static func decodeVarInt(_ data: Data, startingAt offset: Int) -> (value: Int, nextOffset: Int)? {
        var numRead = 0
        var result = 0
        var idx = offset
        while idx < data.count {
            let read = Int(data[idx])
            result |= (read & 0x7F) << (7 * numRead)
            idx += 1
            numRead += 1
            if numRead > 5 { return nil }
            if (read & 0x80) == 0 {
                return (result, idx)
            }
        }
        return nil
    }

    public static func buildMinecraftHandshakeAndStatus(host: String, port: UInt16) -> Data {
        var body = Data()
        body.append(encodeVarInt(0x00)) // Handshake packet ID
        body.append(encodeVarInt(763))  // Protocol 1.20+ (accepted by virtually all servers)
        let hostData = Data(host.utf8)
        body.append(encodeVarInt(hostData.count))
        body.append(hostData)
        body.append(UInt8((port >> 8) & 0xFF))
        body.append(UInt8(port & 0xFF))
        body.append(encodeVarInt(1))    // Next state: 1 = Status

        var packet = encodeVarInt(body.count)
        packet.append(body)
        // Status Request packet: length=1, packetID=0x00
        packet.append(Data([0x01, 0x00]))
        return packet
    }

    public static func parseMinecraftStatusJSON(_ data: Data, host: String, latencyMs: Int) -> MinecraftServerStatus? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let version = (obj["version"] as? [String: Any])?["name"] as? String ?? "Java"
        let players = obj["players"] as? [String: Any]
        let online = players?["online"] as? Int ?? 0
        let maxP = players?["max"] as? Int ?? 0
        let motd: String = {
            if let s = obj["description"] as? String { return s }
            if let d = obj["description"] as? [String: Any] {
                if let t = d["text"] as? String, !t.isEmpty { return t }
                if let extra = d["extra"] as? [[String: Any]] {
                    return extra.compactMap { $0["text"] as? String }.joined()
                }
            }
            return "Online"
        }()
        return MinecraftServerStatus(host: host, versionName: version, onlinePlayers: online, maxPlayers: maxP, motd: motd.trimmingCharacters(in: .whitespacesAndNewlines), latencyMs: latencyMs)
    }

    public static func pingMinecraftServer(hostPort: String) async throws -> MinecraftServerStatus {
        let parts = hostPort.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", maxSplits: 1)
        let host = String(parts.first ?? "mc.hypixel.net")
        let port = UInt16(parts.count > 1 ? String(parts[1]) : "25565") ?? 25565
        let startTime = CFAbsoluteTimeGetCurrent()

        return try await withCheckedThrowingContinuation { cont in
            let queue = DispatchQueue(label: "com.oscar.lockwidgetsstudio.mcping", qos: .utility)
            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                cont.resume(throwing: IntegrationHTTPError.invalidURL(hostPort))
                return
            }
            let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            var buffer = Data()
            var finished = false

            func finish(_ result: Result<MinecraftServerStatus, Error>) {
                guard !finished else { return }
                finished = true
                conn.cancel()
                cont.resume(with: result)
            }

            queue.asyncAfter(deadline: .now() + 6.0) {
                finish(.failure(IntegrationHTTPError.httpStatus(408, "Minecraft ping timed out")))
            }

            func readMore() {
                conn.receive(minimumIncompleteLength: 1, maximumLength: 32768) { data, _, isComplete, err in
                    if let err { finish(.failure(err)); return }
                    if let data { buffer.append(data) }
                    if let (pktLen, afterLen) = decodeVarInt(buffer, startingAt: 0),
                       buffer.count >= afterLen + pktLen,
                       let (pktID, afterID) = decodeVarInt(buffer, startingAt: afterLen),
                       pktID == 0,
                       let (strLen, strStart) = decodeVarInt(buffer, startingAt: afterID),
                       buffer.count >= strStart + strLen {
                        let jsonData = buffer.subdata(in: strStart..<(strStart + strLen))
                        let ms = Int((CFAbsoluteTimeGetCurrent() - startTime) * 1000)
                        if let parsed = parseMinecraftStatusJSON(jsonData, host: host, latencyMs: ms) {
                            finish(.success(parsed))
                        } else {
                            finish(.failure(IntegrationHTTPError.invalidJSON))
                        }
                        return
                    }
                    if isComplete {
                        finish(.failure(IntegrationHTTPError.httpStatus(502, "Incomplete SLP reply")))
                    } else {
                        readMore()
                    }
                }
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let reqData = buildMinecraftHandshakeAndStatus(host: host, port: port)
                    conn.send(content: reqData, completion: .contentProcessed { err in
                        if let err { finish(.failure(err)) } else { readMore() }
                    })
                case .failed(let err):
                    finish(.failure(err))
                default:
                    break
                }
            }
            conn.start(queue: queue)
        }
    }

    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "minecraft" : widget.settings.serviceProvider
        switch svc {
        case "minecraft":
            let target = widget.settings.serviceQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "mc.hypixel.net:25565"
                : widget.settings.serviceQuery
            do {
                let st = try await pingMinecraftServer(hostPort: target)
                return IntegrationCardSnapshot(
                    serviceName: "Minecraft • \(st.host)",
                    sfSymbol: "gamecontroller.fill",
                    accentHex: "#22C55E",
                    headline: "\(st.onlinePlayers) / \(st.maxPlayers) Players",
                    subheadline: st.motd.isEmpty ? st.versionName : st.motd,
                    badge: "\(st.latencyMs) ms",
                    progress: st.maxPlayers > 0 ? min(1.0, Double(st.onlinePlayers) / Double(st.maxPlayers)) : nil,
                    isActiveHighlight: st.onlinePlayers > 0,
                    metrics: [
                        .init(label: "Online", value: "\(st.onlinePlayers)", colorHex: "#22C55E"),
                        .init(label: "Ping", value: "\(st.latencyMs) ms"),
                        .init(label: "Version", value: st.versionName)
                    ]
                )
            } catch {
                return .failed(service: "Minecraft Server", symbol: "gamecontroller.fill", error: error.localizedDescription)
            }

        case "steam":
            let cred = config.credential(for: "steam")
            let steamID = widget.settings.serviceQuery.isEmpty ? cred.username : widget.settings.serviceQuery
            guard !cred.apiKey.isEmpty, !steamID.isEmpty else {
                return .needsSetup(service: "Steam", symbol: "gamecontroller.fill", hint: "Set Steam Web API Key & 64-bit SteamID in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://api.steampowered.com/IPlayerService/GetRecentlyPlayedGames/v1/?key=\(cred.apiKey)&steamid=\(steamID)&count=5") as? [String: Any]
                let games = ((obj?["response"] as? [String: Any])?["games"] as? [[String: Any]]) ?? []
                let rows = games.map { g in
                    let mins2w = g["playtime_2weeks"] as? Int ?? 0
                    return IntegrationRowItem(title: g["name"] as? String ?? "Game", value: String(format: "%.1fh (2w)", Double(mins2w) / 60.0), colorHex: "#66C0F4")
                }
                return IntegrationCardSnapshot(serviceName: "Steam", sfSymbol: "gamecontroller.fill", accentHex: "#66C0F4", headline: "\(games.count) Recent Games", rows: rows)
            } catch {
                return .failed(service: "Steam", symbol: "gamecontroller.fill", error: error.localizedDescription)
            }

        case "riot":
            let cred = config.credential(for: "riot")
            guard !cred.apiKey.isEmpty, !cred.username.isEmpty else {
                return .needsSetup(service: "Riot Games", symbol: "shield.fill", hint: "Set Riot API Key & Riot ID (Name#Tag) in Settings")
            }
            let parts = cred.username.split(separator: "#", maxSplits: 1).map(String.init)
            guard parts.count == 2 else {
                return .needsSetup(service: "Riot Games", symbol: "shield.fill", hint: "Format Riot ID as Name#Tag")
            }
            let n = parts[0].addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? parts[0]
            let t = parts[1].addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? parts[1]
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "https://europe.api.riotgames.com/riot/account/v1/accounts/by-riot-id/\(n)/\(t)",
                    headers: ["X-Riot-Token": cred.apiKey]
                ) as? [String: Any]
                let gn = obj?["gameName"] as? String ?? parts[0]
                return IntegrationCardSnapshot(serviceName: "Riot Games", sfSymbol: "shield.fill", accentHex: "#EB0029", headline: "\(gn)#\(parts[1])", subheadline: "Account verified", badge: "EUW")
            } catch {
                return .failed(service: "Riot Games", symbol: "shield.fill", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Gaming Hub", symbol: "gamecontroller.fill", hint: "Use Minecraft (zero key), Steam or Riot")
        }
    }
}
