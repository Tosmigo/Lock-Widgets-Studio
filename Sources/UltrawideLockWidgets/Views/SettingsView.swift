import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ControlCenterSection: String, Identifiable, CaseIterable {
    // Basic Settings
    case dashboard
    case profiles
    case appearance
    case privacy
    case displays
    case refreshHealth
    case updates

    // Integrations
    case universalConnectors
    case essentials
    case smartHome
    case mediaGaming
    case financeSports
    case healthHabits
    case aiMakersCreators
    case devSelfHosted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard & Studio"
        case .profiles: return "Profiles & Layouts"
        case .appearance: return "Theme & Appearance"
        case .privacy: return "Privacy Mode"
        case .displays: return "Displays & SkyLight 400"
        case .refreshHealth: return "Refresh & Health"
        case .updates: return "Updates & GitHub"
        case .universalConnectors: return "Universal Connectors"
        case .essentials: return "Essentials & Productivity"
        case .smartHome: return "Smart Home & IoT"
        case .mediaGaming: return "Media & Gaming"
        case .financeSports: return "Finance, News & Sports"
        case .healthHabits: return "Health & Habits"
        case .aiMakersCreators: return "AI, Makers & Creators"
        case .devSelfHosted: return "Dev, IT & Self-Hosted"
        }
    }

    var sfSymbol: String {
        switch self {
        case .dashboard: return "sparkles.rectangle.stack"
        case .profiles: return "rectangle.stack"
        case .appearance: return "paintpalette.fill"
        case .privacy: return "eye.slash.circle.fill"
        case .displays: return "display"
        case .refreshHealth: return "waveform.path.ecg"
        case .updates: return "arrow.triangle.2.circlepath.circle.fill"
        case .universalConnectors: return "point.3.connected.trianglepath.dotted"
        case .essentials: return "calendar"
        case .smartHome: return "house.fill"
        case .mediaGaming: return "play.circle.fill"
        case .financeSports: return "chart.line.uptrend.xyaxis"
        case .healthHabits: return "heart.circle.fill"
        case .aiMakersCreators: return "cube.transparent.fill"
        case .devSelfHosted: return "server.rack"
        }
    }

    var isIntegration: Bool {
        switch self {
        case .dashboard, .profiles, .appearance, .privacy, .displays, .refreshHealth, .updates: return false
        default: return true
        }
    }

    static let basicSections: [ControlCenterSection] = [.dashboard, .profiles, .appearance, .privacy, .displays, .refreshHealth, .updates]
    static let integrationSections: [ControlCenterSection] = [
        .universalConnectors, .essentials, .smartHome, .mediaGaming,
        .financeSports, .healthHabits, .aiMakersCreators, .devSelfHosted
    ]
}

private struct ServiceCardSpec: Identifiable {
    let id: String              // key in config.integrations
    let title: String
    let subtitle: String
    let sfSymbol: String
    let accentHex: String
    let widgetKind: WidgetKind
    let serviceProvider: String
    let zeroKeyFree: Bool
    let urlLabel: String?
    let keyLabel: String?
    let userLabel: String?
    let extraLabel: String?
}

/// Brand-new **Lock Widgets Studio v3.0** Left-Sidebar Control Center (`NavigationSplitView`).
struct SettingsView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var spotifyWebAuth: SpotifyWebAPIAuth
    @ObservedObject var ollamaProvider: OllamaProvider
    @ObservedObject var refreshEngine: RefreshEngine
    @ObservedObject var webhookServer: WebhookReceiverServer
    @ObservedObject var autoUpdater: AutoUpdater
    let onLaunchStudio: () -> Void
    let onLaunchSetupAssistant: () -> Void

    @State private var selection: ControlCenterSection? = .dashboard
    @State private var sidebarSearch: String = ""

    // Profiles UI
    @State private var newProfileName: String = ""
    @State private var profileImportStatus: String? = nil

    // Bambu Cloud 2FA UI
    @State private var bambuPassword: String = ""
    @State private var bambu2FACode: String = ""
    @State private var bambuNeeds2FA: Bool = false
    @State private var bambuStatus: String? = nil
    @State private var isBambuBusy: Bool = false

    // Ollama Host UI
    @State private var newOllamaName: String = ""
    @State private var newOllamaURL: String = ""

    // Per-Service Test Feedback
    @State private var testResultByID: [String: (ok: Bool, msg: String)] = [:]
    @State private var testingServiceIDs: Set<String> = []
    @State private var addedToast: String? = nil

    private var appLogoImage: NSImage? {
        if let url = Bundle.main.url(forResource: "Logo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSApp.applicationIconImage
    }

    var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 225, ideal: 245, max: 280)
        } detail: {
            ZStack(alignment: .bottomTrailing) {
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                if let toast = addedToast {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text(toast).font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThickMaterial)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.green.opacity(0.45), lineWidth: 1))
                    .shadow(radius: 10)
                    .padding(18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .frame(minWidth: 880, idealWidth: 980, minHeight: 600, idealHeight: 680)
    }

    // MARK: - Left Sidebar

    private var sidebarContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            // App Logo & Title Header
            HStack(spacing: 10) {
                if let logo = appLogoImage {
                    Image(nsImage: logo)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 38, height: 38)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                } else {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(.cyan)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lock Widgets Studio")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .lineLimit(1)
                    Text("v\(autoUpdater.currentVersionString) • SkyLight 400")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            Button(action: onLaunchStudio) {
                HStack {
                    Image(systemName: "slider.horizontal.below.square.filled.and.square")
                    Text("Open Studio Editor")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text("⌥⌘E").font(.system(size: 10, design: .monospaced)).opacity(0.75)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.accentColor)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)

            TextField("Filter sections…", text: $sidebarSearch)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5))
                .padding(.horizontal, 12)

            List(selection: $selection) {
                Section("Basic Settings") {
                    ForEach(filteredSections(ControlCenterSection.basicSections)) { sec in
                        Label(sec.title, systemImage: sec.sfSymbol)
                            .tag(sec)
                    }
                }
                Section("Integrations") {
                    ForEach(filteredSections(ControlCenterSection.integrationSections)) { sec in
                        Label(sec.title, systemImage: sec.sfSymbol)
                            .tag(sec)
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }

    private func filteredSections(_ list: [ControlCenterSection]) -> [ControlCenterSection] {
        let q = sidebarSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return list }
        return list.filter { $0.title.lowercased().contains(q) }
    }

    // MARK: - Detail Router

    @ViewBuilder
    private var detailContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                switch selection ?? .dashboard {
                case .dashboard: dashboardView
                case .profiles: profilesView
                case .appearance: appearanceView
                case .privacy: privacyModeView
                case .displays: displaysAndSkyLightView
                case .refreshHealth: refreshHealthView
                case .updates: updatesAndAboutView
                case .universalConnectors: universalConnectorsView
                case .essentials: essentialsIntegrationsView
                case .smartHome: serviceDirectoryView(title: "Smart Home, IoT & Energy", subtitle: "Home Assistant, smart lights & plugs, live security cameras, solar inverters & EVs.", specs: Self.smartHomeSpecs)
                case .mediaGaming: mediaGamingIntegrationsView
                case .financeSports: serviceDirectoryView(title: "Finance, News & Sports", subtitle: "Free live Stocks/Crypto/FX, Formula 1 & ESPN scores, Reddit/HN, plus YNAB & Firefly III.", specs: Self.financeSportsSpecs)
                case .healthHabits: serviceDirectoryView(title: "Health, Fitness & Habits", subtitle: "Strava, Oura Ring, Fitbit, free Duolingo streak tracking, Habitica & WakaTime.", specs: Self.healthHabitsSpecs)
                case .aiMakersCreators: aiMakersCreatorsIntegrationsView
                case .devSelfHosted: serviceDirectoryView(title: "Developers, IT & Self-Hosters", subtitle: "GitHub/GitLab/Linear/Vercel/Sentry, local Docker control, Proxmox/Glances/Kuma, Pi-hole & *arr stack.", specs: Self.devSelfHostedSpecs)
                }
            }
            .padding(22)
        }
    }

    // MARK: - Basic Section 1: Dashboard & Studio

    private var dashboardView: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader("Lock Widgets Studio", subtitle: "Live Desktop & SkyLight Level-400 Lock Screen Dashboard", symbol: "sparkles.rectangle.stack")

            HStack(spacing: 12) {
                statPill(label: "Active Widgets", value: "\(store.config.activeProfile.widgets.count)", icon: "square.grid.2x2.fill", color: .cyan)
                statPill(label: "SkyLight Level", value: "\(SkyLightOperator.shared.verifiedLevel)", icon: "lock.shield.fill", color: SkyLightOperator.shared.isAvailable ? .green : .orange)
                statPill(label: "Network", value: refreshEngine.networkSummary, icon: "wifi", color: refreshEngine.isNetworkReachable ? .green : .red)
                statPill(label: "Profile", value: store.config.activeProfile.name, icon: "rectangle.stack.fill", color: .purple)
            }

            GroupBox("Setup Assistant") {
                HStack(spacing: 12) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.cyan)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Personalize Screen, Colors & Integrations")
                            .font(.system(size: 13, weight: .bold))
                        Text("Re-run the interactive 5-step Setup Assistant anytime to try starter packs, frosted glass themes, or a fresh multi-display layout without deleting your existing profile.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Run Setup Assistant", action: onLaunchSetupAssistant)
                        .buttonStyle(.borderedProminent)
                }
                .padding(8)
            }

            GroupBox("Studio Editor Preferences") {
                VStack(alignment: .leading, spacing: 9) {
                    Text("In Studio Editor (`⌥⌘E`), both **Add Widgets** and **Per-Box Inspector** open as independent movable windows you can drag onto ANY monitor (including your MacBook screen) and automatically dim while dragging widgets underneath.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle("Automatically Clear Screen (hide other apps) when entering Studio Mode", isOn: Binding(
                        get: { store.config.clearScreenByDefaultInStudio },
                        set: { store.config.clearScreenByDefaultInStudio = $0; store.saveConfig() }
                    ))
                    Toggle("Snap widgets to grid while dragging/resizing", isOn: Binding(
                        get: { store.config.snapToGrid },
                        set: { store.config.snapToGrid = $0; store.saveConfig() }
                    ))
                    Stepper("Grid spacing: \(Int(store.config.gridSize)) px", value: Binding(
                        get: { store.config.gridSize },
                        set: { store.config.gridSize = $0; store.saveConfig() }
                    ), in: 4...32, step: 4)
                }
                .padding(8)
            }

            GroupBox("Global Hotkeys") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("• `⌥⌘E` — Toggle Live 1:1 Studio Editor (drag, resize, Clear Screen, movable Add Widgets & Inspector)")
                    Text("• `⌥⌘L` — Toggle Lock Screen Layer (SkyLight Level 400) Preview")
                }
                .font(.caption)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Reset & Delete App") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Reset all saved widgets, settings, and integration credentials to start fresh, or completely delete Lock Widgets Studio and all its data so reinstalling later opens the Setup Assistant as a brand-new installation.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Button {
                            confirmFactoryReset()
                        } label: {
                            Label("Reset to Fresh Install…", systemImage: "arrow.counterclockwise.circle")
                        }
                        .controlSize(.regular)

                        Spacer()

                        Button(role: .destructive) {
                            confirmFullUninstall()
                        } label: {
                            Label("Delete App & All Data…", systemImage: "trash.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.regular)
                    }
                }
                .padding(8)
            }
        }
    }

    private func confirmFactoryReset() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Reset Lock Widgets Studio to Fresh Install?"
        alert.informativeText = "This will permanently delete all saved widgets, profiles, theme settings, and integration credentials, then immediately restart the app into the first-run Setup Assistant."
        alert.addButton(withTitle: "Reset & Restart")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            do {
                try AppUninstaller.performFactoryResetAndRelaunch()
            } catch {
                showToast("Reset failed: \(error.localizedDescription)")
            }
        }
    }

    private func confirmFullUninstall() {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Delete Lock Widgets Studio & All Data?"
        alert.informativeText = "This will quit and permanently delete:\n\n• Lock Widgets Studio.app\n• All saved widgets, layouts, and integration credentials\n• Preferences, logs, and auto-launch agent\n\nIf you install Lock Widgets Studio again later, it will start cleanly from scratch with the Setup Assistant."
        alert.addButton(withTitle: "Delete Everything")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            do {
                try AppUninstaller.performFullUninstall()
            } catch {
                showToast("Uninstall failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Basic Section 2: Profiles & Layouts

    private var profilesView: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Profiles & Layouts", subtitle: "Create separate widget layouts for Work, Gaming, Studio, or Lock-Only setups.", symbol: "rectangle.stack")

            GroupBox("Saved Profiles") {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(store.config.profiles) { prof in
                        HStack {
                            Image(systemName: prof.id == store.config.activeProfileID ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(prof.id == store.config.activeProfileID ? .green : .secondary)
                            Text(prof.name).font(.system(size: 13, weight: .semibold))
                            Text("• \(prof.widgets.count) widgets").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if prof.id != store.config.activeProfileID {
                                Button("Activate") { store.switchProfile(prof.id) }.controlSize(.small)
                            }
                            if store.config.profiles.count > 1 {
                                Button(role: .destructive) { store.deleteProfile(prof.id) } label: {
                                    Image(systemName: "trash")
                                }.controlSize(.small)
                            }
                        }
                    }

                    Divider()

                    HStack(spacing: 8) {
                        TextField("New profile name…", text: $newProfileName).textFieldStyle(.roundedBorder)
                        Button("Duplicate Active") {
                            store.createProfile(name: newProfileName, basedOnCurrent: true)
                            newProfileName = ""
                        }.controlSize(.small)
                        Button("New Default") {
                            store.createProfile(name: newProfileName, basedOnCurrent: false)
                            newProfileName = ""
                        }.controlSize(.small)
                    }

                    HStack(spacing: 8) {
                        Button("Export Active Profile JSON…") { exportActiveProfile() }.controlSize(.small)
                        Button("Import Profile JSON…") { importProfile() }.controlSize(.small)
                        Spacer()
                        Button("Reset Active Layout") { store.resetActiveProfileToDefault() }.controlSize(.small)
                    }

                    if let status = profileImportStatus {
                        Text(status).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(8)
            }
        }
    }

    // MARK: - Basic Section 3: Theme & Appearance

    private var appearanceView: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Theme & Appearance", subtitle: "Apply global presets across your profile, or customize Spotify Song Color, glows, privacy redaction, and textures per box in the Studio Inspector.", symbol: "paintpalette.fill")

            GroupBox("Global Theme Presets (Active Profile)") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(ThemePreset.allPresets) { preset in
                        Button {
                            store.applyGlobalThemePreset(preset)
                            showToast("Applied \(preset.name)")
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(preset.name).font(.system(size: 13, weight: .bold))
                                    Spacer()
                                    if preset.style.colorSource == .spotifySong {
                                        Label("Song Sync", systemImage: "music.note")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundStyle(.green)
                                    }
                                }
                                Text(preset.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color.primary.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }

            GroupBox("Quick Global Actions") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Default Dynamic Color Source", selection: Binding(
                        get: { store.config.activeProfile.globalTheme.colorSource },
                        set: { store.config.activeProfile.globalTheme.colorSource = $0; store.saveConfig(relayout: true) }
                    )) {
                        ForEach(AdaptiveColorSource.allCases) { src in Text(src.label).tag(src) }
                    }

                    HStack {
                        Text("Global Glass Opacity (\(Int(store.config.activeProfile.globalTheme.backgroundOpacity * 100))%)")
                        Slider(value: Binding(
                            get: { store.config.activeProfile.globalTheme.backgroundOpacity },
                            set: { store.config.activeProfile.globalTheme.backgroundOpacity = $0; store.saveConfig() }
                        ), in: 0.0...1.0)
                    }

                    HStack {
                        Text("Global Tint Strength (\(Int(store.config.activeProfile.globalTheme.tintStrength * 100))%)")
                        Slider(value: Binding(
                            get: { store.config.activeProfile.globalTheme.tintStrength },
                            set: { store.config.activeProfile.globalTheme.tintStrength = $0; store.saveConfig() }
                        ), in: 0.0...0.75)
                    }

                    Toggle("Global Breathing Active Glow", isOn: Binding(
                        get: { store.config.activeProfile.globalTheme.breathingGlowWhenActive },
                        set: { store.config.activeProfile.globalTheme.breathingGlowWhenActive = $0; store.saveConfig() }
                    ))

                    Toggle("Global Desktop Hover Auto-Dim", isOn: Binding(
                        get: { store.config.activeProfile.globalTheme.hoverAutoDimEnabled },
                        set: { store.config.activeProfile.globalTheme.hoverAutoDimEnabled = $0; store.saveConfig() }
                    ))
                }
                .padding(8)
            }
        }
    }

    // MARK: - Basic Section 4: Privacy Mode & Protected Widgets

    private var privacyModeView: some View {
        let isPrivacyOn = store.config.isPrivacyModeEnabled
        let selectableWidgets = store.config.activeProfile.widgets.filter { $0.kind != .privacyMode }
        let protectedCount = store.protectedPrivacyWidgetCount

        return VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                "Privacy Mode",
                subtitle: "Blur selected private widgets in 1 click on Desktop or Lock Screen. Unlocking always requires Touch ID (fingerprint) or your Mac user password.",
                symbol: "eye.slash.circle.fill"
            )

            GroupBox("Live Privacy Control") {
                HStack(spacing: 12) {
                    Image(systemName: isPrivacyOn ? "eye.slash.fill" : "lock.open.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(isPrivacyOn ? .orange : .green)
                        .frame(width: 36, height: 36)
                        .background((isPrivacyOn ? Color.orange : Color.green).opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 9))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(isPrivacyOn ? "Privacy Mode is ACTIVE (\(protectedCount) blurred)" : "Privacy Mode is Off")
                            .font(.system(size: 13.5, weight: .bold))
                        Text(isPrivacyOn
                             ? "Disabling Privacy Mode requires \(store.privacyModeManager.biometryLabel)."
                             : "Turn on anytime with 1 click here, in the Menu Bar, or from the Privacy Mode widget on Desktop & Lock Screen.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    Button(isPrivacyOn ? "Unlock (\(store.privacyModeManager.biometryLabel))" : "Enable Privacy Mode") {
                        store.togglePrivacyMode(fromLockScreen: false)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isPrivacyOn ? .orange : .accentColor)

                    Button("+ Add Privacy Widget") {
                        addQuickWidget(.privacyMode)
                    }
                }
                .padding(8)
            }

            GroupBox("Select Widgets to Blur in Privacy Mode (\(protectedCount) of \(selectableWidgets.count) selected)") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Button("Select Sensitive Widgets") {
                            store.selectSensitivePrivacyWidgets()
                        }
                        .controlSize(.small)

                        Button("Clear All") {
                            store.clearAllPrivacyWidgets()
                        }
                        .controlSize(.small)

                        Spacer()
                        Text("Tip: You can also toggle per-widget privacy inside Studio Inspector.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    if selectableWidgets.isEmpty {
                        Text("Add widgets to your profile first, then check which ones should blur when Privacy Mode is enabled.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(selectableWidgets) { w in
                            HStack(spacing: 10) {
                                Image(systemName: w.kind.sfSymbol)
                                    .foregroundStyle(w.style.blurInPrivacyMode ? .orange : .secondary)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(w.effectiveTitle)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Text("\(w.kind.displayName) • \(w.displayName)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()

                                Toggle("Blur in Privacy Mode", isOn: Binding(
                                    get: { store.widget(for: w.id)?.style.blurInPrivacyMode ?? false },
                                    set: { val in
                                        store.updateWidget(w.id, recordUndo: false, relayout: false) {
                                            $0.style.blurInPrivacyMode = val
                                        }
                                    }
                                ))
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            }
                            .padding(.vertical, 4)
                            .padding(.horizontal, 8)
                            .background(w.style.blurInPrivacyMode ? Color.orange.opacity(0.08) : Color.primary.opacity(0.03))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    // MARK: - Basic Section 4: Displays & SkyLight 400

    private var displaysAndSkyLightView: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Displays & SkyLight Level 400", subtitle: "Verified macOS Lock Screen rendering above macOS LockWindow without stealing password focus.", symbol: "display")

            GroupBox("SkyLight Lock Screen Engine") {
                let sky = SkyLightOperator.shared
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Circle().fill(sky.isAvailable ? Color.green : Color.red).frame(width: 9, height: 9)
                        Text("SkyLight Space #\(sky.spaceID) • Verified Absolute Level \(sky.verifiedLevel)")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text("Active Layer: \(store.activeLayerDescription)")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Dual Mode: Show desktop-visible widgets on Desktop Wallpaper layer when unlocked", isOn: Binding(
                        get: { store.config.showOnDesktopWhenUnlocked },
                        set: { store.config.showOnDesktopWhenUnlocked = $0; store.saveConfig(relayout: true) }
                    ))
                    Toggle("Preview Lock Screen Layer (SkyLight 400) right now", isOn: $store.previewLockLayer)
                }
                .padding(8)
            }

            GroupBox("Connected Displays") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(NSScreen.screens, id: \.localizedName) { scr in
                        HStack {
                            Image(systemName: "display")
                            Text(scr.localizedName).font(.system(size: 13, weight: .semibold))
                            Text("(\(Int(scr.frame.width))×\(Int(scr.frame.height)) @ \(Int(scr.backingScaleFactor))x)")
                                .font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Edit in Studio") {
                                store.onEnterStudioMode?(scr.localizedName)
                            }.controlSize(.small)
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    // MARK: - Basic Section 5: Refresh & Health Diagnostics

    private var refreshHealthView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                sectionHeader("Refresh & Health Diagnostics", subtitle: "Live network/wake auto-recovery and per-widget sync status.", symbol: "waveform.path.ecg")
                Spacer()
                Button {
                    store.refreshAll()
                    showToast("Refreshing all active widgets…")
                } label: {
                    Label("Refresh All Now", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
            }

            HStack(spacing: 12) {
                statPill(label: "Network Path", value: refreshEngine.networkSummary, icon: "network", color: refreshEngine.isNetworkReachable ? .green : .red)
                statPill(label: "Total Syncs", value: "\(refreshEngine.totalRefreshesCompleted)", icon: "arrow.triangle.2.circlepath", color: .cyan)
                statPill(label: "Last Recovery", value: refreshEngine.lastAutoRecoveryDate.map { Self.shortTime.string(from: $0) } ?? "None yet", icon: "bolt.shield.fill", color: .purple)
            }

            GroupBox("Active Profile Widgets (\(store.config.activeProfile.widgets.count))") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.config.activeProfile.widgets) { w in
                        let rec = refreshEngine.healthByWidget[w.id]
                        HStack(spacing: 10) {
                            Circle()
                                .fill(healthColor(rec?.status ?? .idle))
                                .frame(width: 8, height: 8)
                            Image(systemName: w.kind.sfSymbol)
                                .foregroundStyle(.secondary)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(w.effectiveTitle).font(.system(size: 12.5, weight: .semibold))
                                Text(rec?.lastDetail.isEmpty == false ? rec!.lastDetail : w.kind.displayName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if let ts = rec?.lastUpdated {
                                Text(Self.shortTime.string(from: ts))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Button("Refresh") {
                                Task { await store.refreshProvider(for: w) }
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 3)
                    }
                }
                .padding(8)
            }
        }
    }

    private func healthColor(_ s: WidgetHealthStatus) -> Color {
        switch s {
        case .ok: return .green
        case .refreshing: return .cyan
        case .warning: return .yellow
        case .error: return .red
        case .idle: return .gray
        }
    }

    // MARK: - Basic Section 6: Automatic Updates & Open-Source GitHub Info

    private var updatesAndAboutView: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                "Automatic Updates & GitHub",
                subtitle: "Open-source macOS releases verified with SHA-256 directly from github.com/\(AutoUpdater.githubRepo).",
                symbol: "arrow.triangle.2.circlepath.circle.fill"
            )

            GroupBox("Installed Version") {
                HStack(spacing: 14) {
                    if let logo = appLogoImage {
                        Image(nsImage: logo)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Lock Widgets Studio v\(autoUpdater.currentVersionString)")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                        Text("Universal macOS (Apple Silicon + Intel) • macOS 13.0+")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            Link("GitHub Repository", destination: URL(string: AutoUpdater.repoWebURL)!)
                                .font(.caption)
                            Link("All Releases", destination: URL(string: AutoUpdater.releasesWebURL)!)
                                .font(.caption)
                        }
                    }
                    Spacer()
                    Button(autoUpdater.isBusy ? "Checking…" : "Check for Updates") {
                        Task { await autoUpdater.checkForUpdates(userInitiated: true) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(autoUpdater.isBusy)
                }
                .padding(8)
            }

            GroupBox("Update Status") {
                VStack(alignment: .leading, spacing: 10) {
                    switch autoUpdater.state {
                    case .idle:
                        if let checked = autoUpdater.lastCheckedAt {
                            Text("Automatic update checks run at launch and every 3 hours • Last checked \(Self.shortTime.string(from: checked))")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("Automatic update checks run quietly at launch and every 3 hours.")
                                .font(.caption).foregroundStyle(.secondary)
                        }

                    case .checking:
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Checking GitHub Releases for newer versions…").font(.caption)
                        }

                    case .upToDate(let checkedDate):
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                            Text("You're up to date (v\(autoUpdater.currentVersionString)) • Last checked \(Self.shortTime.string(from: checkedDate))")
                                .font(.system(size: 12, weight: .semibold))
                        }

                    case .available(let rel):
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "sparkles").foregroundStyle(.green)
                                Text("New Version Available: \(rel.title) (v\(rel.version.description))")
                                    .font(.system(size: 13, weight: .bold))
                                Spacer()
                                Button("Download & Install Now") {
                                    Task { await autoUpdater.downloadAndInstall(rel) }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            if !rel.releaseNotes.isEmpty {
                                ScrollView {
                                    Text(rel.releaseNotes)
                                        .font(.system(size: 11.5))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(maxHeight: 140)
                                .padding(8)
                                .background(Color.primary.opacity(0.05))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            HStack(spacing: 10) {
                                Text("Asset: \(rel.assetName)")
                                    .font(.caption2).foregroundStyle(.secondary)
                                if rel.checksumURL != nil {
                                    Label("SHA-256 Verified", systemImage: "checkmark.shield.fill")
                                        .font(.caption2).foregroundStyle(.green)
                                }
                            }
                        }

                    case .downloading(let prog, let ver):
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Downloading Lock Widgets Studio v\(ver)… \(Int(prog * 100))%")
                                .font(.system(size: 12, weight: .semibold))
                            ProgressView(value: prog)
                        }

                    case .verifying(let ver):
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Verifying SHA-256 checksum & extracting v\(ver)…").font(.caption)
                        }

                    case .installing(let ver):
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Installing v\(ver) and relaunching…").font(.caption)
                        }

                    case .error(let msg):
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text(msg).font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Update Preferences") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Automatically check for new GitHub Releases in the background", isOn: Binding(
                        get: { store.config.autoCheckForUpdates },
                        set: { store.config.autoCheckForUpdates = $0; store.saveConfig() }
                    ))
                    Toggle("Automatically download & install verified updates when available", isOn: Binding(
                        get: { store.config.autoInstallUpdates },
                        set: { store.config.autoInstallUpdates = $0; store.saveConfig() }
                    ))
                    Text("Every downloaded update is checked against the release's `SHA256SUMS.txt` before atomically swapping `Lock Widgets Studio.app` and preserving all your settings and credentials.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(8)
            }
        }
    }

    // MARK: - Integration Section 1: Universal Connectors

    private var universalConnectorsView: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Universal Connectors", subtitle: "Connect literally ANY app, API, smart sensor, automation (Zapier/Make/n8n), or calendar feed.", symbol: "point.3.connected.trianglepath.dotted")

            // 1. Local Webhook Server
            GroupBox("Local HTTP Webhook Receiver (Zapier / Make / n8n / IFTTT / Scripts)") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Circle().fill(webhookServer.isRunning ? Color.green : Color.orange).frame(width: 8, height: 8)
                        Text(webhookServer.isRunning ? "Listening on 0.0.0.0:\(webhookServer.boundPort) (\(webhookServer.totalRequestsReceived) received)" : "Starts automatically when a Webhook widget is added")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Button("+ Add Webhook Widget") { addQuickWidget(.webhookReceiver) }.controlSize(.small)
                    }
                    HStack(spacing: 10) {
                        Text("Port:").font(.caption)
                        TextField("43822", value: Binding(
                            get: { store.config.webhookPort },
                            set: { store.config.webhookPort = max(1025, min(65535, $0)); store.saveConfig(resyncBambu: true) }
                        ), format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)

                        Toggle("Require Authorization: Bearer Token", isOn: Binding(
                            get: { store.config.webhookRequireAuth },
                            set: { store.config.webhookRequireAuth = $0; store.saveConfig(resyncBambu: true) }
                        ))
                        .font(.caption)
                    }
                    if store.config.webhookRequireAuth {
                        HStack {
                            Text("Token:").font(.caption)
                            Text(store.config.webhookSecretToken).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                            Button("Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(store.config.webhookSecretToken, forType: .string)
                            }.controlSize(.mini)
                        }
                    }
                }
                .padding(8)
            }

            // 2. Global iCal .ics Feed URLs
            GroupBox("Universal iCal (.ics) Calendar Feeds (Google / iCloud / Outlook / Notion Calendar)") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Paste private `.ics` feed URLs (comma or newline separated). They populate both standalone **iCal Calendar** widgets AND automatically merge into **Notion Calendar** when merge is enabled.")
                        .font(.caption).foregroundStyle(.secondary)
                    TextField("https://calendar.google.com/calendar/ical/…/basic.ics", text: credentialBinding("ical", \.baseURL))
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Button("Sync iCal Now") { Task { await store.refreshAllCalendarsAndReminders() } }.controlSize(.small)
                        Spacer()
                        Button("+ Add iCal Widget") { addQuickWidget(.icalCalendar) }.controlSize(.small)
                    }
                }
                .padding(8)
            }

            // 3. Generic REST/JSON, MQTT, RSS/Atom, Sandboxed HTML Quick Launchers
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                quickConnectorCard(title: "REST / JSON API & Shell", desc: "Custom headers, multi-path dot extraction (`Label=data.price`), sparklines & shell commands.", symbol: "terminal.fill", kind: .customCommand)
                quickConnectorCard(title: "Generic MQTT Client", desc: "Plain TCP (1883) or TLS (8883) subscriber with JSON path & one-click publish toggle.", symbol: "antenna.radiowaves.left.and.right", kind: .mqttClient)
                quickConnectorCard(title: "RSS / Atom News Feed", desc: "Follow any blog, news outlet, podcast, or Substack RSS feed.", symbol: "newspaper.fill", kind: .rssFeed)
                quickConnectorCard(title: "Sandboxed HTML / WebView", desc: "Transparent inline HTML/CSS/JS mini-cards or live HTTPS embed widgets.", symbol: "globe", kind: .htmlEmbed)
            }
        }
    }

    private func quickConnectorCard(title: String, desc: String, symbol: String, kind: WidgetKind) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: symbol).foregroundStyle(.cyan)
                    Text(title).font(.system(size: 12.5, weight: .bold))
                    Spacer()
                }
                Text(desc).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                Spacer(minLength: 2)
                Button("+ Add Widget") { addQuickWidget(kind) }.controlSize(.small)
            }
            .padding(4)
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        }
    }

    // MARK: - Integration Section 2: Essentials & Productivity (Notion + Apple EventKit + All Productivity APIs)

    private var essentialsIntegrationsView: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Essentials & Productivity", subtitle: "Notion Calendar, Apple Calendar & Reminders (EventKit), Air Quality, Tasks, Inbox, Photos & Deliveries.", symbol: "calendar")

            // Notion Calendar Dedicated Card
            GroupBox("Notion Calendar (Official REST API + Apple/.ics Merge)") {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Open your calendar DB in Notion → `⋯` → Connections → select your integration, then click **Discover Databases**. If your Notion Calendar events live in Google or iCloud, enable **Apple Calendar / .ics merge** in the widget inspector!")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        SecureField("ntn_… or secret_…", text: Binding(
                            get: { store.config.notionToken },
                            set: { store.config.notionToken = $0; store.saveConfig() }
                        ))
                        .textFieldStyle(.roundedBorder)

                        Button(store.isDiscoveringDatabases ? "Searching…" : "Discover DBs") {
                            Task { await store.discoverNotionDatabases() }
                        }
                        .disabled(store.isDiscoveringDatabases || store.config.notionToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button("+ Add Widget") { addQuickWidget(.notionCalendar) }.controlSize(.small)
                    }

                    if let msg = store.discoveryMessage {
                        Text(msg).font(.caption).foregroundStyle(.secondary)
                    }

                    if !store.config.notionDatabases.isEmpty {
                        ForEach($store.config.notionDatabases) { $db in
                            Toggle(isOn: $db.isEnabled) {
                                HStack(spacing: 6) {
                                    Circle().fill(Color(hex: db.colorHex)).frame(width: 8, height: 8)
                                    Text(db.title).font(.system(size: 12, weight: .semibold))
                                    Text("(\(db.dateProperty))").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .onChange(of: db.isEnabled) { _ in
                                store.saveConfig()
                                Task { await store.refreshNotionCalendar() }
                            }
                        }
                    }
                }
                .padding(8)
            }

            // Apple Calendar & Reminders Native EventKit
            GroupBox("Apple Calendar & Reminders (Native macOS EventKit — iCloud / Google / Outlook)") {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Zero API keys required. Syncs every calendar & reminder list already configured in macOS System Settings → Internet Accounts.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("+ Apple Calendar") { addQuickWidget(.appleCalendar) }.controlSize(.small)
                    Button("+ Apple Reminders") { addQuickWidget(.appleReminders) }.controlSize(.small)
                }
                .padding(8)
            }

            // Remaining Essentials Service Directory
            serviceCardsGrid(Self.essentialsSpecs)
        }
    }

    // MARK: - Integration Section 4: Media & Gaming (Spotify+ PKCE + Apple Music + Directory)

    private var mediaGamingIntegrationsView: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Media, Entertainment & Gaming", subtitle: "Spotify+ real Liked Songs sync, Apple Music, Plex/Jellyfin/Tautulli, Twitch, Letterboxd & Minecraft.", symbol: "play.circle.fill")

            // Spotify+ Real Web API PKCE Card
            GroupBox("Spotify+ (Seek Slider, Album Song Color Sync, LRCLIB Lyrics & Real /v1/me/library Liked Songs)") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Redirect URI: `\(SpotifyWebAPIAuth.redirectURI)` • Syncs directly with your real Spotify Liked Songs.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        TextField("Spotify Client ID", text: Binding(
                            get: { store.config.spotifyClientID },
                            set: { store.config.spotifyClientID = $0; store.saveConfig() }
                        )).textFieldStyle(.roundedBorder)

                        Button(spotifyWebAuth.isSigningIn ? "Waiting…" : "Sign In (PKCE)") {
                            spotifyWebAuth.startSignIn(clientID: store.config.spotifyClientID) { bundle in
                                store.config.spotifyAccessToken = bundle.accessToken
                                store.config.spotifyRefreshToken = bundle.refreshToken
                                store.config.spotifyTokenExpiry = bundle.expiry
                                store.saveConfig()
                                Task { await store.syncSpotifyWebAPILikedStatus() }
                            }
                        }
                        .disabled(spotifyWebAuth.isSigningIn || store.config.spotifyClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button("+ Add Spotify+") { addQuickWidget(.spotify) }.controlSize(.small)
                    }
                    HStack {
                        if store.isSpotifyWebAPIConnected {
                            Label("Connected (/v1/me/library)", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                            Spacer()
                            Button("Disconnect", role: .destructive) {
                                store.config.spotifyAccessToken = ""
                                store.config.spotifyRefreshToken = ""
                                store.config.spotifyTokenExpiry = nil
                                store.spotifyStore.webAPILiked = false
                                store.saveConfig()
                            }.controlSize(.mini)
                        } else if let st = spotifyWebAuth.authStatus {
                            Text(st).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(8)
            }

            GroupBox("Apple Music (Native Music.app)") {
                HStack {
                    Text("Live playback controls and progress bar via Music.app (zero API key required).")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("+ Add Apple Music") { addQuickWidget(.appleMusic) }.controlSize(.small)
                }
                .padding(8)
            }

            serviceCardsGrid(Self.mediaGamingSpecs)
        }
    }

    // MARK: - Integration Section 7: AI, Makers & Creators (Bambu Lab + Multi-Host Ollama + Cloud AI + 3D Printers + Creators)

    private var aiMakersCreatorsIntegrationsView: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("AI, Makers & Creators", subtitle: "Bambu Lab 3D Printers (live 20fps camera & auto-refreshing print thumbnails), Ollama, Cloud AI, ComfyUI, Klipper & Creator revenue.", symbol: "cube.transparent.fill")

            // Bambu Lab Dedicated Card
            GroupBox("Bambu Lab Cloud & LAN 20fps Camera") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("Region", selection: Binding(
                            get: { store.config.bambuCloudRegion },
                            set: { store.config.bambuCloudRegion = $0; store.saveConfig() }
                        )) {
                            Text("Global / EU / US").tag("global")
                            Text("China").tag("china")
                        }.frame(width: 200)
                        if !store.config.bambuCloudToken.isEmpty {
                            Label("Signed in (\(store.config.bambuCloudEmail))", systemImage: "checkmark.seal.fill")
                                .font(.caption).foregroundStyle(.green)
                        }
                        Spacer()
                        Button("+ Add Bambu Widget") { addQuickWidget(.bambuLab) }.controlSize(.small)
                    }

                    HStack(spacing: 8) {
                        TextField("Bambu Cloud Email", text: Binding(
                            get: { store.config.bambuCloudEmail },
                            set: { store.config.bambuCloudEmail = $0; store.saveConfig() }
                        )).textFieldStyle(.roundedBorder)
                        SecureField("Password", text: $bambuPassword).textFieldStyle(.roundedBorder)
                        Button(isBambuBusy ? "…" : "Sign In") { submitBambuLogin(withCode: false) }
                            .disabled(isBambuBusy || store.config.bambuCloudEmail.isEmpty || bambuPassword.isEmpty)
                    }

                    if bambuNeeds2FA {
                        HStack {
                            TextField("6-digit Email / 2FA Code", text: $bambu2FACode).textFieldStyle(.roundedBorder)
                            Button("Verify Code") { submitBambuLogin(withCode: true) }.disabled(isBambuBusy || bambu2FACode.isEmpty)
                        }
                    }

                    if !store.config.bambuPrinters.isEmpty {
                        ForEach($store.config.bambuPrinters) { $printer in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text("\(printer.name)").font(.system(size: 12, weight: .bold))
                                    Text("(\(printer.model) • \(printer.serial))").font(.caption2).foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Refresh Cover") { Task { await store.bambuProvider.refreshCoverThumbnails(force: true) } }.controlSize(.mini)
                                }
                                HStack(spacing: 8) {
                                    TextField("LAN / Tailscale IP", text: $printer.lanIP).textFieldStyle(.roundedBorder).font(.system(size: 11))
                                    TextField("Access Code", text: $printer.accessCode).textFieldStyle(.roundedBorder).font(.system(size: 11)).frame(width: 130)
                                    Picker("", selection: $printer.cameraProtocol) {
                                        ForEach(BambuCameraProtocol.allCases) { p in Text(p.label).tag(p) }
                                    }.labelsHidden().frame(width: 170)
                                    Toggle("LAN MQTT", isOn: $printer.preferLANMQTT).font(.caption)
                                }
                            }
                            .padding(7)
                            .background(Color.primary.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .onChange(of: printer) { _ in store.saveConfig(resyncBambu: true) }
                        }
                    }

                    if let bambuStatus {
                        Text(bambuStatus).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(8)
            }

            // Multi-Host Ollama Card
            GroupBox("Ollama Multi-Host AI (Local & LAN / Tailscale IPs)") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.config.ollamaHosts) { host in
                        let st = ollamaProvider.hostStates[host.id]
                        HStack {
                            Circle().fill(st?.isOnline == true ? Color.green : Color.orange).frame(width: 8, height: 8)
                            Text(host.name).font(.system(size: 12, weight: .semibold))
                            Text(host.baseURL).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Test") { Task { await store.ollamaProvider.refreshHost(host) } }.controlSize(.mini)
                            if store.config.ollamaHosts.count > 1 {
                                Button(role: .destructive) {
                                    store.config.ollamaHosts.removeAll { $0.id == host.id }
                                    store.saveConfig()
                                } label: { Image(systemName: "trash") }.controlSize(.mini)
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        TextField("Label", text: $newOllamaName).textFieldStyle(.roundedBorder).frame(width: 120)
                        TextField("http://192.168.1.50:11434", text: $newOllamaURL).textFieldStyle(.roundedBorder)
                        Button("Add") {
                            let raw = newOllamaURL.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !raw.isEmpty else { return }
                            let host = OllamaHostConfig(name: newOllamaName.isEmpty ? raw : newOllamaName, baseURL: OllamaProvider.normalizedBaseURL(raw))
                            store.config.ollamaHosts.append(host); store.saveConfig()
                            newOllamaName = ""; newOllamaURL = ""
                            Task { await store.ollamaProvider.refreshHost(host) }
                        }.controlSize(.small)
                        Button("+ Add Ollama Widget") { addQuickWidget(.ollamaChat) }.controlSize(.small)
                    }
                }
                .padding(8)
            }

            serviceCardsGrid(Self.aiMakersCreatorsSpecs)
        }
    }

    // MARK: - Generic Integration Directory Renderer (Used Across All 7 Categories!)

    private func serviceDirectoryView(title: String, subtitle: String, specs: [ServiceCardSpec]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(title, subtitle: subtitle, symbol: selection?.sfSymbol ?? "puzzlepiece.extension.fill")
            serviceCardsGrid(specs)
        }
    }

    private func serviceCardsGrid(_ specs: [ServiceCardSpec]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(specs) { spec in
                serviceCard(spec)
            }
        }
    }

    private func serviceCard(_ spec: ServiceCardSpec) -> some View {
        let configured = spec.zeroKeyFree || store.config.credential(for: spec.id).isConfigured
        let isTesting = testingServiceIDs.contains(spec.id)
        let testRes = testResultByID[spec.id]

        return GroupBox {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Image(systemName: spec.sfSymbol)
                        .foregroundStyle(Color(hex: spec.accentHex))
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(spec.title).font(.system(size: 12.5, weight: .bold)).lineLimit(1)
                        Text(spec.subtitle).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(spec.zeroKeyFree ? "FREE" : (configured ? "SET" : "KEY"))
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(configured ? .green : .secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background((configured ? Color.green : Color.secondary).opacity(0.15))
                        .clipShape(Capsule())
                }

                if let urlLabel = spec.urlLabel {
                    TextField(urlLabel, text: credentialBinding(spec.id, \.baseURL))
                        .textFieldStyle(.roundedBorder).font(.system(size: 11))
                }
                if let keyLabel = spec.keyLabel {
                    SecureField(keyLabel, text: credentialBinding(spec.id, \.apiKey))
                        .textFieldStyle(.roundedBorder).font(.system(size: 11))
                }
                if let userLabel = spec.userLabel {
                    TextField(userLabel, text: credentialBinding(spec.id, \.username))
                        .textFieldStyle(.roundedBorder).font(.system(size: 11))
                }
                if let extraLabel = spec.extraLabel {
                    TextField(extraLabel, text: credentialBinding(spec.id, \.extra))
                        .textFieldStyle(.roundedBorder).font(.system(size: 11))
                }

                HStack(spacing: 6) {
                    Button(isTesting ? "Testing…" : "Test") {
                        testingServiceIDs.insert(spec.id)
                        Task {
                            let res = await store.integrationHub.testConnection(kind: spec.widgetKind, serviceProvider: spec.serviceProvider, config: store.config)
                            testResultByID[spec.id] = (ok: res.ok, msg: res.message)
                            testingServiceIDs.remove(spec.id)
                        }
                    }
                    .controlSize(.small)
                    .disabled(isTesting)

                    Spacer()

                    Button("+ Add Widget") {
                        addQuickWidget(spec.widgetKind, serviceProvider: spec.serviceProvider)
                    }
                    .controlSize(.small)
                }

                if let res = testRes {
                    Text(res.msg)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(res.ok ? .green : .orange)
                        .lineLimit(2)
                }
            }
            .padding(4)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    // MARK: - Shared Helpers

    private func credentialBinding(_ serviceID: String, _ keyPath: WritableKeyPath<IntegrationCredential, String>) -> Binding<String> {
        Binding(
            get: { store.config.credential(for: serviceID)[keyPath: keyPath] },
            set: { val in
                var cred = store.config.credential(for: serviceID)
                cred[keyPath: keyPath] = val
                store.config.setCredential(cred, for: serviceID)
                store.saveConfig()
            }
        )
    }

    private func addQuickWidget(_ kind: WidgetKind, serviceProvider: String? = nil) {
        let targetScreen = NSScreen.screens.first(where: { $0.localizedName.localizedCaseInsensitiveContains(store.studioEditingDisplayName) }) ?? NSScreen.screens.first
        let dispName = targetScreen?.localizedName ?? "LG ULTRAWIDE"
        let size = targetScreen?.frame.size ?? CGSize(width: 2560, height: 1080)
        store.addWidget(kind: kind, onDisplay: dispName, screenSize: size, serviceProvider: serviceProvider)
        showToast("Added \(kind.displayName) to \(dispName)")
    }

    private func showToast(_ text: String) {
        withAnimation(.easeInOut(duration: 0.2)) { addedToast = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if addedToast == text {
                withAnimation(.easeInOut(duration: 0.2)) { addedToast = nil }
            }
        }
    }

    private func sectionHeader(_ title: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.cyan)
                .frame(width: 36, height: 36)
                .background(Color.cyan.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 18, weight: .bold, design: .rounded))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func statPill(label: String, value: String, icon: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(color).font(.system(size: 15))
            VStack(alignment: .leading, spacing: 1) {
                Text(label.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                Text(value).font(.system(size: 13, weight: .bold)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.primary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func submitBambuLogin(withCode: Bool) {
        isBambuBusy = true
        bambuStatus = withCode ? "Verifying 2FA code…" : "Signing in to Bambu Cloud…"
        Task {
            defer { isBambuBusy = false }
            do {
                let res = try await BambuCloudAuth.login(
                    region: store.config.bambuCloudRegion,
                    email: store.config.bambuCloudEmail,
                    password: bambuPassword,
                    verificationCode: withCode ? bambu2FACode : nil
                )
                store.config.bambuCloudToken = res.accessToken
                store.config.bambuCloudUID = res.uid
                bambuNeeds2FA = false; bambu2FACode = ""; bambuPassword = ""
                store.saveConfig(resyncBambu: true)
                let discovered = try await BambuCloudAuth.discoverPrinters(region: store.config.bambuCloudRegion, token: res.accessToken)
                let old = Dictionary(uniqueKeysWithValues: store.config.bambuPrinters.map { ($0.serial, $0) })
                store.config.bambuPrinters = discovered.map { p in
                    if var ex = old[p.serial] { ex.name = p.name; ex.model = p.model; if ex.accessCode.isEmpty { ex.accessCode = p.accessCode }; return ex }
                    return p
                }
                store.saveConfig(resyncBambu: true)
                bambuStatus = "Signed in! Found \(discovered.count) printer(s)."
            } catch BambuCloudError.verificationCodeRequired(let msg) {
                bambuNeeds2FA = true; bambuStatus = msg
            } catch {
                bambuStatus = error.localizedDescription
            }
        }
    }

    private func exportActiveProfile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(store.config.activeProfile.name.replacingOccurrences(of: " ", with: "_")).lwsprofile.json"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try ConfigStore.shared.exportProfileData(store.config.activeProfile)
                try data.write(to: url)
                profileImportStatus = "Exported profile (secret-free) to \(url.lastPathComponent)."
            } catch {
                profileImportStatus = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func importProfile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let imported = try ConfigStore.shared.importProfileData(Data(contentsOf: url))
                store.config.profiles.append(imported)
                store.switchProfile(imported.id)
                profileImportStatus = "Imported '\(imported.name)' (\(imported.widgets.count) widgets)."
            } catch {
                profileImportStatus = "Import failed: \(error.localizedDescription)"
            }
        }
    }

    private static let shortTime: DateFormatter = {
        let df = DateFormatter(); df.dateFormat = "HH:mm:ss"; return df
    }()

    // MARK: - Complete Service Catalog Specs Across All 7 Categories

    private static let essentialsSpecs: [ServiceCardSpec] = [
        .init(id: "openmeteo_aqi", title: "Open-Meteo Air Quality & Pollen", subtitle: "AQI, PM2.5, UV & grass pollen (zero key)", sfSymbol: "aqi.medium", accentHex: "#34D399", widgetKind: .airQuality, serviceProvider: "open-meteo", zeroKeyFree: true, urlLabel: nil, keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "iqair", title: "IQAir AirVisual", subtitle: "US AQI station data", sfSymbol: "aqi.high", accentHex: "#38BDF8", widgetKind: .airQuality, serviceProvider: "iqair", zeroKeyFree: false, urlLabel: nil, keyLabel: "IQAir API Key", userLabel: nil, extraLabel: nil),
        .init(id: "todoist", title: "Todoist", subtitle: "Open tasks with one-click check-off", sfSymbol: "checkmark.circle.fill", accentHex: "#E44332", widgetKind: .taskIntegration, serviceProvider: "todoist", zeroKeyFree: false, urlLabel: nil, keyLabel: "Todoist API Token", userLabel: nil, extraLabel: nil),
        .init(id: "ticktick", title: "TickTick", subtitle: "Project tasks & due dates", sfSymbol: "checkmark.seal.fill", accentHex: "#4772FA", widgetKind: .taskIntegration, serviceProvider: "ticktick", zeroKeyFree: false, urlLabel: nil, keyLabel: "OAuth Bearer Token", userLabel: nil, extraLabel: nil),
        .init(id: "trello", title: "Trello", subtitle: "Board & member cards", sfSymbol: "rectangle.split.3x1.fill", accentHex: "#0079BF", widgetKind: .taskIntegration, serviceProvider: "trello", zeroKeyFree: false, urlLabel: "Optional Board ID", keyLabel: "Trello API Key", userLabel: nil, extraLabel: "Trello Token"),
        .init(id: "asana", title: "Asana", subtitle: "Assigned & project tasks", sfSymbol: "circle.grid.2x2.fill", accentHex: "#F06A6A", widgetKind: .taskIntegration, serviceProvider: "asana", zeroKeyFree: false, urlLabel: nil, keyLabel: "Personal Access Token", userLabel: nil, extraLabel: "Optional Project GID"),
        .init(id: "obsidian", title: "Obsidian Local REST API", subtitle: "Daily note & tasks from local vault", sfSymbol: "book.closed.fill", accentHex: "#A78BFA", widgetKind: .taskIntegration, serviceProvider: "obsidian", zeroKeyFree: false, urlLabel: "http://127.0.0.1:27123", keyLabel: "Local REST API Key", userLabel: nil, extraLabel: nil),
        .init(id: "gmail", title: "Gmail", subtitle: "Live Inbox unread counter", sfSymbol: "envelope.badge.fill", accentHex: "#EA4335", widgetKind: .inboxMonitor, serviceProvider: "gmail", zeroKeyFree: false, urlLabel: nil, keyLabel: "OAuth Access Token", userLabel: nil, extraLabel: nil),
        .init(id: "outlook", title: "Microsoft Outlook", subtitle: "Unread inbox preview via Graph", sfSymbol: "envelope.open.fill", accentHex: "#0078D4", widgetKind: .inboxMonitor, serviceProvider: "outlook", zeroKeyFree: false, urlLabel: nil, keyLabel: "Graph Bearer Token", userLabel: nil, extraLabel: nil),
        .init(id: "slack", title: "Slack", subtitle: "Channels & latest messages", sfSymbol: "number.square.fill", accentHex: "#E01E5A", widgetKind: .inboxMonitor, serviceProvider: "slack", zeroKeyFree: false, urlLabel: nil, keyLabel: "Slack Token (xoxp-/xoxb-)", userLabel: nil, extraLabel: "Optional Channel ID"),
        .init(id: "discord", title: "Discord", subtitle: "Server online count or channel feed", sfSymbol: "bubble.left.and.bubble.right.fill", accentHex: "#5865F2", widgetKind: .inboxMonitor, serviceProvider: "discord", zeroKeyFree: false, urlLabel: nil, keyLabel: "Optional Bot Token", userLabel: nil, extraLabel: "Server ID or Channel ID"),
        .init(id: "teams", title: "Microsoft Teams", subtitle: "Recent chats via Graph API", sfSymbol: "person.2.fill", accentHex: "#6264A7", widgetKind: .inboxMonitor, serviceProvider: "teams", zeroKeyFree: false, urlLabel: nil, keyLabel: "Graph Bearer Token", userLabel: nil, extraLabel: nil),
        .init(id: "unsplash", title: "Unsplash Photos", subtitle: "Rotating high-res photography", sfSymbol: "photo.fill", accentHex: "#FFFFFF", widgetKind: .photoFrame, serviceProvider: "unsplash", zeroKeyFree: false, urlLabel: nil, keyLabel: "Unsplash Access Key", userLabel: nil, extraLabel: nil),
        .init(id: "immich", title: "Immich Self-Hosted Photos", subtitle: "Random photo frame from Immich", sfSymbol: "photo.stack.fill", accentHex: "#4250AF", widgetKind: .photoFrame, serviceProvider: "immich", zeroKeyFree: false, urlLabel: "Immich Server URL", keyLabel: "Immich API Key", userLabel: nil, extraLabel: nil),
        .init(id: "commute", title: "Google Maps Commute ETA", subtitle: "Live traffic duration", sfSymbol: "car.fill", accentHex: "#38BDF8", widgetKind: .commuteDelivery, serviceProvider: "commute", zeroKeyFree: false, urlLabel: nil, keyLabel: "Maps Directions API Key", userLabel: nil, extraLabel: "Origin|Destination"),
        .init(id: "17track", title: "17TRACK Packages", subtitle: "Live parcel delivery tracking", sfSymbol: "shippingbox.fill", accentHex: "#F59E0B", widgetKind: .commuteDelivery, serviceProvider: "17track", zeroKeyFree: false, urlLabel: nil, keyLabel: "17TRACK API Key", userLabel: nil, extraLabel: "Tracking Number"),
        .init(id: "aftership", title: "AfterShip", subtitle: "Active package tracker list", sfSymbol: "shippingbox.fill", accentHex: "#FB923C", widgetKind: .commuteDelivery, serviceProvider: "aftership", zeroKeyFree: false, urlLabel: nil, keyLabel: "AfterShip API Key", userLabel: nil, extraLabel: nil)
    ]

    private static let smartHomeSpecs: [ServiceCardSpec] = [
        .init(id: "homeAssistant", title: "Home Assistant", subtitle: "Live sensors & interactive entity toggles", sfSymbol: "house.fill", accentHex: "#18BCF2", widgetKind: .homeAssistant, serviceProvider: "homeAssistant", zeroKeyFree: false, urlLabel: "http://homeassistant.local:8123", keyLabel: "Long-Lived Access Token", userLabel: nil, extraLabel: "Default Entity IDs (comma-sep)"),
        .init(id: "hue", title: "Philips Hue Bridge", subtitle: "Local light status & one-click toggles", sfSymbol: "lightbulb.led.fill", accentHex: "#FBBF24", widgetKind: .smartLightControl, serviceProvider: "hue", zeroKeyFree: false, urlLabel: "http://<bridge-ip>", keyLabel: "Hue API Username", userLabel: nil, extraLabel: nil),
        .init(id: "shelly", title: "Shelly Plugs & Relays", subtitle: "Live wattage & local relay toggle", sfSymbol: "powerplug.fill", accentHex: "#34D399", widgetKind: .smartLightControl, serviceProvider: "shelly", zeroKeyFree: false, urlLabel: "http://192.168.1.50", keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "wled", title: "WLED LED Strips", subtitle: "Brightness, state & power toggle", sfSymbol: "sparkles", accentHex: "#EC4899", widgetKind: .smartLightControl, serviceProvider: "wled", zeroKeyFree: false, urlLabel: "http://<wled-ip>", keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "govee", title: "Govee Lights", subtitle: "Cloud device status", sfSymbol: "light.strip.2.fill", accentHex: "#38BDF8", widgetKind: .smartLightControl, serviceProvider: "govee", zeroKeyFree: false, urlLabel: nil, keyLabel: "Govee API Key", userLabel: nil, extraLabel: nil),
        .init(id: "nanoleaf", title: "Nanoleaf Panels", subtitle: "Active scene, brightness & toggle", sfSymbol: "hexagon.fill", accentHex: "#A78BFA", widgetKind: .smartLightControl, serviceProvider: "nanoleaf", zeroKeyFree: false, urlLabel: "http://<ip>:16021", keyLabel: "Auth Token", userLabel: nil, extraLabel: nil),
        .init(id: "switchbot", title: "SwitchBot", subtitle: "Bots, curtains & meters", sfSymbol: "switch.2", accentHex: "#EF4444", widgetKind: .smartLightControl, serviceProvider: "switchbot", zeroKeyFree: false, urlLabel: nil, keyLabel: "SwitchBot Open Token", userLabel: nil, extraLabel: nil),
        .init(id: "smartthings", title: "Samsung SmartThings", subtitle: "Connected home devices", sfSymbol: "homekit", accentHex: "#15BFFF", widgetKind: .smartLightControl, serviceProvider: "smartthings", zeroKeyFree: false, urlLabel: nil, keyLabel: "Personal Access Token", userLabel: nil, extraLabel: nil),
        .init(id: "frigate", title: "Frigate NVR / RTSP Cameras", subtitle: "Snapshots + live RTSP (Reolink, Tapo…)", sfSymbol: "video.fill", accentHex: "#38BDF8", widgetKind: .genericCamera, serviceProvider: "frigate", zeroKeyFree: false, urlLabel: "http://<frigate-ip>:5000", keyLabel: nil, userLabel: nil, extraLabel: "Default Camera Name"),
        .init(id: "enphase", title: "Enphase Solar", subtitle: "Live solar kW & daily kWh", sfSymbol: "sun.max.fill", accentHex: "#FBBF24", widgetKind: .energyEV, serviceProvider: "enphase", zeroKeyFree: false, urlLabel: "http://envoy.local", keyLabel: "Optional Envoy JWT Token", userLabel: nil, extraLabel: nil),
        .init(id: "solaredge", title: "SolarEdge", subtitle: "Inverter live production", sfSymbol: "sun.max.fill", accentHex: "#F59E0B", widgetKind: .energyEV, serviceProvider: "solaredge", zeroKeyFree: false, urlLabel: nil, keyLabel: "SolarEdge API Key", userLabel: nil, extraLabel: "Site ID"),
        .init(id: "octopus", title: "Octopus Energy", subtitle: "Live Agile electricity tariff", sfSymbol: "bolt.fill", accentHex: "#EC4899", widgetKind: .energyEV, serviceProvider: "octopus", zeroKeyFree: false, urlLabel: "Optional Tariff URL", keyLabel: "Octopus API Key", userLabel: nil, extraLabel: nil),
        .init(id: "tesla", title: "Tesla Vehicle / EV", subtitle: "Battery SoC, range & charging status", sfSymbol: "bolt.car.fill", accentHex: "#34D399", widgetKind: .energyEV, serviceProvider: "tesla", zeroKeyFree: false, urlLabel: "Optional Fleet API URL", keyLabel: "Bearer Access Token", userLabel: nil, extraLabel: "Vehicle ID")
    ]

    private static let mediaGamingSpecs: [ServiceCardSpec] = [
        .init(id: "minecraft", title: "Minecraft Java Server Ping", subtitle: "Live player count, MOTD & ms (zero key)", sfSymbol: "gamecontroller.fill", accentHex: "#22C55E", widgetKind: .gamingHub, serviceProvider: "minecraft", zeroKeyFree: true, urlLabel: nil, keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "letterboxd", title: "Letterboxd Diary", subtitle: "Recent films via public RSS (zero key)", sfSymbol: "film.fill", accentHex: "#00E054", widgetKind: .entertainmentTracker, serviceProvider: "letterboxd", zeroKeyFree: true, urlLabel: nil, keyLabel: nil, userLabel: "Letterboxd Username", extraLabel: nil),
        .init(id: "plex", title: "Plex Media Server", subtitle: "Active streams & watchers", sfSymbol: "play.tv.fill", accentHex: "#E5A00D", widgetKind: .mediaServer, serviceProvider: "plex", zeroKeyFree: false, urlLabel: "http://<plex-ip>:32400", keyLabel: "X-Plex-Token", userLabel: nil, extraLabel: nil),
        .init(id: "tautulli", title: "Tautulli", subtitle: "Streams & total Mbps bandwidth", sfSymbol: "tv.fill", accentHex: "#F59E0B", widgetKind: .mediaServer, serviceProvider: "tautulli", zeroKeyFree: false, urlLabel: "http://<ip>:8181", keyLabel: "Tautulli API Key", userLabel: nil, extraLabel: nil),
        .init(id: "jellyfin", title: "Jellyfin", subtitle: "Live Now Playing streams", sfSymbol: "play.tv.fill", accentHex: "#A855F7", widgetKind: .mediaServer, serviceProvider: "jellyfin", zeroKeyFree: false, urlLabel: "http://<ip>:8096", keyLabel: "Jellyfin API Key", userLabel: nil, extraLabel: nil),
        .init(id: "emby", title: "Emby", subtitle: "Active media sessions", sfSymbol: "play.tv.fill", accentHex: "#52B54B", widgetKind: .mediaServer, serviceProvider: "emby", zeroKeyFree: false, urlLabel: "http://<ip>:8096", keyLabel: "Emby API Key", userLabel: nil, extraLabel: nil),
        .init(id: "audiobookshelf", title: "Audiobookshelf", subtitle: "In-progress audiobooks", sfSymbol: "headphones", accentHex: "#F59E0B", widgetKind: .mediaServer, serviceProvider: "audiobookshelf", zeroKeyFree: false, urlLabel: "http://<ip>:13378", keyLabel: "API Bearer Token", userLabel: nil, extraLabel: nil),
        .init(id: "twitch", title: "Twitch Live", subtitle: "Live followed streamers & viewers", sfSymbol: "video.badge.waveform.fill", accentHex: "#9146FF", widgetKind: .entertainmentTracker, serviceProvider: "twitch", zeroKeyFree: false, urlLabel: nil, keyLabel: "OAuth Bearer Token", userLabel: "Channel Logins (comma-sep)", extraLabel: "Twitch Client ID"),
        .init(id: "lastfm", title: "Last.fm", subtitle: "Recent scrobbles & Now Playing", sfSymbol: "waveform", accentHex: "#D51007", widgetKind: .entertainmentTracker, serviceProvider: "lastfm", zeroKeyFree: false, urlLabel: nil, keyLabel: "Last.fm API Key", userLabel: "Last.fm Username", extraLabel: nil),
        .init(id: "trakt", title: "Trakt TV", subtitle: "Trending & upcoming episodes", sfSymbol: "tv.and.mediabox", accentHex: "#ED1C24", widgetKind: .entertainmentTracker, serviceProvider: "trakt", zeroKeyFree: false, urlLabel: nil, keyLabel: "Trakt Client ID", userLabel: nil, extraLabel: nil),
        .init(id: "steam", title: "Steam", subtitle: "Recent playtime & library", sfSymbol: "gamecontroller.fill", accentHex: "#66C0F4", widgetKind: .gamingHub, serviceProvider: "steam", zeroKeyFree: false, urlLabel: nil, keyLabel: "Steam Web API Key", userLabel: "64-bit SteamID", extraLabel: nil),
        .init(id: "riot", title: "Riot Games", subtitle: "League / Valorant profile lookup", sfSymbol: "shield.fill", accentHex: "#EB0029", widgetKind: .gamingHub, serviceProvider: "riot", zeroKeyFree: false, urlLabel: nil, keyLabel: "Riot API Key", userLabel: "Riot ID (Name#Tag)", extraLabel: nil)
    ]

    private static let financeSportsSpecs: [ServiceCardSpec] = [
        .init(id: "yahoo_finance", title: "Yahoo Finance Stocks & ETFs", subtitle: "Live quotes + intraday sparklines (zero key)", sfSymbol: "chart.line.uptrend.xyaxis", accentHex: "#34D399", widgetKind: .marketsTicker, serviceProvider: "yahoo", zeroKeyFree: true, urlLabel: nil, keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "coingecko", title: "CoinGecko Crypto", subtitle: "BTC, ETH, SOL + 24h delta (zero key)", sfSymbol: "bitcoinsign.circle.fill", accentHex: "#F59E0B", widgetKind: .cryptoFX, serviceProvider: "coingecko", zeroKeyFree: true, urlLabel: nil, keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "ecb_fx", title: "ECB Currency Exchange Rates", subtitle: "EUR/USD/GBP/JPY/CHF live FX (zero key)", sfSymbol: "eurosign.circle.fill", accentHex: "#38BDF8", widgetKind: .cryptoFX, serviceProvider: "fx", zeroKeyFree: true, urlLabel: nil, keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "f1_jolpica", title: "Formula 1 Live Standings & Next GP", subtitle: "Driver championship & next race (zero key)", sfSymbol: "flag.checkered", accentHex: "#E10600", widgetKind: .sportsLive, serviceProvider: "f1", zeroKeyFree: true, urlLabel: nil, keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "espn_live", title: "ESPN Live Sports Scores", subtitle: "LaLiga, Premier League, NBA & NFL (zero key)", sfSymbol: "sportscourt.fill", accentHex: "#34D399", widgetKind: .sportsLive, serviceProvider: "espn_soccer", zeroKeyFree: true, urlLabel: nil, keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "reddit_hn", title: "Reddit & Hacker News", subtitle: "Hot subreddit posts & HN top stories (zero key)", sfSymbol: "flame.fill", accentHex: "#FF4500", widgetKind: .redditFeed, serviceProvider: "reddit", zeroKeyFree: true, urlLabel: nil, keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "finnhub", title: "Finnhub Markets", subtitle: "Real-time US stock quotes", sfSymbol: "chart.bar.fill", accentHex: "#34D399", widgetKind: .marketsTicker, serviceProvider: "finnhub", zeroKeyFree: false, urlLabel: nil, keyLabel: "Finnhub API Key", userLabel: nil, extraLabel: nil),
        .init(id: "alphavantage", title: "Alpha Vantage", subtitle: "Global equity & ETF quotes", sfSymbol: "chart.xyaxis.line", accentHex: "#60A5FA", widgetKind: .marketsTicker, serviceProvider: "alphavantage", zeroKeyFree: false, urlLabel: nil, keyLabel: "Alpha Vantage API Key", userLabel: nil, extraLabel: nil),
        .init(id: "ynab", title: "YNAB Budget", subtitle: "Live account balances & net worth", sfSymbol: "creditcard.fill", accentHex: "#34D399", widgetKind: .personalFinance, serviceProvider: "ynab", zeroKeyFree: false, urlLabel: nil, keyLabel: "Personal Access Token", userLabel: nil, extraLabel: "Optional Budget ID"),
        .init(id: "firefly", title: "Firefly III", subtitle: "Self-hosted asset accounts", sfSymbol: "banknote.fill", accentHex: "#10B981", widgetKind: .personalFinance, serviceProvider: "firefly", zeroKeyFree: false, urlLabel: "Firefly III URL", keyLabel: "Personal Access Token", userLabel: nil, extraLabel: nil)
    ]

    private static let healthHabitsSpecs: [ServiceCardSpec] = [
        .init(id: "duolingo", title: "Duolingo Daily Streak", subtitle: "Streak days & total XP (zero key!)", sfSymbol: "flame.fill", accentHex: "#58CC02", widgetKind: .habitsTracker, serviceProvider: "duolingo", zeroKeyFree: true, urlLabel: nil, keyLabel: nil, userLabel: "Duolingo Username", extraLabel: nil),
        .init(id: "pomodoro", title: "Built-In Pomodoro Timer", subtitle: "Focus/break sessions & chime (zero key)", sfSymbol: "timer", accentHex: "#F59E0B", widgetKind: .pomodoro, serviceProvider: "pomodoro", zeroKeyFree: true, urlLabel: nil, keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "strava", title: "Strava", subtitle: "Recent runs/rides & total km", sfSymbol: "figure.run", accentHex: "#FC4C02", widgetKind: .fitnessStats, serviceProvider: "strava", zeroKeyFree: false, urlLabel: nil, keyLabel: "Strava Access Token", userLabel: nil, extraLabel: nil),
        .init(id: "oura", title: "Oura Ring", subtitle: "Daily Readiness & Sleep scores", sfSymbol: "moon.zzz.fill", accentHex: "#38BDF8", widgetKind: .fitnessStats, serviceProvider: "oura", zeroKeyFree: false, urlLabel: nil, keyLabel: "Personal Access Token", userLabel: nil, extraLabel: nil),
        .init(id: "fitbit", title: "Fitbit", subtitle: "Today's step count & calories", sfSymbol: "heart.fill", accentHex: "#00B0B9", widgetKind: .fitnessStats, serviceProvider: "fitbit", zeroKeyFree: false, urlLabel: nil, keyLabel: "Fitbit OAuth Token", userLabel: nil, extraLabel: nil),
        .init(id: "habitica", title: "Habitica", subtitle: "Daily habits completion tracker", sfSymbol: "shield.lefthalf.filled", accentHex: "#6133B4", widgetKind: .habitsTracker, serviceProvider: "habitica", zeroKeyFree: false, urlLabel: nil, keyLabel: "Habitica API Token", userLabel: "Habitica User ID", extraLabel: nil),
        .init(id: "wakatime", title: "WakaTime", subtitle: "Today's coding hours & languages", sfSymbol: "keyboard.fill", accentHex: "#38BDF8", widgetKind: .habitsTracker, serviceProvider: "wakatime", zeroKeyFree: false, urlLabel: nil, keyLabel: "WakaTime API Key", userLabel: nil, extraLabel: nil)
    ]

    private static let aiMakersCreatorsSpecs: [ServiceCardSpec] = [
        .init(id: "openrouter", title: "OpenRouter (+ Balance)", subtitle: "Multi-model AI chat + live credit balance", sfSymbol: "brain.head.profile", accentHex: "#A78BFA", widgetKind: .aiCloudChat, serviceProvider: "openrouter", zeroKeyFree: false, urlLabel: nil, keyLabel: "OpenRouter API Key", userLabel: nil, extraLabel: nil),
        .init(id: "openai", title: "OpenAI", subtitle: "GPT-4o / o3 quick chat widget", sfSymbol: "sparkles", accentHex: "#10A37F", widgetKind: .aiCloudChat, serviceProvider: "openai", zeroKeyFree: false, urlLabel: nil, keyLabel: "OpenAI API Key", userLabel: nil, extraLabel: nil),
        .init(id: "anthropic", title: "Anthropic Claude", subtitle: "Claude quick chat & Lock prompts", sfSymbol: "brain.head.profile", accentHex: "#D97757", widgetKind: .aiCloudChat, serviceProvider: "anthropic", zeroKeyFree: false, urlLabel: nil, keyLabel: "Anthropic API Key", userLabel: nil, extraLabel: nil),
        .init(id: "gemini", title: "Google Gemini", subtitle: "Gemini 2.5 Flash/Pro quick prompt box", sfSymbol: "sparkles", accentHex: "#4285F4", widgetKind: .aiCloudChat, serviceProvider: "gemini", zeroKeyFree: false, urlLabel: nil, keyLabel: "Gemini API Key", userLabel: nil, extraLabel: nil),
        .init(id: "lmstudio", title: "LM Studio (Local)", subtitle: "Local OpenAI-compatible inference", sfSymbol: "cpu.fill", accentHex: "#34D399", widgetKind: .aiCloudChat, serviceProvider: "lmstudio", zeroKeyFree: true, urlLabel: "http://127.0.0.1:1234", keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "comfyui", title: "ComfyUI Queue & VRAM", subtitle: "Live generation queue & GPU VRAM", sfSymbol: "wand.and.stars", accentHex: "#A855F7", widgetKind: .comfyUIQueue, serviceProvider: "comfyui", zeroKeyFree: true, urlLabel: "http://127.0.0.1:8188", keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "a1111", title: "Automatic1111", subtitle: "SD WebUI progress & ETA", sfSymbol: "wand.and.stars", accentHex: "#EC4899", widgetKind: .comfyUIQueue, serviceProvider: "a1111", zeroKeyFree: true, urlLabel: "http://127.0.0.1:7860", keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "klipper", title: "Klipper (Moonraker)", subtitle: "Temps, print progress & Pause/Resume", sfSymbol: "printer.filled.and.paper", accentHex: "#34D399", widgetKind: .printer3D, serviceProvider: "klipper", zeroKeyFree: false, urlLabel: "http://<printer-ip>:7125", keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "octoprint", title: "OctoPrint", subtitle: "Job progress & printer status", sfSymbol: "printer.filled.and.paper", accentHex: "#22C55E", widgetKind: .printer3D, serviceProvider: "octoprint", zeroKeyFree: false, urlLabel: "http://octopi.local", keyLabel: "OctoPrint API Key", userLabel: nil, extraLabel: nil),
        .init(id: "prusaconnect", title: "PrusaLink / Prusa Connect", subtitle: "Nozzle/bed temps & print progress", sfSymbol: "printer.filled.and.paper", accentHex: "#FA6831", widgetKind: .printer3D, serviceProvider: "prusaconnect", zeroKeyFree: false, urlLabel: "http://<prusa-ip>", keyLabel: "PrusaLink API Key", userLabel: nil, extraLabel: nil),
        .init(id: "esphome", title: "ESPHome Device", subtitle: "Direct local sensor JSON endpoint", sfSymbol: "cpu", accentHex: "#38BDF8", widgetKind: .printer3D, serviceProvider: "esphome", zeroKeyFree: false, urlLabel: "http://<esp-ip>", keyLabel: nil, userLabel: nil, extraLabel: "Sensor Path (e.g. sensor/temp)"),
        .init(id: "stripe", title: "Stripe Revenue", subtitle: "Available & pending balance live", sfSymbol: "dollarsign.circle.fill", accentHex: "#635BFF", widgetKind: .creatorMetrics, serviceProvider: "stripe", zeroKeyFree: false, urlLabel: nil, keyLabel: "Restricted Read-Only Key", userLabel: nil, extraLabel: nil),
        .init(id: "youtube", title: "YouTube Studio", subtitle: "Live subscriber & total view counters", sfSymbol: "play.rectangle.fill", accentHex: "#FF0000", widgetKind: .creatorMetrics, serviceProvider: "youtube_studio", zeroKeyFree: false, urlLabel: nil, keyLabel: "YouTube Data API Key", userLabel: nil, extraLabel: "Channel ID (UC…)"),
        .init(id: "gumroad", title: "Gumroad", subtitle: "Recent sales revenue", sfSymbol: "bag.fill", accentHex: "#FF90E8", widgetKind: .creatorMetrics, serviceProvider: "gumroad", zeroKeyFree: false, urlLabel: nil, keyLabel: "Gumroad Access Token", userLabel: nil, extraLabel: nil),
        .init(id: "patreon", title: "Patreon", subtitle: "Active patron count", sfSymbol: "heart.circle.fill", accentHex: "#FF424D", widgetKind: .creatorMetrics, serviceProvider: "patreon", zeroKeyFree: false, urlLabel: nil, keyLabel: "Creator Access Token", userLabel: nil, extraLabel: nil),
        .init(id: "shopify", title: "Shopify", subtitle: "Recent store orders & revenue", sfSymbol: "cart.fill", accentHex: "#96BF48", widgetKind: .creatorMetrics, serviceProvider: "shopify", zeroKeyFree: false, urlLabel: "https://store.myshopify.com", keyLabel: "Admin Access Token", userLabel: nil, extraLabel: nil)
    ]

    private static let devSelfHostedSpecs: [ServiceCardSpec] = [
        .init(id: "docker", title: "Local Docker Containers", subtitle: "Live container list + Start/Stop (zero key)", sfSymbol: "shippingbox.circle.fill", accentHex: "#2496ED", widgetKind: .dockerMonitor, serviceProvider: "docker", zeroKeyFree: true, urlLabel: nil, keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "github", title: "GitHub", subtitle: "Unread notifications or public repo PRs", sfSymbol: "chevron.left.forwardslash.chevron.right", accentHex: "#A78BFA", widgetKind: .devWorkflow, serviceProvider: "github", zeroKeyFree: false, urlLabel: nil, keyLabel: "GitHub Personal Access Token", userLabel: nil, extraLabel: nil),
        .init(id: "gitlab", title: "GitLab", subtitle: "Assigned Merge Requests", sfSymbol: "chevron.left.forwardslash.chevron.right", accentHex: "#FC6D26", widgetKind: .devWorkflow, serviceProvider: "gitlab", zeroKeyFree: false, urlLabel: "https://gitlab.com", keyLabel: "Private Access Token", userLabel: nil, extraLabel: nil),
        .init(id: "linear", title: "Linear", subtitle: "Assigned active issues via GraphQL", sfSymbol: "checklist", accentHex: "#5E6AD2", widgetKind: .devWorkflow, serviceProvider: "linear", zeroKeyFree: false, urlLabel: nil, keyLabel: "Linear API Key", userLabel: nil, extraLabel: nil),
        .init(id: "jira", title: "Jira", subtitle: "Unresolved assigned issues", sfSymbol: "list.bullet.rectangle", accentHex: "#0052CC", widgetKind: .devWorkflow, serviceProvider: "jira", zeroKeyFree: false, urlLabel: "https://org.atlassian.net", keyLabel: "Jira API Token", userLabel: "Atlassian Email", extraLabel: nil),
        .init(id: "vercel", title: "Vercel", subtitle: "Latest deployment states", sfSymbol: "triangle.fill", accentHex: "#FFFFFF", widgetKind: .devWorkflow, serviceProvider: "vercel", zeroKeyFree: false, urlLabel: nil, keyLabel: "Vercel Bearer Token", userLabel: nil, extraLabel: nil),
        .init(id: "cloudflare", title: "Cloudflare", subtitle: "Active DNS zones status", sfSymbol: "cloud.fill", accentHex: "#F38020", widgetKind: .devWorkflow, serviceProvider: "cloudflare", zeroKeyFree: false, urlLabel: nil, keyLabel: "Cloudflare API Token", userLabel: nil, extraLabel: nil),
        .init(id: "sentry", title: "Sentry", subtitle: "Unresolved error count", sfSymbol: "exclamationmark.triangle.fill", accentHex: "#F87171", widgetKind: .devWorkflow, serviceProvider: "sentry", zeroKeyFree: false, urlLabel: nil, keyLabel: "Sentry Auth Token", userLabel: nil, extraLabel: "org-slug/project-slug"),
        .init(id: "glances", title: "Glances", subtitle: "Remote server CPU, RAM & Swap", sfSymbol: "server.rack", accentHex: "#38BDF8", widgetKind: .serverMonitor, serviceProvider: "glances", zeroKeyFree: true, urlLabel: "http://<host>:61208", keyLabel: nil, userLabel: nil, extraLabel: nil),
        .init(id: "proxmox", title: "Proxmox VE", subtitle: "Nodes & running VMs/LXCs", sfSymbol: "server.rack", accentHex: "#E57000", widgetKind: .serverMonitor, serviceProvider: "proxmox", zeroKeyFree: false, urlLabel: "https://<ip>:8006", keyLabel: "PVEAPIToken (user@pam!id=secret)", userLabel: nil, extraLabel: nil),
        .init(id: "portainer", title: "Portainer", subtitle: "Remote Docker environments", sfSymbol: "shippingbox.fill", accentHex: "#13BEF9", widgetKind: .serverMonitor, serviceProvider: "portainer", zeroKeyFree: false, urlLabel: "http://<ip>:9000", keyLabel: "X-API-Key", userLabel: nil, extraLabel: "Endpoint ID (default 1)"),
        .init(id: "uptime_kuma", title: "Uptime Kuma", subtitle: "Public status page monitor health", sfSymbol: "checkmark.shield.fill", accentHex: "#34D399", widgetKind: .serverMonitor, serviceProvider: "uptime_kuma", zeroKeyFree: false, urlLabel: "http://<ip>:3001", keyLabel: nil, userLabel: nil, extraLabel: "Status Page Slug"),
        .init(id: "uptimerobot", title: "UptimeRobot", subtitle: "Cloud monitor up/down list", sfSymbol: "waveform.path.ecg", accentHex: "#34D399", widgetKind: .serverMonitor, serviceProvider: "uptimerobot", zeroKeyFree: false, urlLabel: nil, keyLabel: "Read-Only API Key", userLabel: nil, extraLabel: nil),
        .init(id: "synology", title: "TrueNAS / NAS", subtitle: "Storage pool online health", sfSymbol: "externaldrive.connected.to.line.below.fill", accentHex: "#38BDF8", widgetKind: .serverMonitor, serviceProvider: "synology", zeroKeyFree: false, urlLabel: "http://<nas-ip>", keyLabel: "API Key", userLabel: nil, extraLabel: nil),
        .init(id: "pihole", title: "Pi-hole", subtitle: "Blocked ads % & DNS query count", sfSymbol: "shield.lefthalf.filled", accentHex: "#96060C", widgetKind: .dnsAdblock, serviceProvider: "pihole", zeroKeyFree: false, urlLabel: "http://pi.hole", keyLabel: "API Token (optional)", userLabel: nil, extraLabel: nil),
        .init(id: "adguard", title: "AdGuard Home", subtitle: "DNS blocking stats & queries", sfSymbol: "shield.lefthalf.filled", accentHex: "#68BC71", widgetKind: .dnsAdblock, serviceProvider: "adguard", zeroKeyFree: false, urlLabel: "http://<ip>:3000", keyLabel: "Password", userLabel: "Username", extraLabel: nil),
        .init(id: "sonarr", title: "Sonarr", subtitle: "TV download queue & calendar", sfSymbol: "arrow.down.circle.fill", accentHex: "#38BDF8", widgetKind: .arrDownloads, serviceProvider: "sonarr", zeroKeyFree: false, urlLabel: "http://<ip>:8989", keyLabel: "Sonarr API Key", userLabel: nil, extraLabel: nil),
        .init(id: "radarr", title: "Radarr", subtitle: "Movie download queue", sfSymbol: "arrow.down.circle.fill", accentHex: "#FBBF24", widgetKind: .arrDownloads, serviceProvider: "radarr", zeroKeyFree: false, urlLabel: "http://<ip>:7878", keyLabel: "Radarr API Key", userLabel: nil, extraLabel: nil),
        .init(id: "lidarr", title: "Lidarr", subtitle: "Music download queue", sfSymbol: "arrow.down.circle.fill", accentHex: "#34D399", widgetKind: .arrDownloads, serviceProvider: "lidarr", zeroKeyFree: false, urlLabel: "http://<ip>:8686", keyLabel: "Lidarr API Key", userLabel: nil, extraLabel: nil),
        .init(id: "qbittorrent", title: "qBittorrent", subtitle: "Live download/upload MB/s", sfSymbol: "arrow.down.circle.fill", accentHex: "#34D399", widgetKind: .arrDownloads, serviceProvider: "qbittorrent", zeroKeyFree: false, urlLabel: "http://<ip>:8080", keyLabel: nil, userLabel: nil, extraLabel: nil)
    ]
}
