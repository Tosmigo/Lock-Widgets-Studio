import AppKit
import SwiftUI

/// Interactive 5-Step Setup Assistant floating over your live desktop:
/// 1. Screen & Responsive Layout
/// 2. Starter Packs & Widgets
/// 3. Frosted Glass, Opacity & Colors (updates real widgets live!)
/// 4. Quick Connect Integrations (dynamically tailored to chosen widgets!)
/// 5. Lock Screen (SkyLight 400) Preview & Finish
struct SetupAssistantView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var screenClearManager: ScreenClearManager
    @ObservedObject var spotifyWebAuth: SpotifyWebAPIAuth
    @ObservedObject var ollamaProvider: OllamaProvider
    let isFirstRun: Bool
    let onFinishLive: () -> Void
    let onFinishEnterStudio: () -> Void
    let onCancel: () -> Void

    @State private var step: Int = 0
    @State private var didInitializeSession: Bool = false

    // Snapshot for safe cancel if user re-runs Setup Assistant later
    @State private var snapshotProfiles: [LayoutProfile] = []
    @State private var snapshotActiveID: UUID = UUID()
    @State private var createNewProfileOnRerun: Bool = true
    @State private var wizardProfileID: UUID? = nil

    // Step 1: Displays & Layout
    @State private var selectedDisplayNames: Set<String> = []
    @State private var selectedLayoutStyle: SetupLayoutStyle = .bottomCorners
    @State private var selectedVisibility: WidgetVisibility = .both

    // Step 2: Starter Packs & Widgets
    @State private var selectedPackIDs: Set<String> = ["everyday"]
    @State private var selectedKinds: [WidgetKind] = SetupStarterPack.allPacks[0].widgets
    @State private var widgetSearch: String = ""

    // Step 3: Visual Style (mirrors active profile globalTheme live!)
    @State private var selectedPresetID: String = "adaptive-glass"

    // Step 4: Quick Connect Helpers
    @State private var weatherCityQuery: String = ""
    @State private var weatherCityResults: [GeocodedCity] = []
    @State private var chosenCity: String = "Madrid"
    @State private var chosenLat: Double = 40.4168
    @State private var chosenLon: Double = -3.7038
    @State private var chosenTempUnit: String = "C"

    @State private var bambuPassword: String = ""
    @State private var bambu2FACode: String = ""
    @State private var bambuNeeds2FA: Bool = false
    @State private var bambuStatus: String? = nil
    @State private var isBambuBusy: Bool = false

    @State private var ollamaNewURL: String = ""
    @State private var ollamaStatus: String? = nil
    @State private var integrationTestMsg: [String: (ok: Bool, text: String)] = [:]

    private let stepTitles = ["Screen", "Widgets", "Look & Colors", "Connect", "Finish"]

    private var appLogoImage: NSImage? {
        if let url = Bundle.main.url(forResource: "Logo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSApp.applicationIconImage
    }

    private var hasExistingCustomWidgets: Bool {
        !isFirstRun && !snapshotProfiles.flatMap(\.widgets).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.25)
            stepIndicatorBar
            Divider().opacity(0.18)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    switch step {
                    case 0: step1ScreenAndLayout
                    case 1: step2WidgetsAndPacks
                    case 2: step3LookAndColors
                    case 3: step4QuickConnectIntegrations
                    default: step5PreviewAndFinish
                    }
                }
                .padding(20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().opacity(0.25)
            footerBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            ZStack {
                FrostedBackdropView(material: .hudWindow, blendingMode: .behindWindow, alpha: 0.94)
                Color.black.opacity(0.56)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
        .onAppear { initializeWizardSessionIfNeeded() }
    }

    // MARK: - Header & Step Bar

    private var headerBar: some View {
        HStack(spacing: 10) {
            if let logo = appLogoImage {
                Image(nsImage: logo)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Lock Widgets Studio Setup")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("Widgets update live behind this window as you customize")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.60))
            }
            Spacer()

            Button {
                screenClearManager.setCleared(!screenClearManager.isScreenCleared, keepStudioInFrontOnRestore: true)
            } label: {
                Label(screenClearManager.isScreenCleared ? "Restore Apps" : "Clear Screen", systemImage: screenClearManager.isScreenCleared ? "eye.fill" : "sparkles.rectangle.stack")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(screenClearManager.isScreenCleared ? .black : .white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(screenClearManager.isScreenCleared ? Color.cyan : Color.white.opacity(0.14))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Temporarily hide open apps so you can see your widgets directly on your wallpaper")

            Button {
                cancelAndRollback()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.60))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .padding(.top, 10)
    }

    private var stepIndicatorBar: some View {
        HStack(spacing: 6) {
            ForEach(Array(stepTitles.enumerated()), id: \.offset) { idx, title in
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { step = idx }
                } label: {
                    HStack(spacing: 5) {
                        Text("\(idx + 1)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(idx == step ? .black : (idx < step ? .cyan : .white.opacity(0.65)))
                            .frame(width: 18, height: 18)
                            .background(idx == step ? Color.cyan : (idx < step ? Color.cyan.opacity(0.22) : Color.white.opacity(0.10)))
                            .clipShape(Circle())

                        Text(title)
                            .font(.system(size: 11, weight: idx == step ? .bold : .medium, design: .rounded))
                            .foregroundStyle(idx == step ? .white : .white.opacity(0.62))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(idx == step ? Color.white.opacity(0.10) : Color.clear)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                if idx < stepTitles.count - 1 {
                    Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
    }

    // MARK: - Step 1: Screen & Responsive Layout

    private var step1ScreenAndLayout: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Choose Your Screen & Layout")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text("Every layout scales automatically to your Mac's real resolution—whether a 13\" MacBook, 4K monitor, or ultrawide.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.68))
            }

            if hasExistingCustomWidgets {
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.stack.badge.plus").foregroundStyle(.cyan)
                    Picker("Apply setup to:", selection: $createNewProfileOnRerun) {
                        Text("Create a New Profile (keeps your existing layout safe)").tag(true)
                        Text("Replace Current Profile's Widgets").tag(false)
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .onChange(of: createNewProfileOnRerun) { _ in
                        switchProfileTargetMode()
                    }
                }
                .padding(10)
                .background(Color.cyan.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.cyan.opacity(0.30), lineWidth: 1))
            }

            sectionHeading("Target Display(s)")
            VStack(spacing: 7) {
                ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { _, scr in
                    let isOn = selectedDisplayNames.contains(scr.localizedName)
                    Button {
                        if isOn && selectedDisplayNames.count > 1 {
                            selectedDisplayNames.remove(scr.localizedName)
                        } else {
                            selectedDisplayNames.insert(scr.localizedName)
                        }
                        rebuildLiveWidgets()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isOn ? .cyan : .white.opacity(0.45))
                                .font(.system(size: 15))
                            Image(systemName: "display")
                                .foregroundStyle(.white.opacity(0.85))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(scr.localizedName)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text("\(Int(scr.frame.width)) × \(Int(scr.frame.height)) • \(Int(scr.backingScaleFactor))x")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.white.opacity(0.58))
                            }
                            Spacer()
                            if scr == NSScreen.main {
                                Text("MAIN")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.cyan).clipShape(Capsule())
                            }
                        }
                        .padding(10)
                        .background(isOn ? Color.cyan.opacity(0.14) : Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isOn ? Color.cyan.opacity(0.55) : Color.white.opacity(0.12), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            sectionHeading("Responsive Layout Arrangement")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(SetupLayoutStyle.allCases) { layout in
                    let active = (selectedLayoutStyle == layout)
                    Button {
                        selectedLayoutStyle = layout
                        rebuildLiveWidgets()
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: layout.sfSymbol)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(active ? .cyan : .white.opacity(0.75))
                                Spacer()
                                if active {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.cyan).font(.system(size: 13))
                                }
                            }
                            Text(layout.title)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                            Text(layout.subtitle)
                                .font(.system(size: 9.8))
                                .foregroundStyle(.white.opacity(0.62))
                                .lineLimit(2)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                        .background(active ? Color.cyan.opacity(0.16) : Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(active ? Color.cyan : Color.white.opacity(0.12), lineWidth: active ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            sectionHeading("Where Should Widgets Appear?")
            Picker("Visibility", selection: $selectedVisibility) {
                ForEach(WidgetVisibility.allCases) { vis in
                    Text(vis.label).tag(vis)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: selectedVisibility) { _ in
                store.config.showOnDesktopWhenUnlocked = (selectedVisibility != .lockScreenOnly)
                rebuildLiveWidgets()
            }
        }
    }

    // MARK: - Step 2: Starter Packs & Individual Widgets

    private var step2WidgetsAndPacks: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pick Your Starter Pack & Widgets")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                    Text("Choose one or more starter bundles, then toggle any individual widget below.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.68))
                }
                Spacer()
                Text("\(selectedKinds.count) selected")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Color.cyan).clipShape(Capsule())
            }

            sectionHeading("Starter Packs")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(SetupStarterPack.allPacks) { pack in
                    let active = selectedPackIDs.contains(pack.id)
                    let col = Color(hex: pack.accentHex)
                    Button {
                        togglePack(pack)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: pack.sfSymbol)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(col)
                                .frame(width: 32, height: 32)
                                .background(col.opacity(0.16))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pack.name).font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                                Text(pack.tagline).font(.system(size: 9.8)).foregroundStyle(.white.opacity(0.65)).lineLimit(2)
                            }
                            Spacer(minLength: 2)
                            Image(systemName: active ? "checkmark.circle.fill" : "plus.circle")
                                .foregroundStyle(active ? col : .white.opacity(0.4))
                        }
                        .padding(9)
                        .background(active ? col.opacity(0.14) : Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 11))
                        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(active ? col.opacity(0.7) : Color.white.opacity(0.12), lineWidth: active ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                sectionHeading("Customize Individual Widgets (\(WidgetKind.allCases.count) Available)")
                Spacer()
                if !selectedKinds.isEmpty {
                    Button("Clear All") {
                        selectedPackIDs.removeAll()
                        selectedKinds.removeAll()
                        rebuildLiveWidgets()
                    }
                    .font(.system(size: 10.5))
                    .buttonStyle(.link)
                }
            }

            TextField("Search any widget (Spotify, Bambu, Hue, F1, Minecraft, Stocks, Webhook…)", text: $widgetSearch)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5))

            let filtered = WidgetKind.allCases.filter { kind in
                let q = widgetSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if q.isEmpty { return true }
                return kind.displayName.lowercased().contains(q)
                    || kind.subtitle.lowercased().contains(q)
                    || kind.category.rawValue.lowercased().contains(q)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(filtered) { kind in
                    let isSelected = selectedKinds.contains(kind)
                    Button {
                        if isSelected {
                            selectedKinds.removeAll { $0 == kind }
                        } else {
                            selectedKinds.append(kind)
                        }
                        if selectedLayoutStyle == .blank && !selectedKinds.isEmpty {
                            selectedLayoutStyle = .bottomCorners
                        }
                        rebuildLiveWidgets()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: kind.sfSymbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(isSelected ? .black : .cyan)
                                .frame(width: 16)
                            Text(kind.displayName)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(isSelected ? .black : .white.opacity(0.88))
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            if isSelected {
                                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.black)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(isSelected ? Color.cyan : Color.white.opacity(0.07))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isSelected ? Color.cyan : Color.white.opacity(0.10), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Step 3: Frosted Glass, Opacity & Colors (Live on Your Screen!)

    private var step3LookAndColors: some View {
        let theme = store.config.activeProfile.globalTheme

        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Personalize Frosted Glass, Opacity & Colors")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text("Move sliders or pick a theme preset and watch your live widgets restyle in real time behind this window.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.68))
            }

            sectionHeading("One-Click Theme Presets")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(ThemePreset.allPresets) { preset in
                    let active = (selectedPresetID == preset.id)
                    Button {
                        selectedPresetID = preset.id
                        store.applyGlobalThemePreset(preset)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 4) {
                                Circle().fill(Color(hex: preset.style.primaryColorHex)).frame(width: 9, height: 9)
                                Circle().fill(Color(hex: preset.style.accentColorHex)).frame(width: 9, height: 9)
                                Spacer()
                                if preset.style.colorSource == .spotifySong {
                                    Image(systemName: "music.note").font(.system(size: 9.5)).foregroundStyle(.green)
                                }
                                if active {
                                    Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(.cyan)
                                }
                            }
                            Text(preset.name).font(.system(size: 11.5, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                            Text(preset.description).font(.system(size: 9.3)).foregroundStyle(.white.opacity(0.60)).lineLimit(2)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                        .background(active ? Color.cyan.opacity(0.15) : Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(active ? Color.cyan : Color.white.opacity(0.12), lineWidth: active ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            // Live Fine-Tune Controls
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Dynamic Color Source").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                        Picker("", selection: themeBinding(\.colorSource)) {
                            ForEach(AdaptiveColorSource.allCases) { src in Text(src.label).tag(src) }
                        }
                        .labelsHidden()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Background Style").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                        Picker("", selection: themeBinding(\.backgroundMode)) {
                            ForEach(BackgroundMode.allCases) { m in Text(m.label).tag(m) }
                        }
                        .labelsHidden()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Frosted Glass Blur").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                        Picker("", selection: themeBinding(\.material)) {
                            ForEach(GlassMaterialChoice.allCases) { m in Text(m.label).tag(m) }
                        }
                        .labelsHidden()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Font Style").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                        Picker("", selection: themeBinding(\.fontStyle)) {
                            ForEach(FontStyleChoice.allCases) { f in Text(f.label).tag(f) }
                        }
                        .labelsHidden()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 14) {
                    liveSlider("Glass Opacity (\(Int(theme.backgroundOpacity * 100))%)", value: themeBinding(\.backgroundOpacity), range: 0.0...1.0)
                    liveSlider("Color Tint (\(Int(theme.tintStrength * 100))%)", value: themeBinding(\.tintStrength), range: 0.0...0.75)
                }

                HStack(spacing: 14) {
                    liveSlider("Corner Radius (\(Int(theme.cornerRadius))px)", value: themeBinding(\.cornerRadius), range: 0...36)
                    liveSlider("Border Visibility (\(Int(theme.borderOpacity * 100))%)", value: themeBinding(\.borderOpacity), range: 0.0...1.0)
                }

                sectionHeading("Custom Colors")
                HStack(spacing: 10) {
                    colorPickerTile("Primary", hex: themeBinding(\.primaryColorHex))
                    colorPickerTile("Secondary", hex: themeBinding(\.secondaryColorHex))
                    colorPickerTile("Accent", hex: themeBinding(\.accentColorHex))
                    colorPickerTile("Text", hex: themeBinding(\.textColorHex))
                    colorPickerTile("Border", hex: themeBinding(\.borderColorHex))
                }

                HStack(spacing: 16) {
                    Toggle("Breathing Active Glow", isOn: themeBinding(\.breathingGlowWhenActive))
                        .font(.system(size: 11.5))
                    Toggle("Desktop Hover Auto-Dim", isOn: themeBinding(\.hoverAutoDimEnabled))
                        .font(.system(size: 11.5))
                }
            }
            .padding(12)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        }
    }

    // MARK: - Step 4: Quick Connect Integrations (Dynamic Based on Selected Widgets!)

    private var step4QuickConnectIntegrations: some View {
        let kindsSet = Set(selectedKinds)
        let hasWeather = kindsSet.contains(.weather) || kindsSet.contains(.airQuality)
        let hasSpotify = kindsSet.contains(.spotify)
        let hasNotion = kindsSet.contains(.notionCalendar)
        let hasAppleCal = kindsSet.contains(.appleCalendar) || kindsSet.contains(.appleReminders)
        let hasICal = kindsSet.contains(.icalCalendar)
        let hasBambu = kindsSet.contains(.bambuLab)
        let hasOllama = kindsSet.contains(.ollamaChat)
        let hasHA = kindsSet.contains(.homeAssistant)
        let hasDev = kindsSet.contains(.devWorkflow)
        let hasTasks = kindsSet.contains(.taskIntegration)
        let hasMarkets = kindsSet.contains(.marketsTicker) || kindsSet.contains(.cryptoFX)
        let hasGaming = kindsSet.contains(.gamingHub)
        let hasHabits = kindsSet.contains(.habitsTracker)

        let anySetupCard = hasWeather || hasSpotify || hasNotion || hasAppleCal || hasICal || hasBambu || hasOllama || hasHA || hasDev || hasTasks || hasMarkets || hasGaming || hasHabits

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Connect Your Selected Integrations (Optional)")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text("Configure what you want right here—or click **Next** to skip and set up any integration later in Control Center.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.68))
            }

            if !anySetupCard {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 26)).foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Everything Works Out of the Box!")
                            .font(.system(size: 14, weight: .bold))
                        Text("All of your selected widgets work immediately with zero API keys required. You can connect any of 50+ optional integrations anytime from Control Center.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.72))
                    }
                }
                .padding(14)
                .background(Color.green.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.green.opacity(0.35), lineWidth: 1))
            }

            if hasWeather {
                setupCard(title: "Weather & Air Quality City", symbol: "cloud.sun.fill", color: .cyan) {
                    HStack(spacing: 8) {
                        TextField("Search your city (e.g. London, New York, Tokyo)…", text: $weatherCityQuery)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { searchWeatherCities() }
                        Button("Search") { searchWeatherCities() }.controlSize(.small)
                        Picker("", selection: $chosenTempUnit) {
                            Text("°C").tag("C")
                            Text("°F").tag("F")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 78)
                        .onChange(of: chosenTempUnit) { _ in applyCityToWeatherWidgets() }
                    }
                    Text("Current city: **\(chosenCity)** (\(chosenTempUnit == "C" ? "°C" : "°F"))")
                        .font(.caption).foregroundStyle(.white.opacity(0.75))
                    if !weatherCityResults.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(weatherCityResults.prefix(5)) { c in
                                Button(c.displayName) {
                                    chosenCity = c.name
                                    chosenLat = c.latitude
                                    chosenLon = c.longitude
                                    weatherCityResults = []
                                    weatherCityQuery = ""
                                    applyCityToWeatherWidgets()
                                }
                                .buttonStyle(.link)
                                .font(.system(size: 11.5))
                            }
                        }
                    }
                }
            }

            if hasAppleCal {
                setupCard(title: "Apple Calendar & Reminders (Native EventKit)", symbol: "calendar.badge.clock", color: .blue) {
                    HStack {
                        Text("Syncs all calendars & reminders already signed into macOS (iCloud, Google, Outlook).")
                            .font(.caption).foregroundStyle(.white.opacity(0.75))
                        Spacer()
                        Button("Authorize & Sync") {
                            Task {
                                await store.eventKitProvider.refreshCalendar()
                                await store.eventKitProvider.refreshReminders()
                            }
                        }.controlSize(.small)
                    }
                }
            }

            if hasNotion {
                setupCard(title: "Notion Calendar", symbol: "calendar", color: .purple) {
                    HStack(spacing: 8) {
                        SecureField("Notion API Token (ntn_… or secret_…)", text: Binding(
                            get: { store.config.notionToken },
                            set: { store.config.notionToken = $0; store.saveConfig() }
                        )).textFieldStyle(.roundedBorder)
                        Button(store.isDiscoveringDatabases ? "…" : "Discover DBs") {
                            Task { await store.discoverNotionDatabases() }
                        }.controlSize(.small)
                    }
                    if let msg = store.discoveryMessage {
                        Text(msg).font(.caption2).foregroundStyle(.cyan)
                    }
                }
            }

            if hasICal {
                setupCard(title: "iCal (.ics) Feed URL", symbol: "calendar.badge.plus", color: .cyan) {
                    TextField("https://calendar.google.com/calendar/ical/…/basic.ics", text: credentialBinding("ical", \.baseURL))
                        .textFieldStyle(.roundedBorder)
                }
            }

            if hasSpotify {
                setupCard(title: "Spotify+ (Optional Real Liked Songs Sync)", symbol: "music.note", color: .green) {
                    Text("Playback controls, seek slider, album art colors & synced lyrics already work automatically! Add a Spotify Client ID if you also want real Liked Songs sync.")
                        .font(.caption2).foregroundStyle(.white.opacity(0.68))
                    HStack(spacing: 8) {
                        TextField("Spotify Client ID (optional)", text: Binding(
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
                        .controlSize(.small)
                        .disabled(store.config.spotifyClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if store.isSpotifyWebAPIConnected {
                        Label("Connected to Spotify Web API", systemImage: "checkmark.circle.fill")
                            .font(.caption2).foregroundStyle(.green)
                    }
                }
            }

            if hasBambu {
                setupCard(title: "Bambu Lab 3D Printer", symbol: "cube.transparent.fill", color: .green) {
                    HStack(spacing: 8) {
                        TextField("Bambu Cloud Email", text: Binding(
                            get: { store.config.bambuCloudEmail },
                            set: { store.config.bambuCloudEmail = $0; store.saveConfig() }
                        )).textFieldStyle(.roundedBorder)
                        SecureField("Password", text: $bambuPassword).textFieldStyle(.roundedBorder)
                        Button(isBambuBusy ? "…" : "Sign In") { submitBambuLogin(withCode: false) }
                            .controlSize(.small)
                            .disabled(isBambuBusy || store.config.bambuCloudEmail.isEmpty || bambuPassword.isEmpty)
                    }
                    if bambuNeeds2FA {
                        HStack {
                            TextField("6-digit Email Verification Code", text: $bambu2FACode).textFieldStyle(.roundedBorder)
                            Button("Verify") { submitBambuLogin(withCode: true) }.controlSize(.small)
                        }
                    }
                    if let st = bambuStatus { Text(st).font(.caption2).foregroundStyle(.cyan) }
                }
            }

            if hasOllama {
                setupCard(title: "Ollama Local / LAN AI Host", symbol: "sparkles", color: .purple) {
                    HStack(spacing: 8) {
                        TextField("Add IP (default http://127.0.0.1:11434 works automatically)", text: $ollamaNewURL)
                            .textFieldStyle(.roundedBorder)
                        Button("Add & Test") {
                            let raw = ollamaNewURL.trimmingCharacters(in: .whitespacesAndNewlines)
                            let host = raw.isEmpty
                                ? (store.config.ollamaHosts.first ?? OllamaHostConfig(name: "Local Mac", baseURL: "http://127.0.0.1:11434"))
                                : OllamaHostConfig(name: raw, baseURL: OllamaProvider.normalizedBaseURL(raw))
                            if !raw.isEmpty {
                                store.config.ollamaHosts.append(host)
                                store.saveConfig()
                                ollamaNewURL = ""
                            }
                            Task {
                                await store.ollamaProvider.refreshHost(host)
                                let st = store.ollamaProvider.hostStates[host.id]
                                ollamaStatus = st?.isOnline == true ? "Connected (\(st!.availableModels.count) models)" : (st?.lastError ?? "Offline")
                            }
                        }.controlSize(.small)
                    }
                    if let st = ollamaStatus { Text(st).font(.caption2).foregroundStyle(.cyan) }
                }
            }

            if hasHA {
                setupCard(title: "Home Assistant", symbol: "house.fill", color: .cyan) {
                    HStack(spacing: 8) {
                        TextField("http://homeassistant.local:8123", text: credentialBinding("homeAssistant", \.baseURL)).textFieldStyle(.roundedBorder)
                        SecureField("Long-Lived Token", text: credentialBinding("homeAssistant", \.apiKey)).textFieldStyle(.roundedBorder)
                        testButton(id: "homeAssistant", kind: .homeAssistant, provider: "homeAssistant")
                    }
                    testMessageView("homeAssistant")
                }
            }

            if hasDev {
                setupCard(title: "GitHub / Dev Workflows", symbol: "chevron.left.forwardslash.chevron.right", color: .purple) {
                    HStack(spacing: 8) {
                        SecureField("GitHub Personal Access Token (optional for public repos)", text: credentialBinding("github", \.apiKey)).textFieldStyle(.roundedBorder)
                        testButton(id: "github", kind: .devWorkflow, provider: "github")
                    }
                    testMessageView("github")
                }
            }

            if hasTasks {
                setupCard(title: "Todoist Tasks", symbol: "checkmark.circle.fill", color: .red) {
                    HStack(spacing: 8) {
                        SecureField("Todoist API Token", text: credentialBinding("todoist", \.apiKey)).textFieldStyle(.roundedBorder)
                        testButton(id: "todoist", kind: .taskIntegration, provider: "todoist")
                    }
                    testMessageView("todoist")
                }
            }

            if hasMarkets {
                setupCard(title: "Stocks & Crypto (Zero API Key!)", symbol: "chart.line.uptrend.xyaxis", color: .green) {
                    Text("Yahoo Finance (`AAPL, NVDA, MSFT, SPY`) and CoinGecko (`bitcoin, ethereum, solana`) work immediately out of the box—customize symbols anytime in Studio Inspector.")
                        .font(.caption2).foregroundStyle(.white.opacity(0.75))
                }
            }

            if hasGaming {
                setupCard(title: "Minecraft Server / Steam", symbol: "gamecontroller.fill", color: .green) {
                    Text("Minecraft Java Server Ping works immediately with zero API key (default `mc.hypixel.net:25565`). Change server address anytime in Studio Inspector.")
                        .font(.caption2).foregroundStyle(.white.opacity(0.75))
                }
            }

            if hasHabits {
                setupCard(title: "Duolingo Streak (Zero API Key!)", symbol: "flame.fill", color: .green) {
                    HStack(spacing: 8) {
                        TextField("Your Duolingo Username", text: credentialBinding("duolingo", \.username)).textFieldStyle(.roundedBorder)
                        testButton(id: "duolingo", kind: .habitsTracker, provider: "duolingo")
                    }
                    testMessageView("duolingo")
                }
            }
        }
    }

    // MARK: - Step 5: Lock Screen Preview & Finish

    private var step5PreviewAndFinish: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Your Screen Is Ready!")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                Text("Preview how your widgets look on the macOS Lock Screen (SkyLight Level 400), then keep them live or jump straight into Studio Editor to fine-tune positions.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.70))
            }

            // Interactive SkyLight 400 Lock Screen Preview Card
            HStack(spacing: 12) {
                Image(systemName: "lock.desktopcomputer")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.cyan)
                    .frame(width: 44, height: 44)
                    .background(Color.cyan.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 11))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Preview Lock Screen Layer (SkyLight Level 400)")
                        .font(.system(size: 13, weight: .bold))
                    Text("SkyLight Space #\(SkyLightOperator.shared.spaceID) • Verified Level \(SkyLightOperator.shared.verifiedLevel) • Never blocks password input")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.62))
                }
                Spacer()
                Toggle("", isOn: $store.previewLockLayer)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            .padding(12)
            .background(Color.cyan.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.cyan.opacity(0.35), lineWidth: 1))

            // Quick Summary Pills
            HStack(spacing: 10) {
                summaryBox(label: "Displays", value: "\(selectedDisplayNames.count) selected", icon: "display")
                summaryBox(label: "Widgets", value: "\(store.config.activeProfile.widgets.count) live", icon: "square.grid.2x2.fill")
                summaryBox(label: "Layout", value: selectedLayoutStyle.title, icon: selectedLayoutStyle.sfSymbol)
                summaryBox(label: "Studio Key", value: "⌥⌘E", icon: "keyboard")
            }

            VStack(alignment: .leading, spacing: 6) {
                Label("Press **⌥⌘E** anytime to drag widgets across displays, resize any box, or customize per-widget Spotify Song Color.", systemImage: "slider.horizontal.below.square.filled.and.square")
                Label("Open **Menu Bar → Control Center** anytime to connect 50+ integrations or check for automatic updates.", systemImage: "gearshape.fill")
                Label("You can re-run this Setup Assistant anytime from the Menu Bar or Control Center.", systemImage: "wand.and.stars")
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.white.opacity(0.78))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    // MARK: - Footer Navigation Bar

    private var footerBar: some View {
        HStack(spacing: 10) {
            if step > 0 {
                Button("Back") {
                    withAnimation(.easeInOut(duration: 0.16)) { step -= 1 }
                }
                .controlSize(.large)
            } else {
                Button("Cancel") { cancelAndRollback() }
                    .controlSize(.large)
            }

            Spacer()

            if step == 3 {
                Button("Skip for Now") {
                    withAnimation(.easeInOut(duration: 0.16)) { step = 4 }
                }
                .controlSize(.large)
            }

            if step < 4 {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { step += 1 }
                } label: {
                    HStack(spacing: 5) {
                        Text("Continue")
                        Image(systemName: "arrow.right")
                    }
                    .font(.system(size: 12.5, weight: .bold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Button("Fine-Tune in Studio (⌥⌘E)") {
                    commitAndFinish(enterStudio: true)
                }
                .controlSize(.large)

                Button("Finish & Keep Live") {
                    commitAndFinish(enterStudio: false)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    // MARK: - Live Wizard State Logic

    private func initializeWizardSessionIfNeeded() {
        guard !didInitializeSession else { return }
        didInitializeSession = true

        // Snapshot pre-wizard state so Cancel rolls back cleanly
        snapshotProfiles = store.config.profiles
        snapshotActiveID = store.config.activeProfileID

        // Pick default target display: prefer user's main screen (or LG if main)
        if let main = NSScreen.main ?? NSScreen.screens.first {
            selectedDisplayNames = [main.localizedName]
        }

        // If re-running when user already has custom widgets, default to creating a brand-new profile
        createNewProfileOnRerun = hasExistingCustomWidgets
        setupWizardProfile()
        rebuildLiveWidgets()
    }

    private func setupWizardProfile() {
        if createNewProfileOnRerun && hasExistingCustomWidgets {
            let name = "Custom Setup \(snapshotProfiles.count + 1)"
            let draft = LayoutProfile(name: name, globalTheme: BoxStyle(), widgets: [])
            store.config.profiles = snapshotProfiles + [draft]
            store.config.activeProfileID = draft.id
            wizardProfileID = draft.id
        } else {
            store.config.profiles = snapshotProfiles
            store.config.activeProfileID = snapshotActiveID
            wizardProfileID = snapshotActiveID
        }
    }

    private func switchProfileTargetMode() {
        setupWizardProfile()
        rebuildLiveWidgets()
    }

    private func togglePack(_ pack: SetupStarterPack) {
        if selectedPackIDs.contains(pack.id) {
            selectedPackIDs.remove(pack.id)
        } else {
            selectedPackIDs.insert(pack.id)
        }
        // Rebuild selectedKinds cleanly from active packs
        var combined: [WidgetKind] = []
        for p in SetupStarterPack.allPacks where selectedPackIDs.contains(p.id) {
            for k in p.widgets where !combined.contains(k) {
                combined.append(k)
            }
        }
        selectedKinds = combined
        if selectedLayoutStyle == .blank && !combined.isEmpty {
            selectedLayoutStyle = .bottomCorners
        }
        rebuildLiveWidgets()
    }

    private func rebuildLiveWidgets() {
        let screens = NSScreen.screens
            .filter { selectedDisplayNames.contains($0.localizedName) }
            .map { StudioScreenDescriptor(name: $0.localizedName, frame: $0.frame) }
        let effectiveScreens = screens.isEmpty
            ? NSScreen.screens.prefix(1).map { StudioScreenDescriptor(name: $0.localizedName, frame: $0.frame) }
            : screens

        let generated = SetupLayoutEngine.generateWidgets(
            kinds: selectedKinds,
            layoutStyle: selectedLayoutStyle,
            screens: effectiveScreens,
            visibility: selectedVisibility,
            weatherCity: chosenCity,
            weatherLat: chosenLat,
            weatherLon: chosenLon,
            temperatureUnit: chosenTempUnit,
            defaultOllamaHostID: store.config.ollamaHosts.first?.id,
            defaultBambuSerial: store.config.bambuPrinters.first?.serial ?? ""
        )

        store.config.activeProfile.widgets = generated
        store.saveConfig(relayout: true, resyncBambu: true)
        Task {
            await store.refreshActiveIntegrationWidgets(force: false)
        }
    }

    private func applyCityToWeatherWidgets() {
        for i in store.config.activeProfile.widgets.indices {
            let k = store.config.activeProfile.widgets[i].kind
            if k == .weather || k == .airQuality {
                store.config.activeProfile.widgets[i].settings.weatherCity = chosenCity
                store.config.activeProfile.widgets[i].settings.weatherLatitude = chosenLat
                store.config.activeProfile.widgets[i].settings.weatherLongitude = chosenLon
                store.config.activeProfile.widgets[i].settings.temperatureUnit = chosenTempUnit
            }
        }
        store.saveConfig(relayout: false)
        Task {
            await store.refreshAllWeather()
            await store.refreshActiveIntegrationWidgets(force: true)
        }
    }

    private func searchWeatherCities() {
        let q = weatherCityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        Task {
            weatherCityResults = (try? await WeatherProvider.searchCities(query: q)) ?? []
        }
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
                let discovered = try await BambuCloudAuth.discoverPrinters(region: store.config.bambuCloudRegion, token: res.accessToken)
                store.config.bambuPrinters = discovered
                store.saveConfig(resyncBambu: true)
                bambuStatus = "Connected! Found \(discovered.count) printer(s)."
            } catch BambuCloudError.verificationCodeRequired(let msg) {
                bambuNeeds2FA = true; bambuStatus = msg
            } catch {
                bambuStatus = error.localizedDescription
            }
        }
    }

    private func commitAndFinish(enterStudio: Bool) {
        store.previewLockLayer = false
        store.config.hasCompletedOnboarding = true
        store.saveConfig(relayout: true, resyncBambu: true)
        store.refreshAll()
        screenClearManager.restoreApps(keepStudioInFront: enterStudio, shouldRevertActivationPolicy: !enterStudio)
        if enterStudio {
            onFinishEnterStudio()
        } else {
            onFinishLive()
        }
    }

    private func cancelAndRollback() {
        store.previewLockLayer = false
        store.config.profiles = snapshotProfiles
        store.config.activeProfileID = snapshotActiveID
        store.config.hasCompletedOnboarding = true
        store.saveConfig(relayout: true, resyncBambu: true)
        screenClearManager.restoreApps(keepStudioInFront: false, shouldRevertActivationPolicy: true)
        onCancel()
    }

    // MARK: - Compact UI Helpers

    private func sectionHeading(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(.white.opacity(0.55))
    }

    private func themeBinding<T>(_ keyPath: WritableKeyPath<BoxStyle, T>) -> Binding<T> {
        Binding(
            get: { store.config.activeProfile.globalTheme[keyPath: keyPath] },
            set: { newVal in
                store.config.activeProfile.globalTheme[keyPath: keyPath] = newVal
                store.saveConfig(relayout: false)
            }
        )
    }

    private func credentialBinding(_ id: String, _ keyPath: WritableKeyPath<IntegrationCredential, String>) -> Binding<String> {
        Binding(
            get: { store.config.credential(for: id)[keyPath: keyPath] },
            set: { val in
                var cred = store.config.credential(for: id)
                cred[keyPath: keyPath] = val
                store.config.setCredential(cred, for: id)
                store.saveConfig()
            }
        )
    }

    private func liveSlider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.86))
            Slider(value: value, in: range).controlSize(.small)
        }
        .frame(maxWidth: .infinity)
    }

    private func colorPickerTile(_ label: String, hex: Binding<String>) -> some View {
        VStack(spacing: 4) {
            ColorPicker("", selection: Binding(
                get: { Color(hex: hex.wrappedValue) },
                set: { hex.wrappedValue = $0.toHexString() }
            ), supportsOpacity: false)
            .labelsHidden()
            Text(label).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.72))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func setupCard<Content: View>(title: String, symbol: String, color: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(color)
                Text(title).font(.system(size: 12.5, weight: .bold))
            }
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func testButton(id: String, kind: WidgetKind, provider: String) -> some View {
        Button("Test") {
            Task {
                let res = await store.integrationHub.testConnection(kind: kind, serviceProvider: provider, config: store.config)
                integrationTestMsg[id] = (res.ok, res.message)
                await store.refreshActiveIntegrationWidgets(force: true)
            }
        }
        .controlSize(.small)
    }

    @ViewBuilder
    private func testMessageView(_ id: String) -> some View {
        if let res = integrationTestMsg[id] {
            Text(res.text)
                .font(.caption2)
                .foregroundStyle(res.ok ? .green : .orange)
        }
    }

    private func summaryBox(label: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10)).foregroundStyle(.cyan)
                Text(label.uppercased()).font(.system(size: 8.5, weight: .bold)).foregroundStyle(.white.opacity(0.55))
            }
            Text(value).font(.system(size: 12, weight: .bold)).foregroundStyle(.white).lineLimit(1)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
