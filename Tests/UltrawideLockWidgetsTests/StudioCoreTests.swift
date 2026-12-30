import Foundation
import SwiftUI
import XCTest
@testable import UltrawideStudioKit

final class StudioCoreTests: XCTestCase {

    func testV1ToV3ConfigMigrationPreservesNotionTokenAndSettings() throws {
        let v1JSON = """
        {
          "columnWidth": 382,
          "edgeMarginBottom": 28,
          "edgeMarginX": 28,
          "glassBackgroundOpacity": 0.56,
          "glassTintStrength": 0.22,
          "maxCalendarEvents": 5,
          "notionDatabases": [],
          "notionToken": "ntn_test_secret_token_preserved",
          "showOnDesktopWhenUnlocked": true,
          "showSeconds": true,
          "targetDisplayName": "LG ULTRAWIDE",
          "temperatureUnit": "C",
          "todos": [
            {
              "createdAt": "2026-12-19T11:43:30Z",
              "id": "1203B06E-136E-4810-858D-B7879453AD8C",
              "isCompleted": true,
              "title": "Existing Task"
            }
          ],
          "use24HourClock": true,
          "weatherCity": "Madrid",
          "weatherLatitude": 40.4168,
          "weatherLongitude": -3.7038
        }
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let migrated = try decoder.decode(AppConfig.self, from: Data(v1JSON.utf8))

        XCTAssertEqual(migrated.schemaVersion, 3)
        XCTAssertEqual(migrated.notionToken, "ntn_test_secret_token_preserved")
        XCTAssertEqual(migrated.todos.count, 1)
        XCTAssertEqual(migrated.todos[0].title, "Existing Task")
        XCTAssertEqual(migrated.profiles.count, 1)
        XCTAssertEqual(migrated.activeProfile.widgets.count, 6)
        XCTAssertEqual(migrated.activeProfile.globalTheme.backgroundOpacity, 0.56, accuracy: 0.001)
        let weatherWidget = migrated.activeProfile.widgets.first { $0.kind == .weather }
        XCTAssertEqual(weatherWidget?.settings.weatherCity, "Madrid")
        let notionWidget = migrated.activeProfile.widgets.first { $0.kind == .notionCalendar }
        XCTAssertEqual(notionWidget?.settings.maxEvents, 5)
    }

    func testV2ToV3MigrationPreservesCredentialsAndAddsV3Defaults() throws {
        let v2JSON = """
        {
          "schemaVersion": 2,
          "activeProfileID": "11111111-1111-1111-1111-111111111111",
          "profiles": [{
            "id": "11111111-1111-1111-1111-111111111111",
            "name": "My Studio",
            "globalTheme": {"useGlobalTheme": false, "backgroundOpacity": 0.44},
            "widgets": [{
              "id": "22222222-2222-2222-2222-222222222222",
              "kind": "clock",
              "x": 28, "y": 28, "width": 382, "height": 112
            }]
          }],
          "spotifyClientID": "cid_123",
          "spotifyAccessToken": "tok_abc",
          "bambuCloudToken": "bambu_tok"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let migrated = try decoder.decode(AppConfig.self, from: Data(v2JSON.utf8))
        XCTAssertEqual(migrated.schemaVersion, 3)
        XCTAssertEqual(migrated.spotifyClientID, "cid_123")
        XCTAssertEqual(migrated.spotifyAccessToken, "tok_abc")
        XCTAssertEqual(migrated.bambuCloudToken, "bambu_tok")
        XCTAssertEqual(migrated.webhookPort, 43822)
        XCTAssertEqual(migrated.activeProfile.widgets[0].style.colorSource, .auto)
        XCTAssertEqual(migrated.activeProfile.widgets[0].style.redactOnLockScreen, false)
    }

    func testThemeEnginePerWidgetSpotifySongColorOverride() {
        var global = BoxStyle()
        global.backgroundOpacity = 0.50
        global.colorSource = .auto

        var clockWidget = WidgetInstance(kind: .clock, x: 28, y: 28)
        clockWidget.style.useGlobalTheme = true
        clockWidget.style.colorSource = .spotifySong
        clockWidget.style.redactOnLockScreen = true
        clockWidget.style.hideHeader = true

        let resolved = ThemeEngine.resolvedStyle(for: clockWidget, globalTheme: global)
        XCTAssertEqual(resolved.backgroundOpacity, 0.50, accuracy: 0.001)
        XCTAssertEqual(resolved.colorSource, .spotifySong)
        XCTAssertTrue(resolved.redactOnLockScreen)
        XCTAssertTrue(resolved.hideHeader)
    }

    func testBambuCoverInvalidationLogic() {
        XCTAssertTrue(BambuLabProvider.shouldInvalidateCover(oldSubtask: "benchy.3mf", newSubtask: "vase.3mf", oldState: "RUNNING", newState: "RUNNING"))
        XCTAssertTrue(BambuLabProvider.shouldInvalidateCover(oldSubtask: "vase.3mf", newSubtask: "vase.3mf", oldState: "IDLE", newState: "PREPARE"))
        XCTAssertTrue(BambuLabProvider.shouldInvalidateCover(oldSubtask: "vase.3mf", newSubtask: "vase.3mf", oldState: "RUNNING", newState: "FINISH"))
        XCTAssertFalse(BambuLabProvider.shouldInvalidateCover(oldSubtask: "vase.3mf", newSubtask: "vase.3mf", oldState: "RUNNING", newState: "RUNNING"))
    }

    func testICalRFC5545ParserWithLineUnfolding() {
        let now = Date()
        let cal = Calendar(identifier: .gregorian)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: now)!
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyyMMdd"
        let dayStr = df.string(from: tomorrow)

        let ics = """
        BEGIN:VCALENDAR\r
        X-WR-CALNAME:Oscar Personal\r
        BEGIN:VEVENT\r
        UID:evt-101\r
        SUMMARY:Orchestra Rehearsal\r
         at Auditorio Nacional\r
        LOCATION:Madrid\\, Spain\r
        DTSTART:\(dayStr)T180000Z\r
        DTEND:\(dayStr)T200000Z\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:evt-allday\r
        SUMMARY:All Day Holiday\r
        DTSTART;VALUE=DATE:\(dayStr)\r
        END:VEVENT\r
        END:VCALENDAR
        """

        let events = ICalFeedProvider.parseICS(ics, referenceNow: now)
        XCTAssertEqual(events.count, 2)
        let rehearsal = events.first { $0.id == "evt-101" }
        XCTAssertEqual(rehearsal?.title, "Orchestra Rehearsalat Auditorio Nacional")
        XCTAssertTrue(rehearsal?.databaseTitle.contains("Madrid, Spain") == true)
        XCTAssertEqual(rehearsal?.isAllDay, false)

        let holiday = events.first { $0.id == "evt-allday" }
        XCTAssertEqual(holiday?.isAllDay, true)
    }

    func testWebhookHTTPAndPayloadParser() {
        let jsonBody = #"{"title":"n8n Deploy","value":"v3.0 Live","subtitle":"All checks green","badge":"OK","progress":85,"metrics":{"Build":"14s","Host":"Studio"}}"#
        let rawHTTP = "POST /hook/1203B06E-136E-4810-858D-B7879453AD8C HTTP/1.1\r\nHost: localhost:43822\r\nAuthorization: Bearer tok123\r\n\r\n\(jsonBody)"
        let req = WebhookReceiverServer.parseHTTPRequest(Data(rawHTTP.utf8))
        XCTAssertEqual(req.method, "POST")
        XCTAssertEqual(req.path, "/hook/1203B06E-136E-4810-858D-B7879453AD8C")
        XCTAssertEqual(req.headers["authorization"], "Bearer tok123")

        let payload = WebhookReceiverServer.parsePayload(data: req.body)
        XCTAssertEqual(payload.title, "n8n Deploy")
        XCTAssertEqual(payload.value, "v3.0 Live")
        XCTAssertEqual(payload.badge, "OK")
        XCTAssertEqual(payload.progress ?? 0, 0.85, accuracy: 0.001)
        XCTAssertEqual(payload.metrics.count, 2)

        let rawTextPayload = WebhookReceiverServer.parsePayload(data: Data("Plain text alert!".utf8))
        XCTAssertEqual(rawTextPayload.value, "Plain text alert!")
    }

    func testMinecraftJavaSLPVarIntAndStatusParser() {
        for v in [0, 1, 127, 128, 763, 25565, 100000] {
            let encoded = GamingProvider.encodeVarInt(v)
            let decoded = GamingProvider.decodeVarInt(encoded, startingAt: 0)
            XCTAssertEqual(decoded?.value, v)
            XCTAssertEqual(decoded?.nextOffset, encoded.count)
        }

        let handshake = GamingProvider.buildMinecraftHandshakeAndStatus(host: "mc.hypixel.net", port: 25565)
        XCTAssertGreaterThan(handshake.count, 20)
        XCTAssertEqual(handshake.suffix(2), Data([0x01, 0x00]))

        let sampleJSON = #"{"version":{"name":"Requires MC 1.21"},"players":{"max":200000,"online":38420},"description":{"text":"Hypixel Network"}}"#
        let parsed = GamingProvider.parseMinecraftStatusJSON(Data(sampleJSON.utf8), host: "mc.hypixel.net", latencyMs: 34)
        XCTAssertEqual(parsed?.onlinePlayers, 38420)
        XCTAssertEqual(parsed?.maxPlayers, 200000)
        XCTAssertEqual(parsed?.motd, "Hypixel Network")
    }

    func testZeroKeyPublicAPIDecoders() {
        // Open-Meteo AQI
        let aqiJSON: [String: Any] = ["current": ["european_aqi": 18, "us_aqi": 24, "pm2_5": 4.2, "pm10": 9.1, "uv_index": 3.5, "grass_pollen": 12.0]]
        let aqi = EnvironmentProvider.parseOpenMeteoAQI(aqiJSON)
        XCTAssertEqual(aqi?.europeanAQI, 18)
        XCTAssertEqual(aqi?.rating, "Good")

        // Yahoo Finance Chart
        let yahooJSON: [String: Any] = [
            "chart": ["result": [[
                "meta": ["symbol": "AAPL", "regularMarketPrice": 248.50, "chartPreviousClose": 242.00, "currency": "USD"],
                "indicators": ["quote": [["close": [243.0, 245.5, 248.5]]]]
            ]]]
        ]
        let quote = MarketsProvider.parseYahooChartJSON(yahooJSON, fallbackSymbol: "AAPL")
        XCTAssertEqual(quote?.symbol, "AAPL")
        XCTAssertEqual(quote?.sparkline.count, 3)
        XCTAssertGreaterThan(quote?.changePercent ?? 0, 2.0)

        // Formula 1 Jolpica Standings
        let f1JSON: [String: Any] = [
            "MRData": ["StandingsTable": ["StandingsLists": [[
                "DriverStandings": [[
                    "position": "1",
                    "points": "395",
                    "Driver": ["code": "VER", "givenName": "Max", "familyName": "Verstappen"],
                    "Constructors": [["name": "Red Bull"]]
                ]]
            ]]]]
        ]
        let f1 = SportsProvider.parseF1StandingsJSON(f1JSON)
        XCTAssertEqual(f1.first?.code, "VER")
        XCTAssertEqual(f1.first?.points, "395")

        // Duolingo Public Profile
        let duoJSON: [String: Any] = ["users": [["username": "oscar", "streak": 142, "totalXp": 28400, "learningLanguage": "ja"]]]
        let duo = HabitsProvider.parseDuolingoJSON(duoJSON)
        XCTAssertEqual(duo?.streak, 142)
        XCTAssertEqual(duo?.learningLanguage, "JA")
    }

    func testLRCLyricsParserAndActiveLineLookup() {
        let sampleLRC = """
        [ar:Radiohead]
        [00:15.22] Karma police, arrest this man
        [00:19.42] He talks in maths
        [00:24.100] He buzzes like a fridge
        """
        let lines = LyricsProvider.parseLRC(sampleLRC)
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[0].text, "Karma police, arrest this man")
        XCTAssertEqual(lines[0].time ?? 0, 15.22, accuracy: 0.01)
        XCTAssertEqual(lines[2].time ?? 0, 24.10, accuracy: 0.01)

        let res = TrackLyricsResult(trackID: "t1", status: .synced, lines: lines)
        XCTAssertEqual(res.activeLineIndex(at: 16.0), 0)
        XCTAssertEqual(res.activeLineIndex(at: 20.5), 1)
        XCTAssertEqual(res.activeLineIndex(at: 25.0), 2)
    }

    func testMiniMQTTFramingPlainTCPAndFragmentedPublishDecode() {
        let plainClient = MiniMQTTClient(host: "127.0.0.1", port: 1883, useTLS: false)
        XCTAssertFalse(plainClient.useTLS)
        XCTAssertEqual(plainClient.port, 1883)

        let connectPkt = MiniMQTTClient.encodeConnect(clientID: "test1", username: "u_1234", password: "tok")
        XCTAssertEqual(connectPkt.first, 0x10)

        let subPkt = MiniMQTTClient.encodeSubscribe(packetID: 7, topic: "device/01S/report")
        XCTAssertEqual(subPkt.first, 0x82)

        let bigPayload = Data(repeating: 0x41, count: 300)
        let pubPkt = MiniMQTTClient.encodePublish(topic: "device/01S/report", payload: bigPayload)

        var buf = Data()
        buf.append(pubPkt.prefix(10))
        XCTAssertTrue(MiniMQTTClient.drainPackets(from: &buf).isEmpty)

        buf.append(pubPkt.dropFirst(10))
        let decoded = MiniMQTTClient.drainPackets(from: &buf)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertTrue(buf.isEmpty)
        if case .publish(let msg) = decoded[0] {
            XCTAssertEqual(msg.topic, "device/01S/report")
            XCTAssertEqual(msg.payload, bigPayload)
        } else {
            XCTFail("Expected publish packet")
        }
    }

    func testBambuPort6000AuthPacketLength() {
        let pkt = BambuCameraStream.buildPort6000AuthPacket(accessCode: "12345678")
        XCTAssertEqual(pkt.count, 80)
        XCTAssertEqual(pkt[0], 0x40)
        XCTAssertEqual(pkt[5], 0x30)
    }

    func testOllamaBaseURLNormalization() {
        XCTAssertEqual(OllamaProvider.normalizedBaseURL("192.168.1.50"), "http://192.168.1.50:11434")
        XCTAssertEqual(OllamaProvider.normalizedBaseURL("http://100.64.0.10:11434/"), "http://100.64.0.10:11434")
        XCTAssertEqual(OllamaProvider.normalizedBaseURL("https://ollama.example.com/"), "https://ollama.example.com")
    }

    func testCustomWidgetShellAndJSONParsing() {
        let parsed = CustomWidgetProvider.parseShellOutput("UPTIME=3d 4h\nLOAD=1.42\nPROGRESS=68\nReady")
        XCTAssertEqual(parsed.metrics.count, 2)
        XCTAssertEqual(parsed.metrics[0].key, "UPTIME")
        XCTAssertEqual(parsed.metrics[0].value, "3d 4h")
        XCTAssertEqual(parsed.progress ?? 0, 0.68, accuracy: 0.001)
        XCTAssertEqual(parsed.primaryText, "Ready")

        let jsonObj: [String: Any] = ["data": ["amount": "84210.50"]]
        XCTAssertEqual(CustomWidgetProvider.extractJSONPath("data.amount", from: jsonObj), "84210.50")
    }

    func testSpotifyLibraryURINormalization() {
        XCTAssertEqual(SpotifyWebAPIAuth.normalizedSpotifyURI("spotify:track:4cOdK2wGLETKBW3PvgPWqT"), "spotify:track:4cOdK2wGLETKBW3PvgPWqT")
        XCTAssertEqual(SpotifyWebAPIAuth.normalizedSpotifyURI("4cOdK2wGLETKBW3PvgPWqT"), "spotify:track:4cOdK2wGLETKBW3PvgPWqT")
        XCTAssertNil(SpotifyWebAPIAuth.normalizedSpotifyURI("invalid"))
    }

    func testScreenClearRestoreOrderPreservesFrontmostAndBackToFrontZOrder() {
        // Front-to-back on screen: Chrome (100), VSCode (200), Spotify (300)
        // Plus background regular app Slack (400)
        let order = ScreenClearManager.buildRestoreOrderBackToFront(
            visibleFrontToBack: [100, 200, 300],
            allHidden: [100, 200, 300, 400],
            previousFrontmost: 100
        )
        // Deepest visible app first (300), then 200, then background 400, ending with previousFrontmost (100) on top!
        XCTAssertEqual(order.first, 300)
        XCTAssertEqual(order.last, 100)
        XCTAssertEqual(Set(order), Set([100, 200, 300, 400]))
    }

    func testMultiMonitorCrossScreenDragGeometryAndClamping() {
        let lg = StudioScreenDescriptor(name: "LG ULTRAWIDE", frame: CGRect(x: -2560, y: 0, width: 2560, height: 1080))
        let mbp = StudioScreenDescriptor(name: "Built-in Retina Display", frame: CGRect(x: 0, y: 0, width: 1680, height: 1050))
        let screens = [lg, mbp]

        // Start on LG ULTRAWIDE at local (2200, 100) -> global (-360, 100)
        let startGlobal = StudioDragMath.localToGlobal(
            localRect: CGRect(x: 2200, y: 100, width: 380, height: 180),
            screenFrame: lg.frame
        )
        XCTAssertEqual(startGlobal.origin.x, -360)
        XCTAssertEqual(startGlobal.origin.y, 100)

        // Drag right across bezel onto MacBook at global (200, 150) with mouse at (320, 220)
        let dropRect = CGRect(x: 200, y: 150, width: 380, height: 180)
        let resolved = StudioDragMath.resolveDrop(
            globalRect: dropRect,
            mouseGlobal: CGPoint(x: 320, y: 220),
            screens: screens
        )
        XCTAssertEqual(resolved?.screen.name, "Built-in Retina Display")
        XCTAssertEqual(resolved?.localRect.origin.x, 200)
        XCTAssertEqual(resolved?.localRect.origin.y, 150)

        // Drag back onto LG ULTRAWIDE near left edge (partially offscreen) -> clamped neatly to x = 0
        let edgeDrop = StudioDragMath.resolveDrop(
            globalRect: CGRect(x: -2620, y: 980, width: 380, height: 180),
            mouseGlobal: CGPoint(x: -2500, y: 1020),
            screens: screens
        )
        XCTAssertEqual(edgeDrop?.screen.name, "LG ULTRAWIDE")
        XCTAssertEqual(edgeDrop?.localRect.origin.x, 0)
        XCTAssertEqual(edgeDrop?.localRect.origin.y, 900) // 1080 - 180
    }

    func testAutoUpdaterSemverAndGitHubReleaseParsing() {
        let v300 = SemanticVersion(parsing: "v3.0.0")!
        let v310 = SemanticVersion(parsing: "3.1.0")!
        let v311 = SemanticVersion(parsing: "v3.1.1-rc1")!
        XCTAssertTrue(v300 < v310)
        XCTAssertTrue(v310 < v311)
        XCTAssertEqual(v310.description, "3.1.0")

        let releaseJSON = """
        {
          "tag_name": "v3.1.0",
          "name": "Lock Widgets Studio v3.1.0",
          "body": "Added Universal macOS binary and automatic updates!",
          "draft": false,
          "prerelease": false,
          "html_url": "https://github.com/Tosmigo/Lock-Widgets-Studio/releases/tag/v3.1.0",
          "published_at": "2026-12-29T15:00:00Z",
          "assets": [
            {
              "name": "Lock-Widgets-Studio-v3.1.0-macOS-Universal.zip",
              "browser_download_url": "https://github.com/Tosmigo/Lock-Widgets-Studio/releases/download/v3.1.0/Lock-Widgets-Studio-v3.1.0-macOS-Universal.zip",
              "size": 5242880
            },
            {
              "name": "SHA256SUMS.txt",
              "browser_download_url": "https://github.com/Tosmigo/Lock-Widgets-Studio/releases/download/v3.1.0/SHA256SUMS.txt",
              "size": 128
            }
          ]
        }
        """
        let parsed = AutoUpdater.parseGitHubReleaseJSON(Data(releaseJSON.utf8))
        XCTAssertEqual(parsed?.version, v310)
        XCTAssertEqual(parsed?.assetName, "Lock-Widgets-Studio-v3.1.0-macOS-Universal.zip")
        XCTAssertNotNil(parsed?.checksumURL)

        let sums = "deadbeef1234567890  Lock-Widgets-Studio-v3.1.0-macOS-Universal.zip\n"
        XCTAssertEqual(
            AutoUpdater.parseExpectedSHA256(sumsText: sums, assetName: "Lock-Widgets-Studio-v3.1.0-macOS-Universal.zip"),
            "deadbeef1234567890"
        )
    }

    func testProfileExportExcludesAllSecretsAndRoundTrips() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = ConfigStore(directory: tempDir)
        var cfg = AppConfig()
        cfg.activeProfile.widgets = [
            WidgetInstance(kind: .clock, x: 28, y: 28),
            WidgetInstance(kind: .privacyMode, x: 28, y: 160)
        ]
        cfg.notionToken = "ntn_super_secret"
        cfg.bambuCloudToken = "bambu_super_secret"
        cfg.setCredential(IntegrationCredential(baseURL: "http://ha.local", apiKey: "ha_secret_key"), for: "homeAssistant")

        let exported = try store.exportProfileData(cfg.activeProfile)
        let exportedStr = String(data: exported, encoding: .utf8) ?? ""
        XCTAssertFalse(exportedStr.contains("ntn_super_secret"))
        XCTAssertFalse(exportedStr.contains("bambu_super_secret"))
        XCTAssertFalse(exportedStr.contains("ha_secret_key"))

        let reimported = try store.importProfileData(exported)
        XCTAssertNotEqual(reimported.id, cfg.activeProfile.id)
        XCTAssertEqual(reimported.widgets.count, cfg.activeProfile.widgets.count)
    }

    func testFreshInstallStartsEmptyAndTriggersFirstRunSetupAssistant() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("lws-fresh-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let configStore = ConfigStore(directory: tempDir)
        let firstLoad = configStore.load()

        // Brand-new installation MUST start with 0 hardcoded legacy widgets and onboarding pending
        XCTAssertTrue(firstLoad.activeProfile.widgets.isEmpty)
        XCTAssertFalse(firstLoad.hasCompletedOnboarding)
        XCTAssertFalse(firstLoad.isPrivacyModeEnabled)

        // Reloading before completing onboarding MUST STILL trigger the Setup Assistant
        let secondLoad = configStore.load()
        XCTAssertFalse(secondLoad.hasCompletedOnboarding)

        // Completing onboarding persists `true`
        var completed = secondLoad
        completed.hasCompletedOnboarding = true
        configStore.save(completed)
        XCTAssertTrue(configStore.load().hasCompletedOnboarding)
    }

    func testAutoUpdaterChecksEvery3HoursAndRespectsElapsedInterval() {
        XCTAssertEqual(AutoUpdater.checkIntervalSeconds, 3 * 3600, accuracy: 0.1)

        let now = Date()
        XCTAssertTrue(AutoUpdater.shouldRunPeriodicCheck(lastCheckedAt: nil, now: now))
        XCTAssertFalse(AutoUpdater.shouldRunPeriodicCheck(lastCheckedAt: now.addingTimeInterval(-3600), now: now))
        XCTAssertFalse(AutoUpdater.shouldRunPeriodicCheck(lastCheckedAt: now.addingTimeInterval(-(3 * 3600 - 30)), now: now))
        XCTAssertTrue(AutoUpdater.shouldRunPeriodicCheck(lastCheckedAt: now.addingTimeInterval(-3 * 3600), now: now))
        XCTAssertTrue(AutoUpdater.shouldRunPeriodicCheck(lastCheckedAt: now.addingTimeInterval(-5 * 3600), now: now))
    }

    func testPrivacyModeBlurLogicAndSelfProtection() {
        var global = BoxStyle()
        global.blurInPrivacyMode = false

        var calendar = WidgetInstance(kind: .notionCalendar, x: 28, y: 28)
        calendar.style.useGlobalTheme = true
        calendar.style.blurInPrivacyMode = true

        var clock = WidgetInstance(kind: .clock, x: 28, y: 240)
        clock.style.useGlobalTheme = true
        clock.style.blurInPrivacyMode = false

        var toggle = WidgetInstance(kind: .privacyMode, x: 28, y: 380)
        toggle.style.blurInPrivacyMode = true // Even if toggled true, Privacy Mode widget MUST NEVER blur itself!

        let resolvedCal = ThemeEngine.resolvedStyle(for: calendar, globalTheme: global)
        let resolvedClock = ThemeEngine.resolvedStyle(for: clock, globalTheme: global)
        let resolvedToggle = ThemeEngine.resolvedStyle(for: toggle, globalTheme: global)

        // When Privacy Mode is ON: protected widget blurs on BOTH desktop and lock screen; unprotected & toggle stay clear
        XCTAssertTrue(ThemeEngine.shouldBlurForPrivacyMode(kind: calendar.kind, style: resolvedCal, isPrivacyModeEnabled: true, isStudioPreview: false))
        XCTAssertFalse(ThemeEngine.shouldBlurForPrivacyMode(kind: clock.kind, style: resolvedClock, isPrivacyModeEnabled: true, isStudioPreview: false))
        XCTAssertFalse(ThemeEngine.shouldBlurForPrivacyMode(kind: toggle.kind, style: resolvedToggle, isPrivacyModeEnabled: true, isStudioPreview: false))

        // Studio Preview never blurs so user can edit widgets clearly
        XCTAssertFalse(ThemeEngine.shouldBlurForPrivacyMode(kind: calendar.kind, style: resolvedCal, isPrivacyModeEnabled: true, isStudioPreview: true))

        // When Privacy Mode is OFF: nothing blurs from Privacy Mode
        XCTAssertFalse(ThemeEngine.shouldBlurForPrivacyMode(kind: calendar.kind, style: resolvedCal, isPrivacyModeEnabled: false, isStudioPreview: false))

        // OpenDirectory password verification rejects bogus passwords cleanly
        XCTAssertFalse(PrivacyModeManager.verifyLocalMacUserPassword(username: NSUserName(), password: "__definitely_wrong_password_12345__"))
        XCTAssertFalse(PrivacyModeManager.verifyLocalMacUserPassword(username: "", password: ""))
    }

    func testAppUninstallerSafetyAndCleanReinstallScript() throws {
        // Safety path validator MUST accept valid app bundle paths and reject dangerous paths
        XCTAssertTrue(AppUninstaller.isSafeAppBundlePath("/Applications/Lock Widgets Studio.app"))
        XCTAssertTrue(AppUninstaller.isSafeAppBundlePath("/Users/alice/Applications/Lock Widgets Studio.app"))
        XCTAssertFalse(AppUninstaller.isSafeAppBundlePath("/Applications"))
        XCTAssertFalse(AppUninstaller.isSafeAppBundlePath("/"))
        XCTAssertFalse(AppUninstaller.isSafeAppBundlePath("/System/Applications/Safari.app"))
        XCTAssertFalse(AppUninstaller.isSafeAppBundlePath("/Applications/Safari.app"))

        // Full uninstall script must unload LaunchAgent, wipe support dir + UserDefaults, and remove the .app bundle
        let uninstallScript = AppUninstaller.buildCleanupScript(
            pid: 99999,
            appSupportPath: "/tmp/test_lws_support",
            appBundlePath: "/Applications/Lock Widgets Studio.app",
            removeAppBundle: true,
            relaunchAfterReset: false
        )
        XCTAssertTrue(uninstallScript.contains("launchctl bootout"))
        XCTAssertTrue(uninstallScript.contains("rm -rf \"$SUPPORT_DIR\""))
        XCTAssertTrue(uninstallScript.contains("defaults delete com.oscar.ultrawidelockwidgets"))
        XCTAssertTrue(uninstallScript.contains("rm -rf \"$APP_BUNDLE\""))
        XCTAssertFalse(uninstallScript.contains("open -n \"$APP_BUNDLE\""))

        // Factory reset script must wipe support dir + UserDefaults, keep .app bundle, and relaunch into Setup Assistant
        let resetScript = AppUninstaller.buildCleanupScript(
            pid: 99999,
            appSupportPath: "/tmp/test_lws_support",
            appBundlePath: "/Applications/Lock Widgets Studio.app",
            removeAppBundle: false,
            relaunchAfterReset: true
        )
        XCTAssertTrue(resetScript.contains("rm -rf \"$SUPPORT_DIR\""))
        XCTAssertFalse(resetScript.contains("rm -rf \"$APP_BUNDLE\""))
        XCTAssertTrue(resetScript.contains("open -n \"$APP_BUNDLE\""))

        // ConfigStore save suppression prevents timers from recreating config.json during uninstall
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("lws-suppress-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cs = ConfigStore(directory: tempDir)
        cs.suppressAllSaves = true
        cs.save(AppConfig())
        XCTAssertFalse(FileManager.default.fileExists(atPath: cs.configURL.path))
    }

    func testCalendarEventDeduplicationEliminatesRecurringDuplicateIDs() {
        let day1 = Date(timeIntervalSince1970: 1_798_700_000)
        let day2 = day1.addingTimeInterval(86400 * 7)
        let sharedID = "B0FBAFA7-2D77-490C-9238-E0F045D358E0:20261231_recurring@google.com"

        let raw = [
            NotionCalendarEvent(id: sharedID, title: "Weekly Standup", databaseTitle: "Google", colorHex: "#60A5FA", startDate: day1),
            NotionCalendarEvent(id: sharedID, title: "Weekly Standup", databaseTitle: "Google", colorHex: "#60A5FA", startDate: day1), // Exact duplicate -> collapsed!
            NotionCalendarEvent(id: sharedID, title: "Weekly Standup", databaseTitle: "Google", colorHex: "#60A5FA", startDate: day2)  // Next week recurrence -> disambiguated unique ID!
        ]

        let deduped = NotionCalendarEvent.deduplicated(raw)
        XCTAssertEqual(deduped.count, 2)
        XCTAssertEqual(Set(deduped.map(\.id)).count, 2) // Zero duplicate IDs for SwiftUI ForEach!
    }

    func testSystemStatsVisibleChangeFilterAndSingleLayerMountingPolicy() {
        var a = SystemStatsSnapshot()
        a.cpuPercent = 12.2
        a.ramPercent = 64.1
        a.ramUsedGB = 10.22
        a.downloadBytesPerSec = 512 // displays "0K"
        var b = a
        b.cpuPercent = 12.4        // still rounds to 12%
        b.downloadBytesPerSec = 700 // still displays "0K"
        XCTAssertFalse(a.hasVisibleChange(comparedTo: b))

        b.cpuPercent = 13.1        // rounds to 13% -> visible change!
        XCTAssertTrue(a.hasVisibleChange(comparedTo: b))

        // Unlocked Desktop mode: ONLY desktop-visible widgets mount on Desktop; ZERO lock panels mount!
        XCTAssertTrue(WidgetLayerPolicy.shouldMount(visibility: .both, forLockLayer: false, isLockLayerActive: false, showOnDesktopWhenUnlocked: true))
        XCTAssertFalse(WidgetLayerPolicy.shouldMount(visibility: .both, forLockLayer: true, isLockLayerActive: false, showOnDesktopWhenUnlocked: true))
        XCTAssertFalse(WidgetLayerPolicy.shouldMount(visibility: .lockScreenOnly, forLockLayer: false, isLockLayerActive: false, showOnDesktopWhenUnlocked: true))
        XCTAssertFalse(WidgetLayerPolicy.shouldMount(visibility: .lockScreenOnly, forLockLayer: true, isLockLayerActive: false, showOnDesktopWhenUnlocked: true))

        // Locked Screen mode: ONLY lock-visible widgets mount on Lock; ZERO desktop panels mount!
        XCTAssertTrue(WidgetLayerPolicy.shouldMount(visibility: .lockScreenOnly, forLockLayer: true, isLockLayerActive: true, showOnDesktopWhenUnlocked: true))
        XCTAssertFalse(WidgetLayerPolicy.shouldMount(visibility: .desktopOnly, forLockLayer: true, isLockLayerActive: true, showOnDesktopWhenUnlocked: true))
        XCTAssertFalse(WidgetLayerPolicy.shouldMount(visibility: .both, forLockLayer: false, isLockLayerActive: true, showOnDesktopWhenUnlocked: true))
    }

    func testSetupLayoutEngineFitsAllScreenSizesAndMultiMonitor() {
        let screensToTest: [StudioScreenDescriptor] = [
            StudioScreenDescriptor(name: "13-inch MacBook Air", frame: CGRect(x: 0, y: 0, width: 1280, height: 800)),
            StudioScreenDescriptor(name: "16-inch MacBook Pro", frame: CGRect(x: 0, y: 0, width: 1680, height: 1050)),
            StudioScreenDescriptor(name: "LG ULTRAWIDE", frame: CGRect(x: -2560, y: 0, width: 2560, height: 1080))
        ]
        let starterKinds = SetupStarterPack.allPacks[0].widgets // 6 widgets

        // Single-screen tests across all 5 layout styles & all 3 display resolutions
        for screen in screensToTest {
            for style in SetupLayoutStyle.allCases {
                let widgets = SetupLayoutEngine.generateWidgets(
                    kinds: starterKinds,
                    layoutStyle: style,
                    screens: [screen],
                    visibility: .both
                )
                if style == .blank {
                    XCTAssertTrue(widgets.isEmpty)
                    continue
                }
                XCTAssertEqual(widgets.count, starterKinds.count, "Mismatch for \(screen.name) / \(style)")
                for w in widgets {
                    XCTAssertEqual(w.displayName, screen.name)
                    XCTAssertGreaterThanOrEqual(w.x, 0)
                    XCTAssertGreaterThanOrEqual(w.y, 0)
                    XCTAssertGreaterThanOrEqual(w.width, 160)
                    XCTAssertGreaterThanOrEqual(w.height, 44)
                    XCTAssertLessThanOrEqual(w.x + w.width, Double(screen.frame.width) + 0.5)
                    XCTAssertLessThanOrEqual(w.y + w.height, Double(screen.frame.height) + 0.5)
                }
            }
        }

        // Multi-monitor distribution test (splits 6 widgets cleanly across 2 screens!)
        let dual = [screensToTest[1], screensToTest[2]]
        let dualWidgets = SetupLayoutEngine.generateWidgets(
            kinds: starterKinds,
            layoutStyle: .bottomCorners,
            screens: dual,
            visibility: .lockScreenOnly
        )
        XCTAssertEqual(dualWidgets.count, 6)
        let onMBP = dualWidgets.filter { $0.displayName == "16-inch MacBook Pro" }
        let onLG = dualWidgets.filter { $0.displayName == "LG ULTRAWIDE" }
        XCTAssertEqual(onMBP.count, 3)
        XCTAssertEqual(onLG.count, 3)
        XCTAssertTrue(dualWidgets.allSatisfy { $0.visibility == .lockScreenOnly })
    }
}
