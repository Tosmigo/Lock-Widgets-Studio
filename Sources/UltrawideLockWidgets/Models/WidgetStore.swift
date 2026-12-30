import AppKit
import Combine
import SwiftUI

/// Central `@MainActor` state store for **Lock Widgets Studio v3.0**.
/// All heavy & domain-specific providers (Bambu, Ollama, Webhook, MQTT, EventKit, iCal, AppleMusic,
/// IntegrationHub, Pomodoro, Audio, Caffeine, RSS, CustomCommand, RefreshEngine) are observed
/// directly by their own widget views and lazy-polled ONLY when a widget of that kind exists on screen.
@MainActor
final class WidgetStore: ObservableObject {
    // Persistent v3 configuration
    @Published var config: AppConfig

    // Studio Mode & Display Runtime Status
    @Published var isStudioModeActive: Bool = false
    @Published var studioEditingDisplayName: String = "LG ULTRAWIDE"
    @Published var studioCanvasSize: CGSize = CGSize(width: 2560, height: 1080)
    @Published var isCatalogPanelVisible: Bool = false
    @Published var isInspectorPanelVisible: Bool = false
    @Published var selectedWidgetID: UUID? = nil
    @Published var isTargetDisplayConnected: Bool = false
    @Published var connectedDisplaySummary: String = "Checking displays..."
    @Published var activeLayerDescription: String = "Initializing..."
    @Published var previewLockLayer: Bool = false {
        didSet { onLayoutOrVisibilityChanged?() }
    }
    @Published var isActuallyScreenLocked: Bool = false
    @Published var canUndo: Bool = false
    private(set) var isLockLayerActive: Bool = false

    // Weather (keyed by lat,lon so multiple Weather boxes can show different cities)
    @Published var weatherByKey: [String: WeatherSnapshot] = [:]
    @Published var weatherErrorsByKey: [String: String] = [:]
    @Published var leftPalette: DominantColorExtractor.AdaptivePalette = .defaultWeather

    // Spotify dominant album palette (only changes when album art changes on a new track!)
    @Published var rightPalette: DominantColorExtractor.AdaptivePalette = .defaultSpotify

    // Notion Calendar
    @Published var calendarEvents: [NotionCalendarEvent] = []
    @Published var calendarStatusMessage: String?
    @Published var isRefreshingCalendar: Bool = false
    @Published var isDiscoveringDatabases: Bool = false
    @Published var discoveryMessage: String?

    // Isolated High-Frequency Observable Stores (observed ONLY by their own widget views —
    // eliminates 95%+ of global SwiftUI re-renders & WindowServer backdrop blur churn!)
    let systemStatsStore = SystemStatsStore()
    let deepHardwareStore = DeepHardwareStore()
    let networkMonitorStore = NetworkMonitorStore()
    let spotifyStore = SpotifyStateStore()

    // Independent Child Observable Providers (observed directly by their respective widget views!)
    let refreshEngine = RefreshEngine()
    let autoUpdater = AutoUpdater()
    let privacyModeManager = PrivacyModeManager()
    let spotifyWebAuth = SpotifyWebAPIAuth()
    let bambuProvider = BambuLabProvider()
    let ollamaProvider = OllamaProvider()
    let pomodoroProvider = PomodoroProvider()
    let customCommandProvider = CustomWidgetProvider()
    let audioProvider = AudioControlProvider()
    let caffeineManager = CaffeineManager()
    let rssProvider = RSSFeedProvider()

    // v3 Universal Connectors & Native Category Providers
    let webhookServer = WebhookReceiverServer()
    let genericMQTT = GenericMQTTManager()
    let icalProvider = ICalFeedProvider()
    let eventKitProvider = EventKitProvider()
    let appleMusicProvider = AppleMusicProvider()
    let integrationHub = IntegrationHubProvider()

    // Callbacks wired by AppDelegate / WindowManager
    var onLayoutOrVisibilityChanged: (() -> Void)?
    var onEnterStudioMode: ((String?) -> Void)?
    var onExitStudioMode: (() -> Void)?

    private let spotifyProvider = SpotifyProvider()
    private let lyricsProvider = LyricsProvider()
    private let systemProvider = SystemStatsProvider()
    private let deepHardwareProvider = DeepHardwareProvider()
    private let networkProvider = NetworkMonitorProvider()

    private var undoStack: [[WidgetInstance]] = []

    private var oneSecondTimer: Timer?
    private var fourSecondTimer: Timer?
    private var fifteenSecondTimer: Timer?
    private var fortyFiveSecondTimer: Timer?
    private var sixtySecondTimer: Timer?
    private var fiveMinuteTimer: Timer?
    private var fifteenMinuteTimer: Timer?

    init() {
        self.config = ConfigStore.shared.load()
        wireSpotify()
        refreshEngine.onAutoRecoveryNeeded = { [weak self] _ in
            self?.refreshAll()
        }
        privacyModeManager.onPrivacyStateChanged = { [weak self] enabled in
            guard let self else { return }
            self.config.isPrivacyModeEnabled = enabled
            self.saveConfig(relayout: false)
        }
        privacyModeManager.onLockScreenPromptStateChanged = { [weak self] _ in
            self?.onLayoutOrVisibilityChanged?()
        }
    }

    deinit {
        oneSecondTimer?.invalidate()
        fourSecondTimer?.invalidate()
        fifteenSecondTimer?.invalidate()
        fortyFiveSecondTimer?.invalidate()
        sixtySecondTimer?.invalidate()
        fiveMinuteTimer?.invalidate()
        fifteenMinuteTimer?.invalidate()
    }

    func setActiveLayer(isLockLayer: Bool) {
        let changed = (isLockLayerActive != isLockLayer)
        isLockLayerActive = isLockLayer
        if changed && isLockLayer {
            // Immediately refresh lock-only heavy widgets when transitioning onto Lock Screen
            sampleConditionalHeavyProviders(onlyVisible: true)
            Task { await refreshActiveIntegrationWidgets(force: false) }
        }
    }

    private func visibleWidgetsOnActiveLayer() -> [WidgetInstance] {
        config.activeProfile.widgets.filter {
            WidgetLayerPolicy.isVisibleOnActiveLayer(
                visibility: $0.visibility,
                isLockLayerActive: isLockLayerActive,
                showOnDesktopWhenUnlocked: config.showOnDesktopWhenUnlocked
            )
        }
    }

    private static func makeCoalescedTimer(interval: TimeInterval, tolerance: TimeInterval, block: @escaping () -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in block() }
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    func start() {
        refreshEngine.start()
        autoUpdater.startBackgroundChecks { [weak self] in
            guard let self else { return (true, false, "") }
            return (self.config.autoCheckForUpdates, self.config.autoInstallUpdates, self.config.skippedUpdateVersion)
        }

        // 1s (with 0.2s coalescing): early-returns immediately unless Pomodoro or Caffeine is active
        oneSecondTimer = Self.makeCoalescedTimer(interval: 1.0, tolerance: 0.2) { [weak self] in
            guard let strongSelf = self else { return }
            guard strongSelf.caffeineManager.isActive || strongSelf.pomodoroProvider.states.values.contains(where: \.isRunning) else {
                return
            }
            Task { @MainActor in
                let currentNow = Date()
                if strongSelf.caffeineManager.isActive {
                    strongSelf.caffeineManager.checkExpiration(now: currentNow)
                }
                if strongSelf.pomodoroProvider.states.values.contains(where: \.isRunning) {
                    strongSelf.pomodoroProvider.tick { id in
                        if let w = strongSelf.widget(for: id) {
                            return (w.settings.pomodoroFocusMinutes, w.settings.pomodoroBreakMinutes)
                        }
                        return (25, 5)
                    }
                }
            }
        }

        // 4s (off main thread): System vitals ONLY when visible + Custom Command scheduler
        // (AudioControl uses zero-polling CoreAudio hardware property listeners!)
        systemProvider.sampleAsync { [weak self] snap in
            self?.systemStatsStore.updateIfVisiblyChanged(snap)
        }
        fourSecondTimer = Self.makeCoalescedTimer(interval: 4.0, tolerance: 0.8) { [weak self] in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                guard !strongSelf.isStudioModeActive else { return }
                let visible = strongSelf.visibleWidgetsOnActiveLayer()
                if visible.contains(where: { $0.kind == .systemStats || $0.kind == .networkMonitor }) {
                    strongSelf.systemProvider.sampleAsync { [weak strongSelf] snap in
                        strongSelf?.systemStatsStore.updateIfVisiblyChanged(snap)
                    }
                }
                if visible.contains(where: { $0.kind == .customCommand }) {
                    strongSelf.customCommandProvider.tick(widgets: visible)
                }
            }
        }

        // 15s: Network Ping monitor ONLY when visible on the active layer
        fifteenSecondTimer = Self.makeCoalescedTimer(interval: 15.0, tolerance: 2.5) { [weak self] in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                guard !strongSelf.isStudioModeActive else { return }
                if let netWidget = strongSelf.visibleWidgetsOnActiveLayer().first(where: { $0.kind == .networkMonitor }) {
                    strongSelf.networkProvider.sampleAsync(pingHost: netWidget.settings.pingHost) { [weak strongSelf] snap in
                        strongSelf?.networkMonitorStore.updateIfChanged(snap)
                    }
                }
            }
        }

        // 45s: Gentle in-process NSAppleScript drift sync ONLY while Spotify / Apple Music is actively playing!
        // (DistributedNotificationCenter already pushes instant track/play/pause/seek updates with 0% CPU!)
        let hasSpotifyOrSongColor = config.activeProfile.widgets.contains(where: {
            $0.kind == .spotify || $0.style.colorSource == .spotifySong || $0.style.colorSource == .spotifyAccentOnly
        })
        if hasSpotifyOrSongColor {
            spotifyProvider.refreshViaAppleScript()
        }
        if config.activeProfile.widgets.contains(where: { $0.kind == .appleMusic }) {
            appleMusicProvider.refresh()
        }
        fortyFiveSecondTimer = Self.makeCoalescedTimer(interval: 45.0, tolerance: 5.0) { [weak self] in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                guard !strongSelf.isStudioModeActive else { return }
                let visible = strongSelf.visibleWidgetsOnActiveLayer()
                let needsSpotify = visible.contains(where: {
                    $0.kind == .spotify || $0.style.colorSource == .spotifySong || $0.style.colorSource == .spotifyAccentOnly
                })
                if needsSpotify && strongSelf.spotifyStore.track.isPlaying {
                    strongSelf.spotifyProvider.refreshViaAppleScript()
                }
                if visible.contains(where: { $0.kind == .appleMusic }) && strongSelf.appleMusicProvider.isPlaying {
                    strongSelf.appleMusicProvider.refresh()
                }
            }
        }

        // 60s: Deep Hardware (in-process IOKit, zero ioreg spawns!), Ollama & IntegrationHub lazy tick
        sampleConditionalHeavyProviders(onlyVisible: false)
        Task { await refreshActiveIntegrationWidgets(force: true) }
        sixtySecondTimer = Self.makeCoalescedTimer(interval: 60.0, tolerance: 5.0) { [weak self] in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                guard !strongSelf.isStudioModeActive else { return }
                strongSelf.sampleConditionalHeavyProviders(onlyVisible: true)
                await strongSelf.refreshActiveIntegrationWidgets(force: false)
            }
        }

        // 5m: Notion Calendar, Apple Calendar/Reminders, iCal .ics feeds & RSS Feeds
        Task {
            await refreshAllCalendarsAndReminders()
            await refreshAllRSSFeeds()
        }
        fiveMinuteTimer = Self.makeCoalescedTimer(interval: 300.0, tolerance: 15.0) { [weak self] in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                await strongSelf.refreshAllCalendarsAndReminders()
                await strongSelf.refreshAllRSSFeeds()
                await strongSelf.bambuProvider.refreshCoverThumbnails(force: false)
            }
        }

        // 15m: Weather for all weather widget cities
        Task { await refreshAllWeather() }
        fifteenMinuteTimer = Self.makeCoalescedTimer(interval: 900.0, tolerance: 30.0) { [weak self] in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                await strongSelf.refreshAllWeather()
            }
        }

        syncRealtimeConnectors()
    }

    func shutdown() {
        refreshEngine.stop()
        autoUpdater.stop()
        audioProvider.stopObserving()
        bambuProvider.disconnectAll()
        genericMQTT.disconnectAll()
        webhookServer.stop()
        integrationHub.stopAllCameraStreams()
        caffeineManager.deactivate()
        spotifyWebAuth.stopListener()
    }

    func syncRealtimeConnectors() {
        syncBambuConnections()
        let widgets = config.activeProfile.widgets
        if widgets.contains(where: { $0.kind == .audioControl }) {
            audioProvider.startObserving()
        } else {
            audioProvider.stopObserving()
        }
        genericMQTT.syncWidgets(widgets)
        if widgets.contains(where: { $0.kind == .webhookReceiver }) {
            webhookServer.start(
                port: config.webhookPort,
                secretToken: config.webhookSecretToken,
                requireAuth: config.webhookRequireAuth
            )
        } else {
            webhookServer.stop()
        }
        refreshEngine.prune(validIDs: Set(widgets.map(\.id)))
    }

    private func sampleConditionalHeavyProviders(onlyVisible: Bool) {
        let widgets = onlyVisible ? visibleWidgetsOnActiveLayer() : config.activeProfile.widgets
        if widgets.contains(where: { $0.kind == .deepHardware }) {
            deepHardwareProvider.sampleAsync { [weak self] snap in
                self?.deepHardwareStore.updateIfChanged(snap)
            }
        }
        if widgets.contains(where: { $0.kind == .ollamaChat }) {
            Task { await ollamaProvider.refreshAllHosts(config.ollamaHosts) }
        }
        if let netWidget = widgets.first(where: { $0.kind == .networkMonitor }) {
            networkProvider.sampleAsync(pingHost: netWidget.settings.pingHost) { [weak self] snap in
                self?.networkMonitorStore.updateIfChanged(snap)
            }
        }
    }

    private func defaultIntervalForIntegration(_ kind: WidgetKind) -> TimeInterval {
        switch kind {
        case .genericCamera: return 25
        case .homeAssistant, .smartLightControl, .comfyUIQueue, .printer3D, .dockerMonitor, .serverMonitor, .dnsAdblock, .arrDownloads, .mediaServer, .gamingHub:
            return 30
        case .marketsTicker, .cryptoFX, .sportsLive, .energyEV:
            return 60
        case .inboxMonitor, .taskIntegration, .devWorkflow, .entertainmentTracker, .commuteDelivery:
            return 120
        case .airQuality, .redditFeed, .personalFinance, .fitnessStats, .habitsTracker, .creatorMetrics, .aiCloudChat, .photoFrame:
            return 300
        default:
            return 120
        }
    }

    private func isIntegrationHubKind(_ kind: WidgetKind) -> Bool {
        switch kind {
        case .airQuality, .taskIntegration, .inboxMonitor, .commuteDelivery,
             .homeAssistant, .smartLightControl, .genericCamera, .energyEV,
             .mediaServer, .entertainmentTracker, .gamingHub,
             .marketsTicker, .cryptoFX, .personalFinance, .redditFeed, .sportsLive,
             .fitnessStats, .habitsTracker, .aiCloudChat, .comfyUIQueue, .printer3D, .creatorMetrics,
             .devWorkflow, .dockerMonitor, .serverMonitor, .dnsAdblock, .arrDownloads:
            return true
        default:
            return false
        }
    }

    func refreshActiveIntegrationWidgets(force: Bool) async {
        let widgets = force ? config.activeProfile.widgets : visibleWidgetsOnActiveLayer()
        let now = Date()
        for w in widgets {
            let needsHub = isIntegrationHubKind(w.kind) || (w.kind == .photoFrame && w.settings.photoSource != "local")
            guard needsHub else { continue }
            let defaultSec = defaultIntervalForIntegration(w.kind)
            if !force && !refreshEngine.shouldRefresh(widget: w, defaultInterval: defaultSec, now: now) {
                continue
            }
            refreshEngine.recordRunning(widget: w)
            let res = await integrationHub.refresh(widget: w, config: config)
            if res.ok {
                refreshEngine.recordSuccess(widget: w, detail: res.detail)
            } else {
                refreshEngine.recordError(widget: w, error: res.detail)
            }
        }
    }

    // MARK: - Persistence & Active Profile / Widget CRUD

    func saveConfig(relayout: Bool = false, resyncBambu: Bool = false) {
        ConfigStore.shared.save(config)
        if relayout {
            onLayoutOrVisibilityChanged?()
        }
        if resyncBambu {
            syncRealtimeConnectors()
        }
    }

    func widget(for id: UUID) -> WidgetInstance? {
        config.activeProfile.widgets.first(where: { $0.id == id })
    }

    func pushUndoSnapshot() {
        undoStack.append(config.activeProfile.widgets)
        if undoStack.count > 25 { undoStack.removeFirst() }
        canUndo = !undoStack.isEmpty
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        config.activeProfile.widgets = previous
        canUndo = !undoStack.isEmpty
        if let sel = selectedWidgetID, !previous.contains(where: { $0.id == sel }) {
            selectedWidgetID = nil
        }
        saveConfig(relayout: true, resyncBambu: true)
    }

    func updateWidget(_ id: UUID, recordUndo: Bool = false, relayout: Bool = true, _ mutate: (inout WidgetInstance) -> Void) {
        guard let idx = config.activeProfile.widgets.firstIndex(where: { $0.id == id }) else { return }
        if recordUndo { pushUndoSnapshot() }
        mutate(&config.activeProfile.widgets[idx])
        let updated = config.activeProfile.widgets[idx]
        let needsConnectorSync = (updated.kind == .mqttClient || updated.kind == .webhookReceiver || updated.kind == .bambuLab)
        saveConfig(relayout: relayout, resyncBambu: needsConnectorSync)
    }

    @discardableResult
    func addWidget(kind: WidgetKind, onDisplay displayName: String, screenSize: CGSize, serviceProvider: String? = nil) -> WidgetInstance {
        pushUndoSnapshot()
        let def = kind.defaultSize
        let maxZ = (config.activeProfile.widgets.map(\.zIndex).max() ?? 0) + 1
        let countOnDisplay = config.activeProfile.widgets.filter { $0.displayName.localizedCaseInsensitiveContains(displayName) }.count
        let offset = Double((countOnDisplay % 6) * 26)
        let maxX = max(24, Double(screenSize.width) - Double(def.width) - 24)
        let maxY = max(24, Double(screenSize.height) - Double(def.height) - 24)
        let x = max(24, min(maxX, (Double(screenSize.width) - Double(def.width)) * 0.5 + offset - 60))
        let y = max(24, min(maxY, (Double(screenSize.height) - Double(def.height)) * 0.5 - offset + 40))

        var settings = WidgetSpecificSettings()
        if kind == .ollamaChat {
            settings.ollamaHostID = config.ollamaHosts.first?.id
        } else if kind == .bambuLab {
            settings.bambuPrinterSerial = config.bambuPrinters.first?.serial ?? ""
        }
        if let sp = serviceProvider, !sp.isEmpty {
            settings.serviceProvider = sp
            if kind == .aiCloudChat { settings.aiCloudProvider = sp }
            if kind == .printer3D { settings.printer3DProvider = sp }
            if kind == .photoFrame { settings.photoSource = sp }
            if kind == .airQuality { settings.weatherProviderID = sp }
        }

        let instance = WidgetInstance(
            kind: kind,
            displayName: displayName,
            x: round(x),
            y: round(y),
            width: Double(def.width),
            height: Double(def.height),
            zIndex: maxZ,
            settings: settings
        )
        config.activeProfile.widgets.append(instance)
        selectedWidgetID = instance.id
        saveConfig(relayout: true, resyncBambu: true)

        Task { await refreshProvider(for: instance) }
        return instance
    }

    func duplicateWidget(_ id: UUID) {
        guard var copy = widget(for: id) else { return }
        pushUndoSnapshot()
        copy.id = UUID()
        copy.x += 28
        copy.y = max(16, copy.y - 28)
        copy.zIndex = (config.activeProfile.widgets.map(\.zIndex).max() ?? 0) + 1
        config.activeProfile.widgets.append(copy)
        selectedWidgetID = copy.id
        saveConfig(relayout: true, resyncBambu: true)
    }

    func deleteWidget(_ id: UUID) {
        pushUndoSnapshot()
        config.activeProfile.widgets.removeAll { $0.id == id }
        if selectedWidgetID == id { selectedWidgetID = nil }
        integrationHub.stopGenericCameraStream(widgetID: id)
        saveConfig(relayout: true, resyncBambu: true)
    }

    func bringToFront(_ id: UUID) {
        let maxZ = (config.activeProfile.widgets.map(\.zIndex).max() ?? 0) + 1
        updateWidget(id, recordUndo: true, relayout: true) { $0.zIndex = maxZ }
    }

    func sendToBack(_ id: UUID) {
        let minZ = (config.activeProfile.widgets.map(\.zIndex).min() ?? 0) - 1
        updateWidget(id, recordUndo: true, relayout: true) { $0.zIndex = minZ }
    }

    func applyStyleToAllWidgets(_ style: BoxStyle) {
        pushUndoSnapshot()
        var global = style
        global.useGlobalTheme = false
        config.activeProfile.globalTheme = global
        for i in config.activeProfile.widgets.indices {
            config.activeProfile.widgets[i].style.useGlobalTheme = true
        }
        saveConfig(relayout: true)
    }

    func applyGlobalThemePreset(_ preset: ThemePreset) {
        config.activeProfile.globalTheme = preset.style
        saveConfig(relayout: true)
    }

    // MARK: - Privacy Mode Helpers

    var protectedPrivacyWidgetCount: Int {
        config.activeProfile.widgets.filter { $0.kind != .privacyMode && $0.style.blurInPrivacyMode }.count
    }

    func togglePrivacyMode(fromLockScreen: Bool) {
        if config.isPrivacyModeEnabled {
            privacyModeManager.requestDisablePrivacyMode(isActuallyLockedScreen: fromLockScreen && isActuallyScreenLocked)
        } else {
            privacyModeManager.enablePrivacyMode()
        }
    }

    func selectSensitivePrivacyWidgets() {
        let sensitiveKinds: Set<WidgetKind> = [
            .notionCalendar, .appleCalendar, .icalCalendar, .appleReminders, .todoCountdown,
            .taskIntegration, .inboxMonitor, .scratchpad, .photoFrame, .ollamaChat, .aiCloudChat,
            .personalFinance, .genericCamera, .bambuLab, .commuteDelivery
        ]
        for i in config.activeProfile.widgets.indices {
            if sensitiveKinds.contains(config.activeProfile.widgets[i].kind) {
                config.activeProfile.widgets[i].style.blurInPrivacyMode = true
            }
        }
        saveConfig(relayout: false)
    }

    func clearAllPrivacyWidgets() {
        for i in config.activeProfile.widgets.indices {
            config.activeProfile.widgets[i].style.blurInPrivacyMode = false
        }
        saveConfig(relayout: false)
    }

    // MARK: - Profile Operations

    func switchProfile(_ id: UUID) {
        guard config.profiles.contains(where: { $0.id == id }) else { return }
        undoStack.removeAll()
        canUndo = false
        selectedWidgetID = nil
        config.activeProfileID = id
        saveConfig(relayout: true, resyncBambu: true)
        refreshAll()
    }

    func createProfile(name: String, basedOnCurrent: Bool) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = clean.isEmpty ? "Profile \(config.profiles.count + 1)" : clean
        if basedOnCurrent {
            let copiedWidgets = config.activeProfile.widgets.map { w -> WidgetInstance in
                var c = w; c.id = UUID(); return c
            }
            let newProfile = LayoutProfile(name: title, globalTheme: config.activeProfile.globalTheme, widgets: copiedWidgets)
            config.profiles.append(newProfile)
            switchProfile(newProfile.id)
        } else {
            let mainScreen = NSScreen.main ?? NSScreen.screens.first
            let desc = StudioScreenDescriptor(
                name: mainScreen?.localizedName ?? studioEditingDisplayName,
                frame: mainScreen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            )
            let starterWidgets = SetupLayoutEngine.generateWidgets(
                kinds: SetupStarterPack.allPacks[0].widgets,
                layoutStyle: .bottomCorners,
                screens: [desc]
            )
            let named = LayoutProfile(name: title, globalTheme: config.activeProfile.globalTheme, widgets: starterWidgets)
            config.profiles.append(named)
            switchProfile(named.id)
        }
    }

    func deleteProfile(_ id: UUID) {
        guard config.profiles.count > 1 else { return }
        config.profiles.removeAll { $0.id == id }
        if !config.profiles.contains(where: { $0.id == config.activeProfileID }) {
            config.activeProfileID = config.profiles[0].id
        }
        selectedWidgetID = nil
        saveConfig(relayout: true, resyncBambu: true)
    }

    func resetActiveProfileToDefault() {
        pushUndoSnapshot()
        let targetScreen = NSScreen.screens.first(where: { $0.localizedName.localizedCaseInsensitiveContains(studioEditingDisplayName) }) ?? NSScreen.main ?? NSScreen.screens.first
        let desc = StudioScreenDescriptor(
            name: targetScreen?.localizedName ?? studioEditingDisplayName,
            frame: targetScreen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        )
        config.activeProfile.widgets = SetupLayoutEngine.generateWidgets(
            kinds: SetupStarterPack.allPacks[0].widgets,
            layoutStyle: .bottomCorners,
            screens: [desc]
        )
        selectedWidgetID = nil
        saveConfig(relayout: true, resyncBambu: true)
    }

    // MARK: - Refresh All & Individual Providers

    func refreshAll() {
        let widgets = config.activeProfile.widgets
        if widgets.contains(where: { $0.kind == .spotify || $0.style.colorSource == .spotifySong || $0.style.colorSource == .spotifyAccentOnly }) {
            spotifyProvider.refreshViaAppleScript()
        }
        if widgets.contains(where: { $0.kind == .appleMusic }) {
            appleMusicProvider.refresh()
        }
        systemProvider.sampleAsync { [weak self] snap in
            self?.systemStatsStore.updateIfVisiblyChanged(snap)
        }
        if widgets.contains(where: { $0.kind == .audioControl }) {
            audioProvider.refresh()
        }
        sampleConditionalHeavyProviders(onlyVisible: false)
        syncRealtimeConnectors()

        Task {
            await refreshAllWeather()
            await refreshAllCalendarsAndReminders()
            await refreshAllRSSFeeds()
            await syncSpotifyWebAPILikedStatus()
            await bambuProvider.refreshCoverThumbnails(force: true)
            await refreshActiveIntegrationWidgets(force: true)
            for w in config.activeProfile.widgets where w.kind == .customCommand {
                await customCommandProvider.refresh(widget: w)
            }
        }
    }

    func refreshProvider(for instance: WidgetInstance) async {
        refreshEngine.recordRunning(widget: instance)
        switch instance.kind {
        case .weather:
            await refreshWeather(lat: instance.settings.weatherLatitude, lon: instance.settings.weatherLongitude)
            refreshEngine.recordSuccess(widget: instance, detail: instance.settings.weatherCity)
        case .notionCalendar:
            await refreshAllCalendarsAndReminders()
            refreshEngine.recordSuccess(widget: instance, detail: "\(calendarEvents.count) Notion events")
        case .appleCalendar:
            await eventKitProvider.refreshCalendar(maxEvents: max(12, instance.settings.maxEvents))
            refreshEngine.recordSuccess(widget: instance, detail: "\(eventKitProvider.calendarEvents.count) Apple events")
        case .appleReminders:
            await eventKitProvider.refreshReminders()
            refreshEngine.recordSuccess(widget: instance, detail: "\(eventKitProvider.reminders.count) reminders")
        case .icalCalendar:
            let urls = instance.settings.icalFeedURLs
                .replacingOccurrences(of: ",", with: "\n")
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            await icalProvider.refresh(urls: urls, maxEvents: max(15, instance.settings.maxEvents))
            refreshEngine.recordSuccess(widget: instance, detail: "iCal synced")
        case .spotify:
            spotifyProvider.refreshViaAppleScript()
            await syncSpotifyWebAPILikedStatus()
            refreshEngine.recordSuccess(widget: instance, detail: spotifyStore.track.hasTrack ? spotifyStore.track.title : "Idle")
        case .appleMusic:
            appleMusicProvider.refresh()
            refreshEngine.recordSuccess(widget: instance, detail: appleMusicProvider.isPlaying ? appleMusicProvider.trackTitle : "Idle")
        case .bambuLab:
            syncBambuConnections()
            await bambuProvider.refreshCoverThumbnails(force: true)
            refreshEngine.recordSuccess(widget: instance, detail: "MQTT + Thumbnail synced")
        case .ollamaChat:
            await ollamaProvider.refreshAllHosts(config.ollamaHosts)
            refreshEngine.recordSuccess(widget: instance, detail: "Ollama hosts synced")
        case .deepHardware:
            deepHardwareProvider.sampleAsync { [weak self] snap in self?.deepHardwareStore.updateIfChanged(snap) }
            refreshEngine.recordSuccess(widget: instance, detail: "Hardware polled")
        case .audioControl:
            audioProvider.refresh()
            refreshEngine.recordSuccess(widget: instance, detail: audioProvider.activeDeviceName)
        case .rssFeed:
            await rssProvider.refresh(urlString: instance.settings.rssFeedURL, maxItems: instance.settings.rssMaxItems)
            refreshEngine.recordSuccess(widget: instance, detail: instance.settings.rssFeedTitle)
        case .networkMonitor:
            networkProvider.sampleAsync(pingHost: instance.settings.pingHost) { [weak self] snap in self?.networkMonitorStore.updateIfChanged(snap) }
            refreshEngine.recordSuccess(widget: instance, detail: instance.settings.pingHost)
        case .customCommand:
            await customCommandProvider.refresh(widget: instance)
            refreshEngine.recordSuccess(widget: instance, detail: "Custom refreshed")
        case .mqttClient, .webhookReceiver:
            syncRealtimeConnectors()
            refreshEngine.recordSuccess(widget: instance, detail: "Realtime active")
        default:
            if isIntegrationHubKind(instance.kind) || (instance.kind == .photoFrame && instance.settings.photoSource != "local") {
                let res = await integrationHub.refresh(widget: instance, config: config)
                if res.ok { refreshEngine.recordSuccess(widget: instance, detail: res.detail) }
                else { refreshEngine.recordError(widget: instance, error: res.detail) }
            } else {
                refreshEngine.recordSuccess(widget: instance, detail: "Updated")
            }
        }
    }

    // MARK: - Weather

    static func weatherKey(lat: Double, lon: Double) -> String {
        String(format: "%.3f,%.3f", lat, lon)
    }

    func refreshAllWeather() async {
        let weatherWidgets = config.activeProfile.widgets.filter { $0.kind == .weather }
        if weatherWidgets.isEmpty {
            await refreshWeather(lat: 40.4168, lon: -3.7038)
            return
        }
        var seen: Set<String> = []
        for (idx, w) in weatherWidgets.enumerated() {
            let key = Self.weatherKey(lat: w.settings.weatherLatitude, lon: w.settings.weatherLongitude)
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            await refreshWeather(lat: w.settings.weatherLatitude, lon: w.settings.weatherLongitude, updateGlobalPalette: idx == 0)
            refreshEngine.recordSuccess(widget: w, detail: w.settings.weatherCity)
        }
    }

    func refreshWeather(lat: Double, lon: Double, updateGlobalPalette: Bool = true) async {
        let key = Self.weatherKey(lat: lat, lon: lon)
        do {
            let snap = try await WeatherProvider.fetch(latitude: lat, longitude: lon)
            weatherByKey[key] = snap
            weatherErrorsByKey[key] = nil
            if updateGlobalPalette {
                withAnimation(.easeInOut(duration: 0.8)) {
                    leftPalette = DominantColorExtractor.weatherPalette(wmoCode: snap.wmoCode, isDay: snap.isDay)
                }
            }
        } catch {
            weatherErrorsByKey[key] = "Weather unavailable"
        }
    }

    // MARK: - Spotify+ (Seek, Real Spotify Liked Songs via /v1/me/library, LRCLIB Synced Lyrics)

    private func wireSpotify() {
        spotifyProvider.onStateUpdate = { [weak self] newState in
            Task { @MainActor in
                guard let self else { return }
                let oldTrackID = self.spotifyStore.track.trackID
                let trackChanged = (newState.trackID != oldTrackID)
                _ = self.spotifyStore.updateTrackIfMeaningfullyChanged(newState)

                if !newState.hasTrack {
                    if self.spotifyStore.artwork != nil { self.spotifyStore.artwork = nil }
                    if self.spotifyStore.currentTrackLyrics != nil { self.spotifyStore.currentTrackLyrics = nil }
                    if self.spotifyStore.webAPILiked { self.spotifyStore.webAPILiked = false }
                    if trackChanged {
                        withAnimation(.easeInOut(duration: 0.7)) {
                            self.rightPalette = .defaultSpotify
                        }
                    }
                    return
                }

                if trackChanged {
                    self.spotifyStore.currentTrackLyrics = nil
                    self.spotifyStore.webAPILiked = false
                    Task {
                        await self.loadLyricsForCurrentTrack()
                        await self.syncSpotifyWebAPILikedStatus()
                    }
                }
            }
        }

        spotifyProvider.onArtworkReady = { [weak self] trackID, image, palette in
            Task { @MainActor in
                guard let self, self.spotifyStore.track.trackID == trackID || self.spotifyStore.track.trackID.isEmpty else { return }
                self.spotifyStore.artwork = image
                withAnimation(.easeInOut(duration: 0.75)) {
                    self.rightPalette = palette
                }
            }
        }
    }

    var isCurrentTrackLiked: Bool { spotifyStore.webAPILiked }

    var isSpotifyWebAPIConnected: Bool {
        !config.spotifyAccessToken.isEmpty && !config.spotifyClientID.isEmpty
    }

    func spotifyPlayPause() { spotifyProvider.togglePlayPause() }
    func spotifyNext() { spotifyProvider.nextTrack() }
    func spotifyPrevious() { spotifyProvider.previousTrack() }

    func spotifySeek(to seconds: Double) {
        let clamped = max(0, min(spotifyStore.track.durationSeconds, seconds))
        spotifyStore.track.positionSeconds = clamped
        spotifyStore.track.lastSyncDate = Date()
        spotifyProvider.seek(to: clamped)
    }

    func spotifyToggleLike() {
        let tid = spotifyStore.track.trackID
        guard !tid.isEmpty else { return }

        guard isSpotifyWebAPIConnected else {
            showSpotifyToast("Sign in to Spotify in Settings")
            return
        }

        guard !spotifyStore.isUpdatingLike else { return }
        let targetLiked = !spotifyStore.webAPILiked
        spotifyStore.isUpdatingLike = true

        Task {
            defer { spotifyStore.isUpdatingLike = false }
            guard var token = await validSpotifyAccessToken(forceRefresh: false) else {
                showSpotifyToast("Re-sign in to Spotify")
                return
            }

            var res = await SpotifyWebAPIAuth.setTrackLiked(targetLiked, trackURI: tid, accessToken: token)
            if res.statusCode == 401, let refreshed = await validSpotifyAccessToken(forceRefresh: true) {
                token = refreshed
                res = await SpotifyWebAPIAuth.setTrackLiked(targetLiked, trackURI: tid, accessToken: token)
            }

            if res.ok {
                spotifyStore.webAPILiked = targetLiked
                showSpotifyToast(targetLiked ? "Saved to Spotify Liked" : "Removed from Liked")
            } else {
                showSpotifyToast("Spotify error: \(res.errorMessage ?? "failed")")
            }
        }
    }

    func loadLyricsForCurrentTrack() async {
        let snap = spotifyStore.track
        guard snap.hasTrack, !snap.trackID.isEmpty else { return }
        spotifyStore.isLoadingLyrics = true
        let result = await lyricsProvider.fetchLyrics(
            trackID: snap.trackID,
            trackName: snap.title,
            artistName: snap.artist,
            albumName: snap.album,
            durationSeconds: snap.durationSeconds
        )
        if spotifyStore.track.trackID == snap.trackID { spotifyStore.currentTrackLyrics = result }
        spotifyStore.isLoadingLyrics = false
    }

    private func validSpotifyAccessToken(forceRefresh: Bool) async -> String? {
        guard isSpotifyWebAPIConnected else { return nil }
        if !forceRefresh, let exp = config.spotifyTokenExpiry, exp > Date().addingTimeInterval(30) {
            return config.spotifyAccessToken
        }
        guard !config.spotifyRefreshToken.isEmpty else {
            return forceRefresh ? nil : config.spotifyAccessToken
        }
        if let bundle = try? await SpotifyWebAPIAuth.refreshAccessToken(
            clientID: config.spotifyClientID,
            refreshToken: config.spotifyRefreshToken
        ) {
            config.spotifyAccessToken = bundle.accessToken
            config.spotifyRefreshToken = bundle.refreshToken
            config.spotifyTokenExpiry = bundle.expiry
            saveConfig()
            return bundle.accessToken
        }
        return forceRefresh ? nil : config.spotifyAccessToken
    }

    func syncSpotifyWebAPILikedStatus() async {
        let tid = spotifyStore.track.trackID
        guard !tid.isEmpty, isSpotifyWebAPIConnected else {
            if spotifyStore.webAPILiked { spotifyStore.webAPILiked = false }
            return
        }
        guard let token = await validSpotifyAccessToken(forceRefresh: false) else { return }
        var check = await SpotifyWebAPIAuth.checkTrackLiked(trackURI: tid, accessToken: token)
        if check.statusCode == 401, let refreshed = await validSpotifyAccessToken(forceRefresh: true) {
            check = await SpotifyWebAPIAuth.checkTrackLiked(trackURI: tid, accessToken: refreshed)
        }
        if let flag = check.liked, spotifyStore.track.trackID == tid, spotifyStore.webAPILiked != flag {
            spotifyStore.webAPILiked = flag
        }
    }

    private func showSpotifyToast(_ text: String) {
        spotifyStore.feedbackToast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if spotifyStore.feedbackToast == text { spotifyStore.feedbackToast = nil }
        }
    }

    // MARK: - Bambu Lab

    func syncBambuConnections() {
        let hasBambuWidget = config.activeProfile.widgets.contains(where: { $0.kind == .bambuLab })
        bambuProvider.syncConnections(
            region: config.bambuCloudRegion,
            cloudToken: config.bambuCloudToken,
            cloudUID: config.bambuCloudUID,
            printers: config.bambuPrinters,
            shouldConnect: hasBambuWidget
        )
    }

    // MARK: - RSS Feeds

    func refreshAllRSSFeeds() async {
        let rssWidgets = config.activeProfile.widgets.filter { $0.kind == .rssFeed }
        var seen: Set<String> = []
        for w in rssWidgets {
            let u = w.settings.rssFeedURL
            guard !seen.contains(u) else { continue }
            seen.insert(u)
            await rssProvider.refresh(urlString: u, maxItems: max(6, w.settings.rssMaxItems))
            refreshEngine.recordSuccess(widget: w, detail: w.settings.rssFeedTitle)
        }
    }

    // MARK: - Unified Calendars (Notion + Apple Calendar EventKit + iCal .ics) & Reminders

    func refreshAllCalendarsAndReminders() async {
        let widgets = config.activeProfile.widgets
        if widgets.contains(where: { $0.kind == .notionCalendar }) {
            await refreshNotionCalendar()
        }

        let needsAppleCal = widgets.contains(where: {
            $0.kind == .appleCalendar || ($0.kind == .notionCalendar && $0.settings.mergeAppleAndICalIntoNotion)
        })
        if needsAppleCal {
            await eventKitProvider.refreshCalendar(maxEvents: 15)
        }

        if widgets.contains(where: { $0.kind == .appleReminders }) {
            await eventKitProvider.refreshReminders()
        }

        var icalURLs: [String] = []
        for w in widgets where w.kind == .icalCalendar || (w.kind == .notionCalendar && w.settings.mergeAppleAndICalIntoNotion) {
            let parsed = w.settings.icalFeedURLs
                .replacingOccurrences(of: ",", with: "\n")
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            icalURLs.append(contentsOf: parsed)
        }
        let globalICal = config.credential(for: "ical").baseURL
            .replacingOccurrences(of: ",", with: "\n")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        icalURLs.append(contentsOf: globalICal)
        if !icalURLs.isEmpty {
            await icalProvider.refresh(urls: Array(Set(icalURLs)), maxEvents: 15)
        }
    }

    func discoverNotionDatabases() async {
        let token = config.notionToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            discoveryMessage = "Enter a Notion integration token first."
            return
        }

        isDiscoveringDatabases = true
        discoveryMessage = nil
        defer { isDiscoveringDatabases = false }

        do {
            let discovered = try await NotionCalendarProvider.discoverDatabases(token: token)
            let existingByID = Dictionary(uniqueKeysWithValues: config.notionDatabases.map { ($0.id, $0) })
            config.notionDatabases = discovered.map { db in
                if let old = existingByID[db.id] {
                    var merged = db
                    merged.isEnabled = old.isEnabled
                    merged.colorHex = old.colorHex
                    return merged
                }
                return db
            }
            saveConfig()
            discoveryMessage = discovered.isEmpty
                ? "Connected! No calendar DB shared yet (in Notion: ⋯ → Connections → Lock Widgets Studio)."
                : "Found \(discovered.count) calendar database\(discovered.count == 1 ? "" : "s")."
            await refreshNotionCalendar()
        } catch {
            discoveryMessage = error.localizedDescription
        }
    }

    func refreshNotionCalendar() async {
        let token = config.notionToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            calendarEvents = []
            calendarStatusMessage = "Connect Notion API in Settings"
            return
        }

        if config.notionDatabases.isEmpty {
            await discoverNotionDatabases()
            if config.notionDatabases.isEmpty {
                calendarEvents = []
                calendarStatusMessage = "Share calendar DB in Notion (⋯ → Connections)"
                return
            }
        }

        isRefreshingCalendar = true
        defer { isRefreshingCalendar = false }

        let notionWidgets = config.activeProfile.widgets.filter { $0.kind == .notionCalendar }
        let maxNeeded = notionWidgets.map { $0.settings.maxEvents }.max() ?? 6
        let allowPast = notionWidgets.contains(where: { $0.settings.includePastNotionFallback })

        do {
            let res = try await NotionCalendarProvider.fetchUpcomingEvents(
                token: token,
                databases: config.notionDatabases,
                maxEvents: max(6, maxNeeded),
                includePastFallback: allowPast
            )
            let deduped = NotionCalendarEvent.deduplicated(res.events)
            if calendarEvents != deduped { calendarEvents = deduped }
            if calendarStatusMessage != res.diagnosticHint { calendarStatusMessage = res.diagnosticHint }
            for w in notionWidgets {
                refreshEngine.recordSuccess(widget: w, detail: res.events.isEmpty ? "0 upcoming in Notion DBs" : "\(res.events.count) events")
            }
        } catch {
            calendarStatusMessage = error.localizedDescription
            for w in notionWidgets {
                refreshEngine.recordError(widget: w, error: error.localizedDescription)
            }
        }
    }

    // MARK: - To-Do Interactive Controls

    func toggleTodo(_ id: UUID) {
        guard let idx = config.todos.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            config.todos[idx].isCompleted.toggle()
        }
        saveConfig()
    }

    func addTodo(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            config.todos.insert(TodoItem(title: trimmed), at: 0)
        }
        saveConfig()
    }

    func removeTodo(_ id: UUID) {
        withAnimation(.easeInOut(duration: 0.18)) {
            config.todos.removeAll { $0.id == id }
        }
        saveConfig()
    }

    func clearCompletedTodos() {
        withAnimation(.easeInOut(duration: 0.18)) {
            config.todos.removeAll { $0.isCompleted }
        }
        saveConfig()
    }
}
