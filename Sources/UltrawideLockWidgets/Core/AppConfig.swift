import Foundation
import SwiftUI

public struct TodoItem: Identifiable, Codable, Equatable {
    public var id: UUID = UUID()
    public var title: String
    public var isCompleted: Bool = false
    public var createdAt: Date = Date()

    public init(id: UUID = UUID(), title: String, isCompleted: Bool = false, createdAt: Date = Date()) {
        self.id = id; self.title = title; self.isCompleted = isCompleted; self.createdAt = createdAt
    }
}

public struct CountdownConfig: Codable, Equatable {
    public var isEnabled: Bool = true
    public var title: String = "New Year 2027"
    public var targetDate: Date = {
        var comps = DateComponents()
        comps.year = 2027; comps.month = 1; comps.day = 1; comps.hour = 0; comps.minute = 0
        return Calendar.current.date(from: comps) ?? Date().addingTimeInterval(86400 * 14)
    }()

    public init(isEnabled: Bool = true, title: String = "New Year 2027", targetDate: Date? = nil) {
        self.isEnabled = isEnabled; self.title = title
        if let targetDate { self.targetDate = targetDate }
    }
}

public struct NotionDatabaseSelection: Identifiable, Codable, Equatable {
    public var id: String
    public var title: String
    public var titleProperty: String
    public var dateProperty: String
    public var isEnabled: Bool
    public var colorHex: String

    public init(id: String, title: String, titleProperty: String, dateProperty: String, isEnabled: Bool, colorHex: String) {
        self.id = id; self.title = title; self.titleProperty = titleProperty
        self.dateProperty = dateProperty; self.isEnabled = isEnabled; self.colorHex = colorHex
    }
}

private struct LegacyAppConfigV1: Decodable {
    var targetDisplayName: String?
    var showOnDesktopWhenUnlocked: Bool?
    var edgeMarginX: Double?
    var edgeMarginBottom: Double?
    var columnWidth: Double?
    var glassBackgroundOpacity: Double?
    var glassTintStrength: Double?
    var use24HourClock: Bool?
    var showSeconds: Bool?
    var temperatureUnit: String?
    var weatherCity: String?
    var weatherLatitude: Double?
    var weatherLongitude: Double?
    var notionToken: String?
    var notionDatabases: [NotionDatabaseSelection]?
    var maxCalendarEvents: Int?
    var countdown: CountdownConfig?
    var todos: [TodoItem]?
}

public struct AppConfig: Codable, Equatable {
    public var schemaVersion: Int = 3

    // Profiles & Freeform Studio Settings
    public var profiles: [LayoutProfile] = []
    public var activeProfileID: UUID = UUID()
    public var hasCompletedOnboarding: Bool = false
    public var showOnDesktopWhenUnlocked: Bool = true
    public var snapToGrid: Bool = true
    public var gridSize: Double = 12
    public var clearScreenByDefaultInStudio: Bool = false
    public var studioCatalogFrame: SavedWindowFrame? = nil
    public var studioInspectorFrame: SavedWindowFrame? = nil

    // Automatic Updates (GitHub Releases)
    public var autoCheckForUpdates: Bool = true
    public var autoInstallUpdates: Bool = false
    public var skippedUpdateVersion: String = ""

    // Local Webhook Receiver Server
    public var webhookPort: Int = 43822
    public var webhookSecretToken: String = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(20))
    public var webhookRequireAuth: Bool = false

    // Notion Calendar API
    public var notionToken: String = ""
    public var notionDatabases: [NotionDatabaseSelection] = []

    // Spotify+ (Real Spotify Web API PKCE Liked Songs only)
    public var spotifyClientID: String = ""
    public var spotifyAccessToken: String = ""
    public var spotifyRefreshToken: String = ""
    public var spotifyTokenExpiry: Date? = nil

    // Bambu Lab Cloud + Optional LAN Camera
    public var bambuCloudRegion: String = "global"
    public var bambuCloudEmail: String = ""
    public var bambuCloudToken: String = ""
    public var bambuCloudUID: String = ""
    public var bambuPrinters: [BambuPrinterConfig] = []

    // Ollama Multi-Host Config
    public var ollamaHosts: [OllamaHostConfig] = [
        OllamaHostConfig(name: "Local Mac", baseURL: "http://127.0.0.1:11434")
    ]

    // Unified Private Integration Credentials Vault (keyed by integration ID, e.g. "homeAssistant", "github", "pihole", "todoist", etc.)
    public var integrations: [String: IntegrationCredential] = [:]

    // Shared To-Do & Countdown
    public var countdown: CountdownConfig = CountdownConfig()
    public var todos: [TodoItem] = [
        TodoItem(title: "Press ⌥⌘E to open Lock Widgets Studio"),
        TodoItem(title: "Drag Add Widgets & Inspector onto either screen")
    ]

    public init(emptyForOnboarding: Bool = false) {
        if emptyForOnboarding {
            let emptyProfile = LayoutProfile(name: "My Setup", globalTheme: BoxStyle(), widgets: [])
            self.profiles = [emptyProfile]
            self.activeProfileID = emptyProfile.id
            self.hasCompletedOnboarding = false
        } else {
            let defaultProfile = Self.makeDefaultProfile()
            self.profiles = [defaultProfile]
            self.activeProfileID = defaultProfile.id
            self.hasCompletedOnboarding = false
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1

        if version < 2 {
            let v1 = try LegacyAppConfigV1(from: decoder)
            self = Self.migrateFromV1(v1)
            return
        }

        let d = AppConfig()
        schemaVersion = 3
        profiles = try c.decodeIfPresent([LayoutProfile].self, forKey: .profiles) ?? d.profiles
        if profiles.isEmpty { profiles = d.profiles }
        let decodedActiveID = try c.decodeIfPresent(UUID.self, forKey: .activeProfileID)
        if let decodedActiveID, profiles.contains(where: { $0.id == decodedActiveID }) {
            activeProfileID = decodedActiveID
        } else {
            activeProfileID = profiles[0].id
        }

        // Existing configs prior to v3.2.0 won't have `hasCompletedOnboarding` key yet;
        // default to `true` unless the temporary v3.2.0 detector sees the untouched LG-2560 default layout.
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? true

        showOnDesktopWhenUnlocked = try c.decodeIfPresent(Bool.self, forKey: .showOnDesktopWhenUnlocked) ?? d.showOnDesktopWhenUnlocked
        snapToGrid = try c.decodeIfPresent(Bool.self, forKey: .snapToGrid) ?? d.snapToGrid
        gridSize = try c.decodeIfPresent(Double.self, forKey: .gridSize) ?? d.gridSize
        clearScreenByDefaultInStudio = try c.decodeIfPresent(Bool.self, forKey: .clearScreenByDefaultInStudio) ?? d.clearScreenByDefaultInStudio
        studioCatalogFrame = try c.decodeIfPresent(SavedWindowFrame.self, forKey: .studioCatalogFrame)
        studioInspectorFrame = try c.decodeIfPresent(SavedWindowFrame.self, forKey: .studioInspectorFrame)

        autoCheckForUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckForUpdates) ?? d.autoCheckForUpdates
        autoInstallUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoInstallUpdates) ?? d.autoInstallUpdates
        skippedUpdateVersion = try c.decodeIfPresent(String.self, forKey: .skippedUpdateVersion) ?? d.skippedUpdateVersion

        webhookPort = try c.decodeIfPresent(Int.self, forKey: .webhookPort) ?? d.webhookPort
        webhookSecretToken = try c.decodeIfPresent(String.self, forKey: .webhookSecretToken) ?? d.webhookSecretToken
        webhookRequireAuth = try c.decodeIfPresent(Bool.self, forKey: .webhookRequireAuth) ?? d.webhookRequireAuth

        notionToken = try c.decodeIfPresent(String.self, forKey: .notionToken) ?? ""
        notionDatabases = try c.decodeIfPresent([NotionDatabaseSelection].self, forKey: .notionDatabases) ?? []

        spotifyClientID = try c.decodeIfPresent(String.self, forKey: .spotifyClientID) ?? ""
        spotifyAccessToken = try c.decodeIfPresent(String.self, forKey: .spotifyAccessToken) ?? ""
        spotifyRefreshToken = try c.decodeIfPresent(String.self, forKey: .spotifyRefreshToken) ?? ""
        spotifyTokenExpiry = try c.decodeIfPresent(Date.self, forKey: .spotifyTokenExpiry)

        bambuCloudRegion = try c.decodeIfPresent(String.self, forKey: .bambuCloudRegion) ?? "global"
        bambuCloudEmail = try c.decodeIfPresent(String.self, forKey: .bambuCloudEmail) ?? ""
        bambuCloudToken = try c.decodeIfPresent(String.self, forKey: .bambuCloudToken) ?? ""
        bambuCloudUID = try c.decodeIfPresent(String.self, forKey: .bambuCloudUID) ?? ""
        bambuPrinters = try c.decodeIfPresent([BambuPrinterConfig].self, forKey: .bambuPrinters) ?? []

        let decodedHosts = try c.decodeIfPresent([OllamaHostConfig].self, forKey: .ollamaHosts) ?? d.ollamaHosts
        ollamaHosts = decodedHosts.isEmpty ? d.ollamaHosts : decodedHosts

        integrations = try c.decodeIfPresent([String: IntegrationCredential].self, forKey: .integrations) ?? [:]

        countdown = try c.decodeIfPresent(CountdownConfig.self, forKey: .countdown) ?? d.countdown
        todos = try c.decodeIfPresent([TodoItem].self, forKey: .todos) ?? d.todos
    }

    public func credential(for key: String) -> IntegrationCredential {
        integrations[key] ?? IntegrationCredential()
    }

    public mutating func setCredential(_ cred: IntegrationCredential, for key: String) {
        integrations[key] = cred
    }

    public var activeProfileIndex: Int {
        profiles.firstIndex(where: { $0.id == activeProfileID }) ?? 0
    }

    public var activeProfile: LayoutProfile {
        get { profiles[activeProfileIndex] }
        set { profiles[activeProfileIndex] = newValue }
    }

    // MARK: - TEMPORARY v3.2.0 DEFAULT LAYOUT DETECTOR (REMOVE COMPLETELY IN NEXT UPDATE v3.2.1+ ALONG WITH makeDefaultProfile!)

    /// Detects whether an existing saved configuration is still strictly on the untouched legacy
    /// 6-widget LG ULTRAWIDE (2560×1080) default layout. Returns `false` if the user moved, resized,
    /// added, removed, or renamed ANY widget or profile so custom layouts are 100% preserved!
    public static func isUntouchedLegacyDefaultLayout(_ config: AppConfig) -> Bool {
        guard config.profiles.count == 1 else { return false }
        let profile = config.profiles[0]
        guard profile.name == "Default", profile.widgets.count == 6 else { return false }

        let expected: [WidgetKind: (x: Double, y: Double, w: Double, h: Double)] = [
            .notionCalendar: (28, 28, 382, 164),
            .weather:        (28, 202, 382, 96),
            .clock:          (28, 308, 382, 106),
            .systemStats:    (2150, 28, 382, 64),
            .todoCountdown:  (2150, 102, 382, 186),
            .spotify:        (2150, 298, 382, 158)
        ]

        var matchedKinds: Set<WidgetKind> = []
        for w in profile.widgets {
            guard w.displayName == "LG ULTRAWIDE",
                  let exp = expected[w.kind],
                  !matchedKinds.contains(w.kind),
                  abs(w.x - exp.x) <= 1.5,
                  abs(w.y - exp.y) <= 1.5,
                  abs(w.width - exp.w) <= 1.5,
                  abs(w.height - exp.h) <= 1.5
            else {
                return false
            }
            matchedKinds.insert(w.kind)
        }
        return matchedKinds.count == 6
    }

    /// Applies the one-time v3.2.0 cleanup: clears legacy default widgets and enables Setup Assistant ONLY
    /// for untouched legacy default layouts; leaves all customized layouts completely untouched!
    public static func applyTemporaryV320DefaultCleanupIfNeeded(_ config: inout AppConfig) -> Bool {
        guard isUntouchedLegacyDefaultLayout(config) else { return false }
        config.profiles[0].name = "My Setup"
        config.profiles[0].widgets = []
        config.hasCompletedOnboarding = false
        return true
    }

    // TODO(v3.2.1): Exterminate `makeDefaultProfile` & `isUntouchedLegacyDefaultLayout` completely in the next release!
    public static func makeDefaultProfile(
        displayName: String = "LG ULTRAWIDE",
        screenWidth: Double = 2560,
        marginX: Double = 28,
        marginBottom: Double = 28,
        columnWidth: Double = 382,
        globalTheme: BoxStyle = BoxStyle(),
        clockSettings: WidgetSpecificSettings = WidgetSpecificSettings(),
        weatherSettings: WidgetSpecificSettings = WidgetSpecificSettings(),
        notionSettings: WidgetSpecificSettings = WidgetSpecificSettings()
    ) -> LayoutProfile {
        let gap: Double = 10
        let leftX = marginX
        let rightX = max(marginX + columnWidth + 40, screenWidth - columnWidth - marginX)

        let notionH: Double = 164
        let weatherH: Double = 96
        let clockH: Double = 106

        let notion = WidgetInstance(kind: .notionCalendar, displayName: displayName, x: leftX, y: marginBottom, width: columnWidth, height: notionH, zIndex: 1, settings: notionSettings)
        let weather = WidgetInstance(kind: .weather, displayName: displayName, x: leftX, y: marginBottom + notionH + gap, width: columnWidth, height: weatherH, zIndex: 2, settings: weatherSettings)
        let clock = WidgetInstance(kind: .clock, displayName: displayName, x: leftX, y: marginBottom + notionH + gap + weatherH + gap, width: columnWidth, height: clockH, zIndex: 3, settings: clockSettings)

        let sysH: Double = 64
        let todoH: Double = 186
        let spotifyH: Double = 158

        let system = WidgetInstance(kind: .systemStats, displayName: displayName, x: rightX, y: marginBottom, width: columnWidth, height: sysH, zIndex: 4)
        let todo = WidgetInstance(kind: .todoCountdown, displayName: displayName, x: rightX, y: marginBottom + sysH + gap, width: columnWidth, height: todoH, zIndex: 5)
        let spotify = WidgetInstance(kind: .spotify, displayName: displayName, x: rightX, y: marginBottom + sysH + gap + todoH + gap, width: columnWidth, height: spotifyH, zIndex: 6)

        return LayoutProfile(name: "Default", globalTheme: globalTheme, widgets: [clock, weather, notion, spotify, todo, system])
    }

    private static func migrateFromV1(_ v1: LegacyAppConfigV1) -> AppConfig {
        var cfg = AppConfig()
        cfg.schemaVersion = 3
        cfg.showOnDesktopWhenUnlocked = v1.showOnDesktopWhenUnlocked ?? true
        cfg.notionToken = v1.notionToken ?? ""
        cfg.notionDatabases = v1.notionDatabases ?? []
        if let cd = v1.countdown { cfg.countdown = cd }
        if let td = v1.todos { cfg.todos = td }

        var theme = BoxStyle()
        theme.backgroundOpacity = v1.glassBackgroundOpacity ?? 0.56
        theme.tintStrength = v1.glassTintStrength ?? 0.22

        var clockSet = WidgetSpecificSettings()
        clockSet.use24HourClock = v1.use24HourClock ?? true
        clockSet.showSeconds = v1.showSeconds ?? true

        var weatherSet = WidgetSpecificSettings()
        weatherSet.weatherCity = v1.weatherCity ?? "Madrid"
        weatherSet.weatherLatitude = v1.weatherLatitude ?? 40.4168
        weatherSet.weatherLongitude = v1.weatherLongitude ?? -3.7038
        weatherSet.temperatureUnit = v1.temperatureUnit ?? "C"

        var notionSet = WidgetSpecificSettings()
        notionSet.maxEvents = v1.maxCalendarEvents ?? 5

        let profile = makeDefaultProfile(
            displayName: v1.targetDisplayName ?? "LG ULTRAWIDE",
            marginX: v1.edgeMarginX ?? 28,
            marginBottom: v1.edgeMarginBottom ?? 28,
            columnWidth: v1.columnWidth ?? 382,
            globalTheme: theme,
            clockSettings: clockSet,
            weatherSettings: weatherSet,
            notionSettings: notionSet
        )
        cfg.profiles = [profile]
        cfg.activeProfileID = profile.id
        return cfg
    }
}

public final class ConfigStore {
    public static let shared = ConfigStore()

    public let appSupportDirectory: URL
    public let configURL: URL

    public let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    public let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public init(directory: URL? = nil) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        // Keep reading from existing UltrawideLockWidgets support directory so all saved credentials & layouts carry over seamlessly!
        let dir = directory ?? base.appendingPathComponent("UltrawideLockWidgets", isDirectory: true)
        appSupportDirectory = dir
        configURL = dir.appendingPathComponent("config.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    public func load() -> AppConfig {
        guard let data = try? Data(contentsOf: configURL) else {
            // Brand-new installation: start with an empty canvas and launch the Setup Assistant!
            let fresh = AppConfig(emptyForOnboarding: true)
            save(fresh)
            return fresh
        }

        do {
            var decoded = try decoder.decode(AppConfig.self, from: data)
            var shouldSave = false

            if let rawObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               (rawObj["schemaVersion"] as? Int ?? 1) < 3 {
                NSLog("[ConfigStore] Migrated config.json to v3 (all credentials & layouts preserved)")
                shouldSave = true
            }

            // TEMPORARY v3.2.0 cleanup: wipe untouched legacy LG-2560 default layout and open Setup Assistant
            if AppConfig.applyTemporaryV320DefaultCleanupIfNeeded(&decoded) {
                NSLog("[ConfigStore] Detected untouched legacy LG-2560 default layout — cleared widgets to launch Setup Assistant.")
                shouldSave = true
            }

            if shouldSave { save(decoded) }
            return decoded
        } catch {
            NSLog("[ConfigStore] Decode failed (%@), creating backup and loading defaults", error.localizedDescription)
            let backup = appSupportDirectory.appendingPathComponent("config.backup.\(Int(Date().timeIntervalSince1970)).json")
            try? data.write(to: backup)
            let fresh = AppConfig(emptyForOnboarding: true)
            save(fresh)
            return fresh
        }
    }

    public func save(_ config: AppConfig) {
        do {
            let data = try encoder.encode(config)
            try data.write(to: configURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)
        } catch {
            NSLog("[ConfigStore] Failed to save config: %@", error.localizedDescription)
        }
    }

    public func exportProfileData(_ profile: LayoutProfile) throws -> Data {
        try encoder.encode(profile)
    }

    public func importProfileData(_ data: Data) throws -> LayoutProfile {
        var profile = try decoder.decode(LayoutProfile.self, from: data)
        profile.id = UUID()
        profile.widgets = profile.widgets.map { w in
            var copy = w
            copy.id = UUID()
            return copy
        }
        return profile
    }
}
