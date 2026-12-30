import Foundation
import SwiftUI

// MARK: - Widget Catalog Kinds (46 Rich Modular Widgets covering 80+ Services & 5 Universal Connectors)

public enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    // Core & Everyday Essentials
    case clock
    case weather
    case airQuality
    case notionCalendar
    case appleCalendar
    case icalCalendar
    case appleReminders
    case todoCountdown
    case taskIntegration
    case inboxMonitor
    case photoFrame
    case commuteDelivery
    case worldClocks
    case miniCalendar
    case scratchpad
    case multiCountdown
    case quotesBanner
    case privacyMode

    // Smart Home, IoT & Energy
    case homeAssistant
    case smartLightControl
    case genericCamera
    case energyEV

    // Media, Entertainment & Gaming
    case spotify
    case appleMusic
    case mediaServer
    case entertainmentTracker
    case gamingHub

    // Finance, News & Sports
    case marketsTicker
    case cryptoFX
    case personalFinance
    case rssFeed
    case redditFeed
    case sportsLive

    // Health, Fitness & Habits
    case fitnessStats
    case habitsTracker
    case pomodoro

    // AI, Makers & Creators
    case ollamaChat
    case aiCloudChat
    case comfyUIQueue
    case bambuLab
    case printer3D
    case creatorMetrics

    // Developers, IT, System & Self-Hosters
    case devWorkflow
    case dockerMonitor
    case serverMonitor
    case dnsAdblock
    case arrDownloads
    case systemStats
    case deepHardware
    case networkMonitor
    case audioControl
    case caffeine
    case quickLauncher

    // Universal Connectors
    case customCommand
    case webhookReceiver
    case mqttClient
    case htmlEmbed

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .clock: return "Clock & Date"
        case .weather: return "Weather"
        case .airQuality: return "Air Quality & Pollen"
        case .notionCalendar: return "Notion Calendar"
        case .appleCalendar: return "Apple Calendar (iCloud/Google)"
        case .icalCalendar: return "iCal (.ics) Calendar Feed"
        case .appleReminders: return "Apple Reminders"
        case .todoCountdown: return "To-Do & Countdown"
        case .taskIntegration: return "Tasks & Notes (Todoist/Obsidian…)"
        case .inboxMonitor: return "Mail & Chat (Gmail/Slack/Discord…)"
        case .photoFrame: return "Photo Frame (Local/Unsplash/Immich)"
        case .commuteDelivery: return "Commute & Package Tracking"
        case .worldClocks: return "World Clocks"
        case .miniCalendar: return "Mini Month Calendar"
        case .scratchpad: return "Sticky Scratchpad"
        case .multiCountdown: return "Multi-Countdown"
        case .quotesBanner: return "Quotes & Focus Banner"
        case .privacyMode: return "Privacy Mode Toggle"

        case .homeAssistant: return "Home Assistant"
        case .smartLightControl: return "Smart Lights & Plugs (Hue/Shelly…)"
        case .genericCamera: return "Live Camera (Frigate/RTSP/Reolink)"
        case .energyEV: return "Solar, Energy & EV"

        case .spotify: return "Spotify+"
        case .appleMusic: return "Apple Music"
        case .mediaServer: return "Media Server (Plex/Jellyfin/Tautulli)"
        case .entertainmentTracker: return "Twitch, YouTube, Trakt & Last.fm"
        case .gamingHub: return "Gaming & Minecraft Server"

        case .marketsTicker: return "Stocks & ETFs Ticker"
        case .cryptoFX: return "Crypto & Currency FX"
        case .personalFinance: return "Budget & Finance (YNAB/Firefly)"
        case .rssFeed: return "RSS & News Feed"
        case .redditFeed: return "Reddit & Hacker News"
        case .sportsLive: return "Live Sports & Formula 1"

        case .fitnessStats: return "Fitness & Wearables (Strava/Oura)"
        case .habitsTracker: return "Habits & Focus (Duolingo/WakaTime)"
        case .pomodoro: return "Pomodoro & Stopwatch"

        case .ollamaChat: return "Ollama AI Chat"
        case .aiCloudChat: return "AI Cloud Chat (OpenAI/Claude/Gemini…)"
        case .comfyUIQueue: return "ComfyUI / A1111 Queue"
        case .bambuLab: return "Bambu Lab 3D Printer"
        case .printer3D: return "3D Printer (Klipper/OctoPrint/Prusa)"
        case .creatorMetrics: return "Creator Revenue (Stripe/YT/Gumroad)"

        case .devWorkflow: return "Dev Workflows (GitHub/Linear/Vercel…)"
        case .dockerMonitor: return "Docker Containers"
        case .serverMonitor: return "Server & Uptime (Proxmox/Glances/Kuma)"
        case .dnsAdblock: return "Pi-hole / AdGuard Home"
        case .arrDownloads: return "*arr Stack & Torrents"
        case .systemStats: return "System & Battery"
        case .deepHardware: return "Deep Hardware & Bluetooth"
        case .networkMonitor: return "Network, Tailscale & Ping"
        case .audioControl: return "Volume & Audio Output"
        case .caffeine: return "Caffeine Keep-Awake"
        case .quickLauncher: return "Quick App Launcher"

        case .customCommand: return "REST / JSON API & Shell"
        case .webhookReceiver: return "Local Webhook Receiver"
        case .mqttClient: return "Generic MQTT Sensor/Switch"
        case .htmlEmbed: return "Sandboxed HTML / WebView"
        }
    }

    public var subtitle: String {
        switch self {
        case .clock: return "24h/12h clock, seconds, weekday & week number"
        case .weather: return "Open-Meteo / OpenWeatherMap current + 6h forecast"
        case .airQuality: return "AQI, PM2.5, UV & pollen via Open-Meteo or IQAir"
        case .notionCalendar: return "Events from shared Notion DBs (plus optional .ics merge)"
        case .appleCalendar: return "Native EventKit (iCloud, Google & Outlook calendars)"
        case .icalCalendar: return "Any Google / iCloud / Outlook private .ics calendar URL"
        case .appleReminders: return "Interactive macOS Reminders checklists via EventKit"
        case .todoCountdown: return "Clickable local checklist with pinned countdown"
        case .taskIntegration: return "Todoist, TickTick, Trello, Asana & Obsidian Local REST"
        case .inboxMonitor: return "Gmail, Outlook, Slack, Discord & Teams counters/previews"
        case .photoFrame: return "Local folder slideshow, Unsplash daily, or Immich album"
        case .commuteDelivery: return "Live commute ETA & 17TRACK / AfterShip package status"
        case .worldClocks: return "Multiple time zones with day/night badges"
        case .miniCalendar: return "Month grid with today highlight & event dots"
        case .scratchpad: return "Multi-line sticky note with one-click copy"
        case .multiCountdown: return "Track multiple deadlines, exams & trips"
        case .quotesBanner: return "Custom focus banner or rotating quotes"
        case .privacyMode: return "Blur selected private widgets on Desktop & Lock Screen • Touch ID / Password to unlock"

        case .homeAssistant: return "Live sensors + interactive switches, lights & climate"
        case .smartLightControl: return "Philips Hue, Shelly, WLED, Govee, Nanoleaf, SwitchBot, SmartThings"
        case .genericCamera: return "Frigate NVR snapshots or live RTSP/MJPEG (Reolink, Tapo…)"
        case .energyEV: return "Enphase, SolarEdge, Octopus Energy, Tesla & Emporia"

        case .spotify: return "Seek slider, real Spotify Liked sync, album tint & LRCLIB lyrics"
        case .appleMusic: return "Live Apple Music playback, artwork, seek & controls"
        case .mediaServer: return "Plex, Tautulli, Jellyfin, Emby & Audiobookshelf streams"
        case .entertainmentTracker: return "Twitch live channels, YouTube, Trakt, Letterboxd & Last.fm"
        case .gamingHub: return "Minecraft live server ping (zero key), Steam & Riot stats"

        case .marketsTicker: return "Yahoo Finance (free), Finnhub & Alpha Vantage sparklines"
        case .cryptoFX: return "CoinGecko, Coinbase, Binance & live ECB FX rates (free)"
        case .personalFinance: return "YNAB, Actual Budget & Firefly III balances & budgets"
        case .rssFeed: return "RSS 2.0 / Atom headlines (HN, MacRumors, BBC, custom)"
        case .redditFeed: return "Subreddit hot/top posts & Hacker News (zero key)"
        case .sportsLive: return "ESPN live scores & Formula 1 standings / next race (free)"

        case .fitnessStats: return "Strava weekly mileage, Oura sleep/readiness & Fitbit"
        case .habitsTracker: return "Duolingo streak (free), Habitica dailies & WakaTime coding"
        case .pomodoro: return "Focus/break timer & stopwatch with chime"

        case .ollamaChat: return "Chat with local & remote Ollama IPs + lock quick prompts"
        case .aiCloudChat: return "OpenAI, Claude, Gemini, OpenRouter (+ balance) & LM Studio"
        case .comfyUIQueue: return "ComfyUI & Automatic1111 live generation queue & VRAM"
        case .bambuLab: return "Cloud/LAN MQTT telemetry, live cover sync & 20fps camera"
        case .printer3D: return "Klipper Moonraker, OctoPrint, Prusa Connect & ESPHome"
        case .creatorMetrics: return "Stripe daily revenue, YouTube Studio, Gumroad, Patreon, Shopify"

        case .devWorkflow: return "GitHub, GitLab, Linear, Jira, Vercel, Cloudflare & Sentry"
        case .dockerMonitor: return "Live local Docker containers with Start/Stop controls"
        case .serverMonitor: return "Glances, Proxmox VE, Portainer, Uptime Kuma/Robot, NAS"
        case .dnsAdblock: return "Pi-hole & AdGuard Home blocked queries % & DNS stats"
        case .arrDownloads: return "Sonarr, Radarr, Lidarr calendar/queue & qBittorrent/Transmission"
        case .systemStats: return "Compact Battery, CPU, RAM & live network strip"
        case .deepHardware: return "Disks, battery temp/health/wattage & Bluetooth batteries"
        case .networkMonitor: return "LAN IP, Tailscale, VPN status & live ping sparkline"
        case .audioControl: return "System volume slider, mute & output device switcher"
        case .caffeine: return "Keep display awake with timed presets (30m / 1h / ∞)"
        case .quickLauncher: return "Launch apps, URLs or actions in one click"

        case .customCommand: return "Poll any REST/JSON endpoint (headers/paths) or shell script"
        case .webhookReceiver: return "Unique LAN/Tailscale HTTP POST hook for n8n/Zapier/scripts"
        case .mqttClient: return "Subscribe to any TCP/TLS MQTT topic + publish toggle"
        case .htmlEmbed: return "Sandboxed transparent WKWebView for HTML/JS or HTTPS embeds"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .clock: return "clock.fill"
        case .weather: return "cloud.sun.fill"
        case .airQuality: return "aqi.medium"
        case .notionCalendar: return "calendar"
        case .appleCalendar: return "calendar.badge.clock"
        case .icalCalendar: return "calendar.badge.plus"
        case .appleReminders: return "list.bullet.circle.fill"
        case .todoCountdown: return "checklist"
        case .taskIntegration: return "checkmark.square.fill"
        case .inboxMonitor: return "envelope.badge.fill"
        case .photoFrame: return "photo.on.rectangle.angled"
        case .commuteDelivery: return "shippingbox.fill"
        case .worldClocks: return "globe.americas.fill"
        case .miniCalendar: return "calendar.circle.fill"
        case .scratchpad: return "note.text"
        case .multiCountdown: return "hourglass"
        case .quotesBanner: return "quote.opening"
        case .privacyMode: return "eye.slash.circle.fill"

        case .homeAssistant: return "house.fill"
        case .smartLightControl: return "lightbulb.led.fill"
        case .genericCamera: return "video.fill"
        case .energyEV: return "bolt.car.fill"

        case .spotify: return "music.note"
        case .appleMusic: return "music.quarternote.3"
        case .mediaServer: return "play.tv.fill"
        case .entertainmentTracker: return "sparkles.tv.fill"
        case .gamingHub: return "gamecontroller.fill"

        case .marketsTicker: return "chart.line.uptrend.xyaxis"
        case .cryptoFX: return "bitcoinsign.circle.fill"
        case .personalFinance: return "creditcard.fill"
        case .rssFeed: return "newspaper.fill"
        case .redditFeed: return "bubble.left.and.bubble.right.fill"
        case .sportsLive: return "flag.checkered"

        case .fitnessStats: return "figure.run"
        case .habitsTracker: return "flame.fill"
        case .pomodoro: return "timer"

        case .ollamaChat: return "sparkles"
        case .aiCloudChat: return "brain.head.profile"
        case .comfyUIQueue: return "wand.and.stars"
        case .bambuLab: return "cube.transparent.fill"
        case .printer3D: return "printer.filled.and.paper"
        case .creatorMetrics: return "dollarsign.circle.fill"

        case .devWorkflow: return "chevron.left.forwardslash.chevron.right"
        case .dockerMonitor: return "shippingbox.circle.fill"
        case .serverMonitor: return "server.rack"
        case .dnsAdblock: return "shield.lefthalf.filled"
        case .arrDownloads: return "arrow.down.circle.fill"
        case .systemStats: return "gauge.medium"
        case .deepHardware: return "cpu.fill"
        case .networkMonitor: return "network"
        case .audioControl: return "speaker.wave.3.fill"
        case .caffeine: return "cup.and.saucer.fill"
        case .quickLauncher: return "square.grid.2x2.fill"

        case .customCommand: return "terminal.fill"
        case .webhookReceiver: return "arrow.down.to.line.circle.fill"
        case .mqttClient: return "antenna.radiowaves.left.and.right"
        case .htmlEmbed: return "globe"
        }
    }

    public var category: WidgetCategory {
        switch self {
        case .customCommand, .webhookReceiver, .mqttClient, .icalCalendar, .rssFeed, .htmlEmbed:
            return .universalConnectors
        case .clock, .weather, .airQuality, .notionCalendar, .appleCalendar, .appleReminders, .todoCountdown, .taskIntegration, .inboxMonitor, .photoFrame, .commuteDelivery, .worldClocks, .miniCalendar, .scratchpad, .multiCountdown, .quotesBanner, .privacyMode:
            return .essentialsAndProductivity
        case .homeAssistant, .smartLightControl, .genericCamera, .energyEV:
            return .smartHomeAndIoT
        case .spotify, .appleMusic, .mediaServer, .entertainmentTracker, .gamingHub:
            return .mediaAndGaming
        case .marketsTicker, .cryptoFX, .personalFinance, .redditFeed, .sportsLive:
            return .financeNewsSports
        case .fitnessStats, .habitsTracker, .pomodoro:
            return .healthAndHabits
        case .ollamaChat, .aiCloudChat, .comfyUIQueue, .bambuLab, .printer3D, .creatorMetrics:
            return .aiMakersCreators
        case .devWorkflow, .dockerMonitor, .serverMonitor, .dnsAdblock, .arrDownloads, .systemStats, .deepHardware, .networkMonitor, .audioControl, .caffeine, .quickLauncher:
            return .devAndSelfHosted
        }
    }

    public var defaultSize: CGSize {
        switch self {
        case .clock: return CGSize(width: 382, height: 112)
        case .weather: return CGSize(width: 382, height: 108)
        case .airQuality: return CGSize(width: 320, height: 130)
        case .notionCalendar, .appleCalendar, .icalCalendar: return CGSize(width: 382, height: 196)
        case .appleReminders, .taskIntegration: return CGSize(width: 340, height: 192)
        case .todoCountdown: return CGSize(width: 382, height: 192)
        case .inboxMonitor: return CGSize(width: 350, height: 176)
        case .commuteDelivery: return CGSize(width: 330, height: 146)
        case .spotify, .appleMusic: return CGSize(width: 382, height: 158)
        case .bambuLab, .printer3D: return CGSize(width: 382, height: 224)
        case .genericCamera: return CGSize(width: 360, height: 226)
        case .ollamaChat, .aiCloudChat: return CGSize(width: 390, height: 270)
        case .homeAssistant, .smartLightControl: return CGSize(width: 350, height: 184)
        case .energyEV: return CGSize(width: 330, height: 148)
        case .mediaServer, .entertainmentTracker, .gamingHub: return CGSize(width: 350, height: 178)
        case .marketsTicker, .cryptoFX: return CGSize(width: 350, height: 178)
        case .personalFinance: return CGSize(width: 340, height: 162)
        case .sportsLive: return CGSize(width: 360, height: 194)
        case .fitnessStats, .habitsTracker: return CGSize(width: 320, height: 150)
        case .comfyUIQueue, .creatorMetrics: return CGSize(width: 340, height: 156)
        case .devWorkflow, .dockerMonitor, .serverMonitor, .arrDownloads: return CGSize(width: 360, height: 190)
        case .dnsAdblock: return CGSize(width: 320, height: 142)
        case .systemStats: return CGSize(width: 382, height: 68)
        case .deepHardware: return CGSize(width: 360, height: 184)
        case .pomodoro: return CGSize(width: 280, height: 148)
        case .audioControl: return CGSize(width: 310, height: 124)
        case .caffeine: return CGSize(width: 270, height: 108)
        case .worldClocks: return CGSize(width: 300, height: 168)
        case .rssFeed, .redditFeed: return CGSize(width: 370, height: 204)
        case .quickLauncher: return CGSize(width: 320, height: 124)
        case .miniCalendar: return CGSize(width: 290, height: 232)
        case .scratchpad: return CGSize(width: 310, height: 176)
        case .multiCountdown: return CGSize(width: 320, height: 172)
        case .networkMonitor: return CGSize(width: 330, height: 138)
        case .photoFrame: return CGSize(width: 300, height: 210)
        case .quotesBanner: return CGSize(width: 420, height: 96)
        case .privacyMode: return CGSize(width: 270, height: 108)
        case .customCommand, .webhookReceiver, .mqttClient: return CGSize(width: 340, height: 156)
        case .htmlEmbed: return CGSize(width: 380, height: 240)
        }
    }

    public var minimumSize: CGSize {
        switch self {
        case .systemStats, .caffeine, .quotesBanner, .privacyMode:
            return CGSize(width: 205, height: 64)
        case .clock, .weather, .audioControl, .quickLauncher:
            return CGSize(width: 220, height: 84)
        case .spotify, .appleMusic, .bambuLab, .printer3D, .ollamaChat, .aiCloudChat, .miniCalendar, .htmlEmbed:
            return CGSize(width: 260, height: 136)
        default:
            return CGSize(width: 220, height: 96)
        }
    }

    public var supportsDesktopKeyboardInput: Bool {
        self == .ollamaChat || self == .aiCloudChat || self == .scratchpad || self == .htmlEmbed || self == .privacyMode
    }
}

public enum WidgetCategory: String, CaseIterable, Identifiable {
    case universalConnectors = "Universal Connectors"
    case essentialsAndProductivity = "Essentials & Productivity"
    case smartHomeAndIoT = "Smart Home & IoT"
    case mediaAndGaming = "Media & Gaming"
    case financeNewsSports = "Finance, News & Sports"
    case healthAndHabits = "Health & Habits"
    case aiMakersCreators = "AI, Makers & Creators"
    case devAndSelfHosted = "Dev, IT & Self-Hosted"

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .universalConnectors: return "point.3.connected.trianglepath.dotted"
        case .essentialsAndProductivity: return "calendar"
        case .smartHomeAndIoT: return "house.fill"
        case .mediaAndGaming: return "play.circle.fill"
        case .financeNewsSports: return "chart.line.uptrend.xyaxis"
        case .healthAndHabits: return "heart.circle.fill"
        case .aiMakersCreators: return "sparkles"
        case .devAndSelfHosted: return "server.rack"
        }
    }
}

// MARK: - Visibility, Materials, Adaptive Color Source & Styling

public enum WidgetVisibility: String, Codable, CaseIterable, Identifiable {
    case both = "both"
    case lockScreenOnly = "lockOnly"
    case desktopOnly = "desktopOnly"

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .both: return "Both (Desktop & Lock)"
        case .lockScreenOnly: return "Lock Screen Only"
        case .desktopOnly: return "Desktop Only"
        }
    }
}

public enum AdaptiveColorSource: String, Codable, CaseIterable, Identifiable {
    case auto
    case spotifySong
    case spotifyAccentOnly
    case weather
    case custom

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .auto: return "Auto (Default)"
        case .spotifySong: return "Spotify Song Color"
        case .spotifyAccentOnly: return "Spotify Song Accent Only"
        case .weather: return "Weather Sky Color"
        case .custom: return "Custom Colors"
        }
    }
}

public enum GlassMaterialChoice: String, Codable, CaseIterable, Identifiable {
    case hudWindow
    case underWindowBackground
    case popover
    case sidebar
    case fullScreenUI
    case none

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .hudWindow: return "HUD Glass"
        case .underWindowBackground: return "Ultra Thin"
        case .popover: return "Popover Frost"
        case .sidebar: return "Sidebar Frosted"
        case .fullScreenUI: return "Full-Screen Dark"
        case .none: return "No Blur"
        }
    }

    public var nsMaterial: NSVisualEffectView.Material? {
        switch self {
        case .hudWindow: return .hudWindow
        case .underWindowBackground: return .underWindowBackground
        case .popover: return .popover
        case .sidebar: return .sidebar
        case .fullScreenUI: return .fullScreenUI
        case .none: return nil
        }
    }
}

public enum BackgroundMode: String, Codable, CaseIterable, Identifiable {
    case adaptiveGlass
    case customGlass
    case solid
    case gradient
    case borderless

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .adaptiveGlass: return "Adaptive Tinted Glass"
        case .customGlass: return "Custom Tinted Glass"
        case .solid: return "Solid Translucent"
        case .gradient: return "Custom Gradient"
        case .borderless: return "Borderless Floating"
        }
    }
}

public enum FontStyleChoice: String, Codable, CaseIterable, Identifiable {
    case rounded
    case system
    case monospaced
    case serif

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .rounded: return "SF Rounded"
        case .system: return "SF Pro"
        case .monospaced: return "SF Mono"
        case .serif: return "New York Serif"
        }
    }

    public var swiftUIDesign: Font.Design {
        switch self {
        case .rounded: return .rounded
        case .system: return .default
        case .monospaced: return .monospaced
        case .serif: return .serif
        }
    }
}

public struct BoxStyle: Codable, Equatable {
    public var useGlobalTheme: Bool = true
    public var colorSource: AdaptiveColorSource = .auto
    public var backgroundMode: BackgroundMode = .adaptiveGlass
    public var material: GlassMaterialChoice = .hudWindow
    public var backgroundOpacity: Double = 0.56
    public var tintStrength: Double = 0.22
    public var primaryColorHex: String = "#3B82F6"
    public var secondaryColorHex: String = "#1E1B4B"
    public var accentColorHex: String = "#60A5FA"
    public var textColorHex: String = "#FFFFFF"
    public var secondaryTextOpacity: Double = 0.72
    public var cornerRadius: Double = 18
    public var borderWidth: Double = 1.0
    public var borderColorHex: String = "#FFFFFF"
    public var borderOpacity: Double = 0.24
    public var shadowRadius: Double = 10
    public var shadowOpacity: Double = 0.28
    public var gradientAngle: Double = 135
    public var outerGlowRadius: Double = 0
    public var outerGlowOpacity: Double = 0.0
    public var paddingHorizontal: Double = 15
    public var paddingVertical: Double = 12
    public var fontStyle: FontStyleChoice = .rounded
    public var fontScale: Double = 1.0

    // v3 Rich Per-Box Customizations
    public var hideHeader: Bool = false
    public var redactOnLockScreen: Bool = false
    public var blurInPrivacyMode: Bool = false
    public var hoverAutoDimEnabled: Bool = false
    public var idleOpacity: Double = 0.45
    public var backgroundImagePath: String = ""
    public var backgroundImageOpacity: Double = 0.35
    public var backgroundImageBlur: Double = 0.0
    public var breathingGlowWhenActive: Bool = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = BoxStyle()
        useGlobalTheme = try c.decodeIfPresent(Bool.self, forKey: .useGlobalTheme) ?? d.useGlobalTheme
        colorSource = try c.decodeIfPresent(AdaptiveColorSource.self, forKey: .colorSource) ?? d.colorSource
        backgroundMode = try c.decodeIfPresent(BackgroundMode.self, forKey: .backgroundMode) ?? d.backgroundMode
        material = try c.decodeIfPresent(GlassMaterialChoice.self, forKey: .material) ?? d.material
        backgroundOpacity = try c.decodeIfPresent(Double.self, forKey: .backgroundOpacity) ?? d.backgroundOpacity
        tintStrength = try c.decodeIfPresent(Double.self, forKey: .tintStrength) ?? d.tintStrength
        primaryColorHex = try c.decodeIfPresent(String.self, forKey: .primaryColorHex) ?? d.primaryColorHex
        secondaryColorHex = try c.decodeIfPresent(String.self, forKey: .secondaryColorHex) ?? d.secondaryColorHex
        accentColorHex = try c.decodeIfPresent(String.self, forKey: .accentColorHex) ?? d.accentColorHex
        textColorHex = try c.decodeIfPresent(String.self, forKey: .textColorHex) ?? d.textColorHex
        secondaryTextOpacity = try c.decodeIfPresent(Double.self, forKey: .secondaryTextOpacity) ?? d.secondaryTextOpacity
        cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? d.cornerRadius
        borderWidth = try c.decodeIfPresent(Double.self, forKey: .borderWidth) ?? d.borderWidth
        borderColorHex = try c.decodeIfPresent(String.self, forKey: .borderColorHex) ?? d.borderColorHex
        borderOpacity = try c.decodeIfPresent(Double.self, forKey: .borderOpacity) ?? d.borderOpacity
        shadowRadius = try c.decodeIfPresent(Double.self, forKey: .shadowRadius) ?? d.shadowRadius
        shadowOpacity = try c.decodeIfPresent(Double.self, forKey: .shadowOpacity) ?? d.shadowOpacity
        gradientAngle = try c.decodeIfPresent(Double.self, forKey: .gradientAngle) ?? d.gradientAngle
        outerGlowRadius = try c.decodeIfPresent(Double.self, forKey: .outerGlowRadius) ?? d.outerGlowRadius
        outerGlowOpacity = try c.decodeIfPresent(Double.self, forKey: .outerGlowOpacity) ?? d.outerGlowOpacity
        paddingHorizontal = try c.decodeIfPresent(Double.self, forKey: .paddingHorizontal) ?? d.paddingHorizontal
        paddingVertical = try c.decodeIfPresent(Double.self, forKey: .paddingVertical) ?? d.paddingVertical
        fontStyle = try c.decodeIfPresent(FontStyleChoice.self, forKey: .fontStyle) ?? d.fontStyle
        fontScale = try c.decodeIfPresent(Double.self, forKey: .fontScale) ?? d.fontScale
        hideHeader = try c.decodeIfPresent(Bool.self, forKey: .hideHeader) ?? d.hideHeader
        redactOnLockScreen = try c.decodeIfPresent(Bool.self, forKey: .redactOnLockScreen) ?? d.redactOnLockScreen
        blurInPrivacyMode = try c.decodeIfPresent(Bool.self, forKey: .blurInPrivacyMode) ?? d.blurInPrivacyMode
        hoverAutoDimEnabled = try c.decodeIfPresent(Bool.self, forKey: .hoverAutoDimEnabled) ?? d.hoverAutoDimEnabled
        idleOpacity = try c.decodeIfPresent(Double.self, forKey: .idleOpacity) ?? d.idleOpacity
        backgroundImagePath = try c.decodeIfPresent(String.self, forKey: .backgroundImagePath) ?? d.backgroundImagePath
        backgroundImageOpacity = try c.decodeIfPresent(Double.self, forKey: .backgroundImageOpacity) ?? d.backgroundImageOpacity
        backgroundImageBlur = try c.decodeIfPresent(Double.self, forKey: .backgroundImageBlur) ?? d.backgroundImageBlur
        breathingGlowWhenActive = try c.decodeIfPresent(Bool.self, forKey: .breathingGlowWhenActive) ?? d.breathingGlowWhenActive
    }
}

// MARK: - Per-Widget Specific Settings

public struct WorldClockEntry: Identifiable, Codable, Equatable {
    public var id: UUID = UUID()
    public var label: String
    public var timeZoneIdentifier: String
    public init(id: UUID = UUID(), label: String, timeZoneIdentifier: String) {
        self.id = id; self.label = label; self.timeZoneIdentifier = timeZoneIdentifier
    }
}

public struct LauncherItem: Identifiable, Codable, Equatable {
    public var id: UUID = UUID()
    public var label: String
    public var sfSymbol: String
    public var target: String
    public var colorHex: String
    public init(id: UUID = UUID(), label: String, sfSymbol: String, target: String, colorHex: String = "#60A5FA") {
        self.id = id; self.label = label; self.sfSymbol = sfSymbol; self.target = target; self.colorHex = colorHex
    }
}

public struct CountdownTarget: Identifiable, Codable, Equatable {
    public var id: UUID = UUID()
    public var title: String
    public var targetDate: Date
    public var colorHex: String
    public init(id: UUID = UUID(), title: String, targetDate: Date, colorHex: String = "#60A5FA") {
        self.id = id; self.title = title; self.targetDate = targetDate; self.colorHex = colorHex
    }
}

public enum CustomCommandMode: String, Codable, CaseIterable, Identifiable {
    case shell
    case httpJSON
    public var id: String { rawValue }
    public var label: String { self == .shell ? "Shell Command" : "HTTP JSON API" }
}

public struct WidgetSpecificSettings: Codable, Equatable {
    // Clock
    public var use24HourClock: Bool = true
    public var showSeconds: Bool = true
    public var showWeekNumber: Bool = true
    public var showDate: Bool = true

    // Weather & Air Quality
    public var weatherCity: String = "Madrid"
    public var weatherLatitude: Double = 40.4168
    public var weatherLongitude: Double = -3.7038
    public var temperatureUnit: String = "C"
    public var showHourlyForecast: Bool = false
    public var weatherProviderID: String = "open-meteo" // "open-meteo", "openweathermap", "iqair"

    // Calendars (Notion / Apple / iCal)
    public var maxEvents: Int = 5
    public var icalFeedURLs: String = "" // newline-separated .ics URLs
    public var mergeAppleAndICalIntoNotion: Bool = true
    public var includePastNotionFallback: Bool = false

    // Bambu Lab & 3D Printers
    public var bambuPrinterSerial: String = ""
    public var printer3DProvider: String = "klipper" // "klipper", "octoprint", "prusaconnect", "esphome"

    // Ollama & Cloud AI Chat
    public var ollamaHostID: UUID? = nil
    public var ollamaModel: String = ""
    public var ollamaSystemPrompt: String = "You are a concise desktop assistant. Keep replies brief (1-4 short sentences)."
    public var ollamaQuickPrompts: [String] = ["Give me a 1-line tip", "Summarize today's focus", "Quick brain teaser"]
    public var aiCloudProvider: String = "openrouter" // "openai", "anthropic", "gemini", "openrouter", "lmstudio"
    public var aiCloudModel: String = "openai/gpt-4o-mini"

    // Pomodoro
    public var pomodoroFocusMinutes: Int = 25
    public var pomodoroBreakMinutes: Int = 5

    // World Clocks
    public var worldClocks: [WorldClockEntry] = [
        WorldClockEntry(label: "Madrid", timeZoneIdentifier: "Europe/Madrid"),
        WorldClockEntry(label: "New York", timeZoneIdentifier: "America/New_York"),
        WorldClockEntry(label: "Tokyo", timeZoneIdentifier: "Asia/Tokyo"),
        WorldClockEntry(label: "London", timeZoneIdentifier: "Europe/London")
    ]

    // RSS / Reddit
    public var rssFeedURL: String = "https://hnrss.org/frontpage"
    public var rssFeedTitle: String = "Hacker News"
    public var rssMaxItems: Int = 4
    public var subreddit: String = "technology" // or "hackernews"

    // Quick Launcher
    public var launcherItems: [LauncherItem] = [
        LauncherItem(label: "Spotify", sfSymbol: "music.note", target: "/Applications/Spotify.app", colorHex: "#22C55E"),
        LauncherItem(label: "Bambu", sfSymbol: "cube.transparent", target: "/Applications/BambuStudio.app", colorHex: "#10B981"),
        LauncherItem(label: "Notion", sfSymbol: "doc.text", target: "/Applications/Notion.app", colorHex: "#E2E8F0"),
        LauncherItem(label: "VS Code", sfSymbol: "chevron.left.forwardslash.chevron.right", target: "/Applications/Visual Studio Code.app", colorHex: "#38BDF8"),
        LauncherItem(label: "Terminal", sfSymbol: "terminal", target: "/Applications/iTerm.app", colorHex: "#A78BFA"),
        LauncherItem(label: "Lock", sfSymbol: "lock.fill", target: "action:lock", colorHex: "#F59E0B")
    ]

    // Scratchpad
    public var scratchpadText: String = "Quick scratchpad — click on Desktop to edit, or copy with one click."

    // Multi-Countdown
    public var multiCountdowns: [CountdownTarget] = [
        CountdownTarget(
            title: "New Year 2027",
            targetDate: Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1)) ?? Date().addingTimeInterval(86400 * 4),
            colorHex: "#60A5FA"
        )
    ]

    // Network Monitor
    public var pingHost: String = "1.1.1.1"

    // Photo Frame (Local / Unsplash / Immich)
    public var photoSource: String = "local" // "local", "unsplash", "immich"
    public var photoPath: String = ""
    public var photoQuery: String = "minimalist dark landscape"
    public var photoSlideshowSeconds: Int = 30
    public var photoShowCaption: Bool = false

    // Quotes Banner
    public var quoteUseCustomText: Bool = false
    public var quoteCustomText: String = "Build things that make every glance effortless."
    public var quoteAuthor: String = "Daily Focus"

    // Custom REST/JSON & Shell
    public var customMode: CustomCommandMode = .shell
    public var customShellCommand: String = "echo \"UPTIME=$(uptime | sed 's/.*up //' | cut -d, -f1)\"; echo \"LOAD=$(sysctl -n vm.loadavg | awk '{print $2}')\""
    public var customHTTPURL: String = "https://api.coinbase.com/v2/prices/BTC-EUR/spot"
    public var customHTTPHeaders: String = "" // "Header: Value" lines
    public var customJSONPath: String = "data.amount"
    public var customValuePrefix: String = "€"
    public var customValueSuffix: String = ""
    public var customRefreshSeconds: Int = 30

    // Universal Connectors: MQTT & HTML/WebView
    public var mqttBrokerHost: String = "127.0.0.1"
    public var mqttBrokerPort: Int = 1883
    public var mqttUseTLS: Bool = false
    public var mqttUsername: String = ""
    public var mqttPassword: String = ""
    public var mqttTopic: String = "home/sensors/#"
    public var mqttJSONPath: String = ""
    public var mqttPublishTopic: String = ""
    public var mqttPublishPayload: String = "TOGGLE"
    public var htmlEmbedMode: String = "inline" // "inline" or "url"
    public var htmlEmbedContent: String = "<div style='font-family:-apple-system;color:white;padding:8px'><h3 style='margin:0 0 6px'>Sandboxed HTML</h3><p style='opacity:.75;margin:0;font-size:12px'>Edit inline HTML/CSS/JS or switch to any HTTPS embed URL.</p></div>"
    public var htmlEmbedURL: String = "https://wttr.in/Madrid?format=3"

    // Generic Service Sub-Provider Selectors (covers all 7 categories cleanly!)
    public var serviceProvider: String = "" // e.g. "todoist", "github", "pihole", "plex", "strava", "duolingo", "espn", "f1", "yahoo", "coingecko", etc.
    public var serviceQuery: String = ""    // e.g. symbols "AAPL,NVDA,MSFT", crypto "bitcoin,ethereum,solana", HA entity IDs, Minecraft "mc.hypixel.net:25565", Duolingo username, ESPN league "esp.1", etc.
    public var serviceExtra: String = ""    // e.g. secondary filter, currency "EUR", camera URL, tracking number

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WidgetSpecificSettings()
        use24HourClock = try c.decodeIfPresent(Bool.self, forKey: .use24HourClock) ?? d.use24HourClock
        showSeconds = try c.decodeIfPresent(Bool.self, forKey: .showSeconds) ?? d.showSeconds
        showWeekNumber = try c.decodeIfPresent(Bool.self, forKey: .showWeekNumber) ?? d.showWeekNumber
        showDate = try c.decodeIfPresent(Bool.self, forKey: .showDate) ?? d.showDate
        weatherCity = try c.decodeIfPresent(String.self, forKey: .weatherCity) ?? d.weatherCity
        weatherLatitude = try c.decodeIfPresent(Double.self, forKey: .weatherLatitude) ?? d.weatherLatitude
        weatherLongitude = try c.decodeIfPresent(Double.self, forKey: .weatherLongitude) ?? d.weatherLongitude
        temperatureUnit = try c.decodeIfPresent(String.self, forKey: .temperatureUnit) ?? d.temperatureUnit
        showHourlyForecast = try c.decodeIfPresent(Bool.self, forKey: .showHourlyForecast) ?? d.showHourlyForecast
        weatherProviderID = try c.decodeIfPresent(String.self, forKey: .weatherProviderID) ?? d.weatherProviderID
        maxEvents = try c.decodeIfPresent(Int.self, forKey: .maxEvents) ?? d.maxEvents
        icalFeedURLs = try c.decodeIfPresent(String.self, forKey: .icalFeedURLs) ?? d.icalFeedURLs
        mergeAppleAndICalIntoNotion = try c.decodeIfPresent(Bool.self, forKey: .mergeAppleAndICalIntoNotion) ?? d.mergeAppleAndICalIntoNotion
        includePastNotionFallback = try c.decodeIfPresent(Bool.self, forKey: .includePastNotionFallback) ?? d.includePastNotionFallback
        bambuPrinterSerial = try c.decodeIfPresent(String.self, forKey: .bambuPrinterSerial) ?? d.bambuPrinterSerial
        printer3DProvider = try c.decodeIfPresent(String.self, forKey: .printer3DProvider) ?? d.printer3DProvider
        ollamaHostID = try c.decodeIfPresent(UUID.self, forKey: .ollamaHostID)
        ollamaModel = try c.decodeIfPresent(String.self, forKey: .ollamaModel) ?? d.ollamaModel
        ollamaSystemPrompt = try c.decodeIfPresent(String.self, forKey: .ollamaSystemPrompt) ?? d.ollamaSystemPrompt
        ollamaQuickPrompts = try c.decodeIfPresent([String].self, forKey: .ollamaQuickPrompts) ?? d.ollamaQuickPrompts
        aiCloudProvider = try c.decodeIfPresent(String.self, forKey: .aiCloudProvider) ?? d.aiCloudProvider
        aiCloudModel = try c.decodeIfPresent(String.self, forKey: .aiCloudModel) ?? d.aiCloudModel
        pomodoroFocusMinutes = try c.decodeIfPresent(Int.self, forKey: .pomodoroFocusMinutes) ?? d.pomodoroFocusMinutes
        pomodoroBreakMinutes = try c.decodeIfPresent(Int.self, forKey: .pomodoroBreakMinutes) ?? d.pomodoroBreakMinutes
        worldClocks = try c.decodeIfPresent([WorldClockEntry].self, forKey: .worldClocks) ?? d.worldClocks
        rssFeedURL = try c.decodeIfPresent(String.self, forKey: .rssFeedURL) ?? d.rssFeedURL
        rssFeedTitle = try c.decodeIfPresent(String.self, forKey: .rssFeedTitle) ?? d.rssFeedTitle
        rssMaxItems = try c.decodeIfPresent(Int.self, forKey: .rssMaxItems) ?? d.rssMaxItems
        subreddit = try c.decodeIfPresent(String.self, forKey: .subreddit) ?? d.subreddit
        launcherItems = try c.decodeIfPresent([LauncherItem].self, forKey: .launcherItems) ?? d.launcherItems
        scratchpadText = try c.decodeIfPresent(String.self, forKey: .scratchpadText) ?? d.scratchpadText
        multiCountdowns = try c.decodeIfPresent([CountdownTarget].self, forKey: .multiCountdowns) ?? d.multiCountdowns
        pingHost = try c.decodeIfPresent(String.self, forKey: .pingHost) ?? d.pingHost
        photoSource = try c.decodeIfPresent(String.self, forKey: .photoSource) ?? d.photoSource
        photoPath = try c.decodeIfPresent(String.self, forKey: .photoPath) ?? d.photoPath
        photoQuery = try c.decodeIfPresent(String.self, forKey: .photoQuery) ?? d.photoQuery
        photoSlideshowSeconds = try c.decodeIfPresent(Int.self, forKey: .photoSlideshowSeconds) ?? d.photoSlideshowSeconds
        photoShowCaption = try c.decodeIfPresent(Bool.self, forKey: .photoShowCaption) ?? d.photoShowCaption
        quoteUseCustomText = try c.decodeIfPresent(Bool.self, forKey: .quoteUseCustomText) ?? d.quoteUseCustomText
        quoteCustomText = try c.decodeIfPresent(String.self, forKey: .quoteCustomText) ?? d.quoteCustomText
        quoteAuthor = try c.decodeIfPresent(String.self, forKey: .quoteAuthor) ?? d.quoteAuthor
        customMode = try c.decodeIfPresent(CustomCommandMode.self, forKey: .customMode) ?? d.customMode
        customShellCommand = try c.decodeIfPresent(String.self, forKey: .customShellCommand) ?? d.customShellCommand
        customHTTPURL = try c.decodeIfPresent(String.self, forKey: .customHTTPURL) ?? d.customHTTPURL
        customHTTPHeaders = try c.decodeIfPresent(String.self, forKey: .customHTTPHeaders) ?? d.customHTTPHeaders
        customJSONPath = try c.decodeIfPresent(String.self, forKey: .customJSONPath) ?? d.customJSONPath
        customValuePrefix = try c.decodeIfPresent(String.self, forKey: .customValuePrefix) ?? d.customValuePrefix
        customValueSuffix = try c.decodeIfPresent(String.self, forKey: .customValueSuffix) ?? d.customValueSuffix
        customRefreshSeconds = try c.decodeIfPresent(Int.self, forKey: .customRefreshSeconds) ?? d.customRefreshSeconds
        mqttBrokerHost = try c.decodeIfPresent(String.self, forKey: .mqttBrokerHost) ?? d.mqttBrokerHost
        mqttBrokerPort = try c.decodeIfPresent(Int.self, forKey: .mqttBrokerPort) ?? d.mqttBrokerPort
        mqttUseTLS = try c.decodeIfPresent(Bool.self, forKey: .mqttUseTLS) ?? d.mqttUseTLS
        mqttUsername = try c.decodeIfPresent(String.self, forKey: .mqttUsername) ?? d.mqttUsername
        mqttPassword = try c.decodeIfPresent(String.self, forKey: .mqttPassword) ?? d.mqttPassword
        mqttTopic = try c.decodeIfPresent(String.self, forKey: .mqttTopic) ?? d.mqttTopic
        mqttJSONPath = try c.decodeIfPresent(String.self, forKey: .mqttJSONPath) ?? d.mqttJSONPath
        mqttPublishTopic = try c.decodeIfPresent(String.self, forKey: .mqttPublishTopic) ?? d.mqttPublishTopic
        mqttPublishPayload = try c.decodeIfPresent(String.self, forKey: .mqttPublishPayload) ?? d.mqttPublishPayload
        htmlEmbedMode = try c.decodeIfPresent(String.self, forKey: .htmlEmbedMode) ?? d.htmlEmbedMode
        htmlEmbedContent = try c.decodeIfPresent(String.self, forKey: .htmlEmbedContent) ?? d.htmlEmbedContent
        htmlEmbedURL = try c.decodeIfPresent(String.self, forKey: .htmlEmbedURL) ?? d.htmlEmbedURL
        serviceProvider = try c.decodeIfPresent(String.self, forKey: .serviceProvider) ?? d.serviceProvider
        serviceQuery = try c.decodeIfPresent(String.self, forKey: .serviceQuery) ?? d.serviceQuery
        serviceExtra = try c.decodeIfPresent(String.self, forKey: .serviceExtra) ?? d.serviceExtra
    }
}

// MARK: - Widget Instance & Layout Profile

public struct WidgetInstance: Identifiable, Codable, Equatable {
    public var id: UUID = UUID()
    public var kind: WidgetKind
    public var customTitle: String = ""
    public var displayName: String = "LG ULTRAWIDE"
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var zIndex: Int = 0
    public var isLockedPosition: Bool = false
    public var clickThrough: Bool = false
    public var visibility: WidgetVisibility = .both
    public var refreshIntervalOverrideSeconds: Int? = nil
    public var style: BoxStyle = BoxStyle()
    public var settings: WidgetSpecificSettings = WidgetSpecificSettings()

    public init(
        id: UUID = UUID(),
        kind: WidgetKind,
        customTitle: String = "",
        displayName: String = "LG ULTRAWIDE",
        x: Double,
        y: Double,
        width: Double? = nil,
        height: Double? = nil,
        zIndex: Int = 0,
        isLockedPosition: Bool = false,
        clickThrough: Bool = false,
        visibility: WidgetVisibility = .both,
        refreshIntervalOverrideSeconds: Int? = nil,
        style: BoxStyle = BoxStyle(),
        settings: WidgetSpecificSettings = WidgetSpecificSettings()
    ) {
        self.id = id
        self.kind = kind
        self.customTitle = customTitle
        self.displayName = displayName
        self.x = x
        self.y = y
        self.width = width ?? Double(kind.defaultSize.width)
        self.height = height ?? Double(kind.defaultSize.height)
        self.zIndex = zIndex
        self.isLockedPosition = isLockedPosition
        self.clickThrough = clickThrough
        self.visibility = visibility
        self.refreshIntervalOverrideSeconds = refreshIntervalOverrideSeconds
        self.style = style
        self.settings = settings
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decode(WidgetKind.self, forKey: .kind)
        customTitle = try c.decodeIfPresent(String.self, forKey: .customTitle) ?? ""
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName) ?? "LG ULTRAWIDE"
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 28
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 28
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? Double(kind.defaultSize.width)
        height = try c.decodeIfPresent(Double.self, forKey: .height) ?? Double(kind.defaultSize.height)
        zIndex = try c.decodeIfPresent(Int.self, forKey: .zIndex) ?? 0
        isLockedPosition = try c.decodeIfPresent(Bool.self, forKey: .isLockedPosition) ?? false
        clickThrough = try c.decodeIfPresent(Bool.self, forKey: .clickThrough) ?? false
        visibility = try c.decodeIfPresent(WidgetVisibility.self, forKey: .visibility) ?? .both
        refreshIntervalOverrideSeconds = try c.decodeIfPresent(Int.self, forKey: .refreshIntervalOverrideSeconds)
        style = try c.decodeIfPresent(BoxStyle.self, forKey: .style) ?? BoxStyle()
        settings = try c.decodeIfPresent(WidgetSpecificSettings.self, forKey: .settings) ?? WidgetSpecificSettings()
    }

    public var effectiveTitle: String {
        let t = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? kind.displayName : t
    }
}

public struct LayoutProfile: Identifiable, Codable, Equatable {
    public var id: UUID = UUID()
    public var name: String
    public var globalTheme: BoxStyle = BoxStyle()
    public var widgets: [WidgetInstance]

    public init(id: UUID = UUID(), name: String, globalTheme: BoxStyle = BoxStyle(), widgets: [WidgetInstance]) {
        self.id = id
        self.name = name
        self.globalTheme = globalTheme
        self.widgets = widgets
    }
}

// MARK: - Unified Integration Credential Vault & Specific Models

public struct IntegrationCredential: Codable, Equatable {
    public var baseURL: String = ""
    public var apiKey: String = ""
    public var username: String = ""
    public var extra: String = ""

    public init(baseURL: String = "", apiKey: String = "", username: String = "", extra: String = "") {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.username = username
        self.extra = extra
    }

    public var isConfigured: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct SavedWindowFrame: Codable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

public struct OllamaHostConfig: Identifiable, Codable, Equatable {
    public var id: UUID = UUID()
    public var name: String
    public var baseURL: String

    public init(id: UUID = UUID(), name: String, baseURL: String) {
        self.id = id; self.name = name; self.baseURL = baseURL
    }
}

public enum BambuCameraProtocol: String, Codable, CaseIterable, Identifiable {
    case auto
    case port6000JPEG
    case rtsp322
    case customURL

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .auto: return "Auto (by Model)"
        case .port6000JPEG: return "A1 / P1 Series (TLS Port 6000)"
        case .rtsp322: return "X1 / H2D Series (RTSPS Port 322)"
        case .customURL: return "Custom Camera URL"
        }
    }
}

public struct BambuPrinterConfig: Identifiable, Codable, Equatable {
    public var id: String { serial }
    public var serial: String
    public var name: String
    public var model: String
    public var lanIP: String = ""
    public var accessCode: String = ""
    public var cameraProtocol: BambuCameraProtocol = .auto
    public var customCameraURL: String = ""
    public var preferLANMQTT: Bool = false

    public init(
        serial: String,
        name: String,
        model: String = "",
        lanIP: String = "",
        accessCode: String = "",
        cameraProtocol: BambuCameraProtocol = .auto,
        customCameraURL: String = "",
        preferLANMQTT: Bool = false
    ) {
        self.serial = serial
        self.name = name
        self.model = model
        self.lanIP = lanIP
        self.accessCode = accessCode
        self.cameraProtocol = cameraProtocol
        self.customCameraURL = customCameraURL
        self.preferLANMQTT = preferLANMQTT
    }

    public var resolvedCameraProtocol: BambuCameraProtocol {
        if cameraProtocol != .auto { return cameraProtocol }
        let upper = model.uppercased()
        if upper.contains("X1") || upper.contains("H2") || upper.contains("BL-P001") {
            return .rtsp322
        }
        return .port6000JPEG
    }
}
