import SwiftUI

/// Routes all 56 `WidgetKind`s to their dedicated modular SwiftUI views wrapped inside
/// `AdaptiveGlassCard` with full v3 styling (Spotify Song Color, Privacy Shield, Hover Auto-Dim,
/// Breathing Active Glow, and subtle Desktop Hover-Only Refresh button).
struct WidgetRenderer: View {
    @ObservedObject var store: WidgetStore
    let widgetID: UUID
    let isLockScreen: Bool
    let isStudioPreview: Bool
    var overrideSize: CGSize? = nil

    var body: some View {
        if let instance = store.widget(for: widgetID) {
            let style = ThemeEngine.resolvedStyle(for: instance, globalTheme: store.config.activeProfile.globalTheme)
            let palette = ThemeEngine.resolvedPalette(
                for: instance,
                style: style,
                weatherPalette: store.leftPalette,
                spotifyPalette: store.rightPalette
            )
            let targetW = overrideSize?.width ?? CGFloat(instance.width)
            let targetH = overrideSize?.height ?? CGFloat(instance.height)

            let isPrivacyBlur = ThemeEngine.shouldBlurForPrivacyMode(
                kind: instance.kind,
                style: style,
                isPrivacyModeEnabled: store.config.isPrivacyModeEnabled,
                isStudioPreview: isStudioPreview
            )

            AdaptiveGlassCard(
                style: style,
                palette: palette,
                isLockScreen: isLockScreen,
                isStudioPreview: isStudioPreview,
                isPrivacyModeBlur: isPrivacyBlur,
                isActiveHighlight: isWidgetCurrentlyActive(instance),
                onManualRefresh: Self.supportsFloatingRefreshPill(instance.kind)
                    ? { Task { await store.refreshProvider(for: instance) } }
                    : nil
            ) {
                widgetContent(for: instance, style: style, palette: palette)
            }
            .frame(width: targetW, height: targetH)
            .padding(isStudioPreview ? 0 : 12)
            .environment(\.colorScheme, .dark)
        }
    }

    /// Only show the floating top-rim Refresh pill on widgets that fetch refreshable data
    /// and do NOT already provide their own built-in header refresh button (e.g. Ollama, CustomCommand).
    private static func supportsFloatingRefreshPill(_ kind: WidgetKind) -> Bool {
        switch kind {
        case .clock, .pomodoro, .caffeine, .quickLauncher, .miniCalendar, .scratchpad,
             .multiCountdown, .quotesBanner, .worldClocks, .systemStats, .todoCountdown,
             .htmlEmbed, .webhookReceiver, .ollamaChat, .customCommand, .privacyMode:
            return false
        default:
            return true
        }
    }

    private func isWidgetCurrentlyActive(_ instance: WidgetInstance) -> Bool {
        switch instance.kind {
        case .spotify: return store.spotifyStore.track.isPlaying
        case .appleMusic: return store.appleMusicProvider.isPlaying
        case .bambuLab:
            let serial = instance.settings.bambuPrinterSerial.isEmpty
                ? (store.config.bambuPrinters.first?.serial ?? "")
                : instance.settings.bambuPrinterSerial
            return store.bambuProvider.telemetryBySerial[serial]?.isPrinting ?? false
        case .pomodoro:
            return store.pomodoroProvider.states[instance.id]?.isRunning ?? false
        case .caffeine:
            return store.caffeineManager.isActive
        case .privacyMode:
            return store.config.isPrivacyModeEnabled
        default:
            return store.integrationHub.snapshotsByWidget[instance.id]?.isActiveHighlight ?? false
        }
    }

    @ViewBuilder
    private func widgetContent(
        for instance: WidgetInstance,
        style: BoxStyle,
        palette: DominantColorExtractor.AdaptivePalette
    ) -> some View {
        switch instance.kind {
        // Core & Everyday Essentials
        case .clock:
            ClockWidgetView(store: store, instance: instance, style: style, palette: palette, isLockScreen: isLockScreen)
        case .weather:
            WeatherWidgetView(store: store, instance: instance, style: style, palette: palette)
        case .notionCalendar:
            NotionCalendarWidgetView(store: store, eventKit: store.eventKitProvider, ical: store.icalProvider, instance: instance, style: style, palette: palette)
        case .appleCalendar:
            AppleCalendarWidgetView(eventKit: store.eventKitProvider, instance: instance, style: style, palette: palette)
        case .icalCalendar:
            ICalCalendarWidgetView(ical: store.icalProvider, instance: instance, style: style, palette: palette)
        case .appleReminders:
            AppleRemindersWidgetView(eventKit: store.eventKitProvider, instance: instance, style: style, palette: palette)
        case .todoCountdown:
            TodoCountdownWidgetView(store: store, instance: instance, style: style, palette: palette)
        case .worldClocks:
            WorldClocksWidgetView(store: store, instance: instance, style: style, palette: palette)
        case .miniCalendar:
            MiniCalendarWidgetView(store: store, instance: instance, style: style, palette: palette)
        case .scratchpad:
            ScratchpadWidgetView(store: store, instance: instance, style: style, palette: palette, isLockScreen: isLockScreen || isStudioPreview)
        case .multiCountdown:
            MultiCountdownWidgetView(store: store, instance: instance, style: style, palette: palette)
        case .photoFrame:
            PhotoFrameWidgetView(store: store, hub: store.integrationHub, instance: instance, style: style, palette: palette)
        case .quotesBanner:
            QuotesBannerWidgetView(store: store, instance: instance, style: style, palette: palette)
        case .privacyMode:
            PrivacyModeWidgetView(
                store: store,
                privacy: store.privacyModeManager,
                instance: instance,
                style: style,
                palette: palette,
                isLockScreen: isLockScreen
            )

        // Media, Printing, AI & Utilities
        case .spotify:
            SpotifyWidgetView(store: store, spotify: store.spotifyStore, instance: instance, style: style, palette: palette)
        case .appleMusic:
            AppleMusicWidgetView(music: store.appleMusicProvider, instance: instance, style: style, palette: palette)
        case .bambuLab:
            BambuLabWidgetView(store: store, bambu: store.bambuProvider, instance: instance, style: style, palette: palette)
        case .genericCamera:
            GenericCameraWidgetView(store: store, hub: store.integrationHub, instance: instance, style: style, palette: palette)
        case .ollamaChat:
            OllamaChatWidgetView(store: store, ollama: store.ollamaProvider, instance: instance, style: style, palette: palette, isLockScreen: isLockScreen || isStudioPreview)
        case .aiCloudChat:
            AICloudChatWidgetView(store: store, hub: store.integrationHub, instance: instance, style: style, palette: palette, isLockScreen: isLockScreen || isStudioPreview)
        case .pomodoro:
            PomodoroWidgetView(store: store, pomodoro: store.pomodoroProvider, instance: instance, style: style, palette: palette)
        case .rssFeed:
            RSSFeedWidgetView(store: store, rss: store.rssProvider, instance: instance, style: style, palette: palette, isLockScreen: isLockScreen)
        case .systemStats:
            SystemStatsWidgetView(statsStore: store.systemStatsStore, instance: instance, style: style, palette: palette)
        case .deepHardware:
            DeepHardwareWidgetView(hardwareStore: store.deepHardwareStore, instance: instance, style: style, palette: palette)
        case .networkMonitor:
            NetworkMonitorWidgetView(netStore: store.networkMonitorStore, statsStore: store.systemStatsStore, instance: instance, style: style, palette: palette)
        case .audioControl:
            AudioControlWidgetView(store: store, audio: store.audioProvider, instance: instance, style: style, palette: palette)
        case .caffeine:
            CaffeineWidgetView(store: store, caffeine: store.caffeineManager, instance: instance, style: style, palette: palette)
        case .quickLauncher:
            QuickLauncherWidgetView(store: store, instance: instance, style: style, palette: palette)

        // Universal Connectors
        case .customCommand:
            CustomCommandWidgetView(store: store, customCmd: store.customCommandProvider, instance: instance, style: style, palette: palette)
        case .webhookReceiver:
            WebhookWidgetView(store: store, webhook: store.webhookServer, instance: instance, style: style, palette: palette)
        case .mqttClient:
            MQTTClientWidgetView(store: store, mqtt: store.genericMQTT, instance: instance, style: style, palette: palette)
        case .htmlEmbed:
            HTMLEmbedWidgetView(instance: instance, style: style, isStudioPreview: isStudioPreview)

        // All 7-Category Native Integration Cards (Air Quality, Tasks, Inbox, Commute/Packages,
        // Home Assistant, Smart Lights, Energy/EV, Media Servers, Entertainment, Gaming/Minecraft,
        // Stocks, Crypto/FX, Finance, Reddit/HN, Sports/F1, Fitness, Habits/Duolingo, ComfyUI,
        // 3D Printers, Creator Revenue, Dev Workflows, Docker, Server Monitor, Pi-hole/AdGuard, *arr)
        case .airQuality, .taskIntegration, .inboxMonitor, .commuteDelivery,
             .homeAssistant, .smartLightControl, .energyEV,
             .mediaServer, .entertainmentTracker, .gamingHub,
             .marketsTicker, .cryptoFX, .personalFinance, .redditFeed, .sportsLive,
             .fitnessStats, .habitsTracker, .comfyUIQueue, .printer3D, .creatorMetrics,
             .devWorkflow, .dockerMonitor, .serverMonitor, .dnsAdblock, .arrDownloads:
            IntegrationCardWidgetView(
                store: store,
                hub: store.integrationHub,
                instance: instance,
                style: style,
                palette: palette,
                isLockScreen: isLockScreen
            )
        }
    }
}
