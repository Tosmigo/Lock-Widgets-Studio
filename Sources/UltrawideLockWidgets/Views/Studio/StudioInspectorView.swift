import AppKit
import SwiftUI

/// Movable, resizable Per-Box Inspector hosted inside `StudioFloatingPanel`.
/// Drag freely onto ANY display so 100% of your canvas stays visible while editing:
/// - Per-widget **Spotify Song Color / Song Accent Only / Weather / Custom** color source
/// - Gradient angle, outer accent glow, breathing active glow, headerless mode, custom background image
/// - Lock-Screen Privacy Redaction, Desktop Hover Auto-Dim + Idle Opacity, per-widget Refresh Override
/// - Widget-specific controls for all 56 widget kinds & 5 Universal Connectors
struct StudioInspectorView: View {
    @ObservedObject var store: WidgetStore
    let onClose: () -> Void

    @State private var activeTab: Int = 0 // 0 = Layout, 1 = Style & Colors, 2 = Widget Options
    @State private var citySearchQuery: String = ""
    @State private var cityResults: [GeocodedCity] = []
    @State private var newQuickPrompt: String = ""
    @State private var newWorldLabel: String = ""
    @State private var newWorldTZ: String = "America/Los_Angeles"

    private var selectedWidget: WidgetInstance? {
        guard let id = store.selectedWidgetID else { return nil }
        return store.widget(for: id)
    }

    private var canvasSize: CGSize {
        if let w = selectedWidget,
           let matched = NSScreen.screens.first(where: {
               $0.localizedName.localizedCaseInsensitiveContains(w.displayName)
                   || w.displayName.localizedCaseInsensitiveContains($0.localizedName)
           }) {
            return matched.frame.size
        }
        return store.studioCanvasSize
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Drag Handle & Header
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.45))

                if let w = selectedWidget {
                    Image(systemName: w.kind.sfSymbol)
                        .foregroundStyle(.cyan)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(w.effectiveTitle)
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("Drag window to any monitor • \(w.kind.category.rawValue)")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Widget Inspector")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("Click any widget on canvas to customize")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }

                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 10)

            if let w = selectedWidget {
                Picker("", selection: $activeTab) {
                    Text("Layout").tag(0)
                    Text("Style & Colors").tag(1)
                    Text("Widget").tag(2)
                }
                .pickerStyle(.segmented)

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 11) {
                        switch activeTab {
                        case 0: layoutTab(w)
                        case 1: styleTab(w)
                        default: widgetOptionsTab(w)
                        }
                    }
                    .padding(.trailing, 4)
                    .padding(.bottom, 8)
                }
            } else {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "hand.tap.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(.cyan.opacity(0.7))
                    Text("No Widget Selected")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Click any widget on your canvas to adjust its position, Spotify Song Color sync, glass blur, privacy redaction, or live integration settings.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            ZStack {
                FrostedBackdropView(material: .hudWindow, blendingMode: .behindWindow, alpha: 0.94)
                Color.black.opacity(0.55)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
    }

    // MARK: - Tab 0: Layout, Privacy, Auto-Dim & Refresh Rate

    private func layoutTab(_ w: WidgetInstance) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Position & Size (px)")
            HStack(spacing: 8) {
                numField("X", value: w.x) { val in update(w.id) { $0.x = max(0, min(Double(canvasSize.width) - $0.width, val)) } }
                numField("Y", value: w.y) { val in update(w.id) { $0.y = max(0, min(Double(canvasSize.height) - $0.height, val)) } }
            }
            HStack(spacing: 8) {
                numField("W", value: w.width) { val in update(w.id) { $0.width = max(Double(w.kind.minimumSize.width), min(Double(canvasSize.width), val)) } }
                numField("H", value: w.height) { val in update(w.id) { $0.height = max(Double(w.kind.minimumSize.height), min(Double(canvasSize.height), val)) } }
            }

            sectionTitle("Quick Corner Snap")
            HStack(spacing: 5) {
                snapBtn("Bottom-L") { update(w.id) { $0.x = 28; $0.y = 28 } }
                snapBtn("Bottom-R") { update(w.id) { $0.x = Double(canvasSize.width) - $0.width - 28; $0.y = 28 } }
                snapBtn("Top-L") { update(w.id) { $0.x = 28; $0.y = Double(canvasSize.height) - $0.height - 28 } }
                snapBtn("Top-R") { update(w.id) { $0.x = Double(canvasSize.width) - $0.width - 28; $0.y = Double(canvasSize.height) - $0.height - 28 } }
                snapBtn("Center") { update(w.id) { $0.x = (Double(canvasSize.width) - $0.width) / 2; $0.y = (Double(canvasSize.height) - $0.height) / 2 } }
            }

            Divider()

            sectionTitle("Visibility, Privacy & Behavior")
            Picker("Show On", selection: Binding(
                get: { w.visibility },
                set: { v in update(w.id) { $0.visibility = v } }
            )) {
                ForEach(WidgetVisibility.allCases) { vis in
                    Text(vis.label).tag(vis)
                }
            }
            .font(.system(size: 11.5))

            if w.kind != .privacyMode {
                Toggle("Blur in Privacy Mode", isOn: Binding(
                    get: { w.style.blurInPrivacyMode },
                    set: { v in update(w.id) { $0.style.blurInPrivacyMode = v } }
                ))
                .font(.system(size: 11.5))

                Toggle("Always Redact / Blur on Lock Screen", isOn: Binding(
                    get: { w.style.redactOnLockScreen },
                    set: { v in update(w.id) { $0.style.redactOnLockScreen = v } }
                ))
                .font(.system(size: 11.5))
            }

            Toggle("Desktop Hover Auto-Dim (brightens on hover)", isOn: Binding(
                get: { w.style.hoverAutoDimEnabled },
                set: { v in update(w.id) { $0.style.hoverAutoDimEnabled = v } }
            ))
            .font(.system(size: 11.5))

            if w.style.hoverAutoDimEnabled {
                slider("Idle Opacity (\(Int(w.style.idleOpacity * 100))%)", value: Binding(
                    get: { w.style.idleOpacity },
                    set: { v in update(w.id) { $0.style.idleOpacity = v } }
                ), range: 0.15...0.95)
            }

            Toggle("Click-Through (passes mouse clicks through)", isOn: Binding(
                get: { w.clickThrough },
                set: { v in update(w.id) { $0.clickThrough = v } }
            ))
            .font(.system(size: 11.5))

            Toggle("Lock Position in Studio Mode", isOn: Binding(
                get: { w.isLockedPosition },
                set: { v in update(w.id) { $0.isLockedPosition = v } }
            ))
            .font(.system(size: 11.5))

            Picker("Assigned Display", selection: Binding(
                get: { w.displayName },
                set: { v in update(w.id) { $0.displayName = v } }
            )) {
                ForEach(NSScreen.screens, id: \.localizedName) { scr in
                    Text(scr.localizedName).tag(scr.localizedName)
                }
            }
            .font(.system(size: 11.5))

            Divider()

            sectionTitle("Refresh Rate Override")
            Picker("Refresh Interval", selection: Binding(
                get: { w.refreshIntervalOverrideSeconds ?? 0 },
                set: { v in update(w.id) { $0.refreshIntervalOverrideSeconds = (v == 0 ? nil : v) } }
            )) {
                Text("Default (Auto)").tag(0)
                Text("Every 10s").tag(10)
                Text("Every 30s").tag(30)
                Text("Every 1 min").tag(60)
                Text("Every 5 min").tag(300)
                Text("Every 15 min").tag(900)
            }
            .font(.system(size: 11.5))

            Divider()

            sectionTitle("Layer Order & Actions")
            HStack(spacing: 6) {
                Button("Bring Front") { store.bringToFront(w.id) }.controlSize(.small)
                Button("Send Back") { store.sendToBack(w.id) }.controlSize(.small)
                Button("Duplicate") { store.duplicateWidget(w.id) }.controlSize(.small)
                Spacer()
                Button(role: .destructive) { store.deleteWidget(w.id) } label: {
                    Image(systemName: "trash")
                }.controlSize(.small)
            }
        }
    }

    // MARK: - Tab 1: Style, Spotify Song Color, Glow & Texture

    private func styleTab(_ w: WidgetInstance) -> some View {
        let effective = ThemeEngine.resolvedStyle(for: w, globalTheme: store.config.activeProfile.globalTheme)

        return VStack(alignment: .leading, spacing: 10) {
            // Prominent Per-Widget Adaptive Color Source (ALWAYS editable per box!)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.green)
                    sectionTitle("Dynamic Color Source (Per Box)")
                }

                Picker("Color Source", selection: Binding(
                    get: { w.style.colorSource },
                    set: { src in update(w.id) { $0.style.colorSource = src } }
                )) {
                    ForEach(AdaptiveColorSource.allCases) { src in
                        Text(src.label).tag(src)
                    }
                }
                .font(.system(size: 11.5))

                Text("Pick **Spotify Song Color** to tint this entire widget with your currently playing track's album colors, or **Accent Only** to keep a dark glass card with song-colored borders & highlights.")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.60))
            }
            .padding(9)
            .background(Color.green.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.green.opacity(0.28), lineWidth: 1))

            Toggle("Inherit Profile Global Theme", isOn: Binding(
                get: { w.style.useGlobalTheme },
                set: { inherit in
                    update(w.id) { inst in
                        if !inherit && inst.style.useGlobalTheme {
                            var copy = store.config.activeProfile.globalTheme
                            copy.useGlobalTheme = false
                            copy.colorSource = inst.style.colorSource
                            copy.hideHeader = inst.style.hideHeader
                            copy.redactOnLockScreen = inst.style.redactOnLockScreen
                            copy.hoverAutoDimEnabled = inst.style.hoverAutoDimEnabled
                            copy.idleOpacity = inst.style.idleOpacity
                            copy.backgroundImagePath = inst.style.backgroundImagePath
                            copy.breathingGlowWhenActive = inst.style.breathingGlowWhenActive
                            inst.style = copy
                        } else {
                            inst.style.useGlobalTheme = inherit
                        }
                    }
                }
            ))
            .font(.system(size: 11.5, weight: .semibold))

            Toggle("Hide Widget Header (Compact / Minimal)", isOn: Binding(
                get: { w.style.hideHeader },
                set: { v in update(w.id) { $0.style.hideHeader = v } }
            ))
            .font(.system(size: 11.5))

            Toggle("Breathing Glow When Active", isOn: Binding(
                get: { w.style.breathingGlowWhenActive },
                set: { v in update(w.id) { $0.style.breathingGlowWhenActive = v } }
            ))
            .font(.system(size: 11.5))

            Divider()

            // Background Mode & Material
            Picker("Background", selection: styleBinding(w, get: \.backgroundMode, set: { $0.backgroundMode = $1 })) {
                ForEach(BackgroundMode.allCases) { m in Text(m.label).tag(m) }
            }
            .font(.system(size: 11.5))

            if effective.backgroundMode != .borderless {
                Picker("Blur Material", selection: styleBinding(w, get: \.material, set: { $0.material = $1 })) {
                    ForEach(GlassMaterialChoice.allCases) { m in Text(m.label).tag(m) }
                }
                .font(.system(size: 11.5))

                slider("Opacity (\(Int(effective.backgroundOpacity * 100))%)", value: styleBinding(w, get: \.backgroundOpacity, set: { $0.backgroundOpacity = $1 }), range: 0.0...1.0)
            }

            if effective.backgroundMode == .adaptiveGlass || effective.backgroundMode == .customGlass {
                slider("Tint Strength (\(Int(effective.tintStrength * 100))%)", value: styleBinding(w, get: \.tintStrength, set: { $0.tintStrength = $1 }), range: 0.0...0.75)
            }

            slider("Gradient Angle (\(Int(effective.gradientAngle))°)", value: styleBinding(w, get: \.gradientAngle, set: { $0.gradientAngle = $1 }), range: 0...360)

            Divider()

            sectionTitle("Colors & Outer Glow")
            HStack(spacing: 10) {
                colorSwatch("Primary", hex: styleBinding(w, get: \.primaryColorHex, set: { $0.primaryColorHex = $1 }))
                colorSwatch("Second", hex: styleBinding(w, get: \.secondaryColorHex, set: { $0.secondaryColorHex = $1 }))
                colorSwatch("Accent", hex: styleBinding(w, get: \.accentColorHex, set: { $0.accentColorHex = $1 }))
                colorSwatch("Text", hex: styleBinding(w, get: \.textColorHex, set: { $0.textColorHex = $1 }))
                colorSwatch("Border", hex: styleBinding(w, get: \.borderColorHex, set: { $0.borderColorHex = $1 }))
            }

            slider("Outer Glow Radius (\(Int(effective.outerGlowRadius))px)", value: styleBinding(w, get: \.outerGlowRadius, set: { $0.outerGlowRadius = $1 }), range: 0...28)
            slider("Outer Glow Strength (\(Int(effective.outerGlowOpacity * 100))%)", value: styleBinding(w, get: \.outerGlowOpacity, set: { $0.outerGlowOpacity = $1 }), range: 0...0.85)

            Divider()

            sectionTitle("Background Image / Texture")
            HStack(spacing: 6) {
                TextField("Optional image path…", text: Binding(
                    get: { w.style.backgroundImagePath },
                    set: { v in update(w.id) { $0.style.backgroundImagePath = v } }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 10.5))

                Button("Pick…") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = true
                    panel.canChooseDirectories = false
                    panel.allowedContentTypes = [.image]
                    if panel.runModal() == .OK, let url = panel.url {
                        update(w.id) { $0.style.backgroundImagePath = url.path }
                    }
                }.controlSize(.small)

                if !w.style.backgroundImagePath.isEmpty {
                    Button {
                        update(w.id) { $0.style.backgroundImagePath = "" }
                    } label: {
                        Image(systemName: "xmark")
                    }.controlSize(.small)
                }
            }
            if !w.style.backgroundImagePath.isEmpty {
                slider("Texture Opacity (\(Int(w.style.backgroundImageOpacity * 100))%)", value: Binding(
                    get: { w.style.backgroundImageOpacity },
                    set: { v in update(w.id) { $0.style.backgroundImageOpacity = v } }
                ), range: 0.05...1.0)
                slider("Texture Blur (\(Int(w.style.backgroundImageBlur))px)", value: Binding(
                    get: { w.style.backgroundImageBlur },
                    set: { v in update(w.id) { $0.style.backgroundImageBlur = v } }
                ), range: 0...20)
            }

            Divider()

            sectionTitle("Shape, Border, Padding & Shadow")
            slider("Corner Radius (\(Int(effective.cornerRadius))px)", value: styleBinding(w, get: \.cornerRadius, set: { $0.cornerRadius = $1 }), range: 0...36)
            slider("Border Width (\(String(format: "%.1f", effective.borderWidth))px)", value: styleBinding(w, get: \.borderWidth, set: { $0.borderWidth = $1 }), range: 0...4)
            slider("Border Opacity (\(Int(effective.borderOpacity * 100))%)", value: styleBinding(w, get: \.borderOpacity, set: { $0.borderOpacity = $1 }), range: 0...1)
            slider("Padding H (\(Int(effective.paddingHorizontal))px)", value: styleBinding(w, get: \.paddingHorizontal, set: { $0.paddingHorizontal = $1 }), range: 6...30)
            slider("Padding V (\(Int(effective.paddingVertical))px)", value: styleBinding(w, get: \.paddingVertical, set: { $0.paddingVertical = $1 }), range: 6...28)
            slider("Shadow (\(Int(effective.shadowRadius))px)", value: styleBinding(w, get: \.shadowRadius, set: { $0.shadowRadius = $1 }), range: 0...24)

            Divider()

            sectionTitle("Typography")
            Picker("Font Style", selection: styleBinding(w, get: \.fontStyle, set: { $0.fontStyle = $1 })) {
                ForEach(FontStyleChoice.allCases) { f in Text(f.label).tag(f) }
            }
            .font(.system(size: 11.5))

            slider("Text Scale (\(String(format: "%.2fx", effective.fontScale)))", value: styleBinding(w, get: \.fontScale, set: { $0.fontScale = $1 }), range: 0.70...1.55)

            if !w.style.useGlobalTheme {
                Button("Apply This Box's Style to All Boxes") {
                    store.applyStyleToAllWidgets(w.style)
                }
                .controlSize(.small)
            }
        }
    }

    // MARK: - Tab 2: Widget-Specific Options (Covers all 56 Widgets!)

    @ViewBuilder
    private func widgetOptionsTab(_ w: WidgetInstance) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Custom Box Title (optional)", text: Binding(
                get: { w.customTitle },
                set: { v in update(w.id) { $0.customTitle = v } }
            ))
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11.5))

            Divider()

            widgetSpecificControls(w)

            Divider()
            Button {
                Task { await store.refreshProvider(for: w) }
            } label: {
                Label("Refresh This Widget Now", systemImage: "arrow.clockwise")
            }
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private func widgetSpecificControls(_ w: WidgetInstance) -> some View {
        switch w.kind {
        case .clock:
            Toggle("24-Hour Clock", isOn: settingBinding(w, get: \.use24HourClock, set: { $0.use24HourClock = $1 }))
            Toggle("Show Seconds (:SS)", isOn: settingBinding(w, get: \.showSeconds, set: { $0.showSeconds = $1 }))
            Toggle("Show Date", isOn: settingBinding(w, get: \.showDate, set: { $0.showDate = $1 }))
            Toggle("Show ISO Week Number", isOn: settingBinding(w, get: \.showWeekNumber, set: { $0.showWeekNumber = $1 }))

        case .weather, .airQuality:
            if w.kind == .weather {
                Toggle("Show 6-Hour Forecast Strip", isOn: settingBinding(w, get: \.showHourlyForecast, set: { $0.showHourlyForecast = $1 }))
                Picker("Unit", selection: settingBinding(w, get: \.temperatureUnit, set: { $0.temperatureUnit = $1 })) {
                    Text("°C").tag("C")
                    Text("°F").tag("F")
                }
                .pickerStyle(.segmented)
            } else {
                Picker("Provider", selection: settingBinding(w, get: \.weatherProviderID, set: { $0.weatherProviderID = $1 })) {
                    Text("Open-Meteo Air Quality (Free)").tag("open-meteo")
                    Text("IQAir API (Settings Key)").tag("iqair")
                }
            }

            HStack {
                TextField("Search city…", text: $citySearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))
                Button("Find") {
                    Task { cityResults = (try? await WeatherProvider.searchCities(query: citySearchQuery)) ?? [] }
                }.controlSize(.small)
            }
            ForEach(cityResults) { city in
                Button(city.displayName) {
                    update(w.id) {
                        $0.settings.weatherCity = city.name
                        $0.settings.weatherLatitude = city.latitude
                        $0.settings.weatherLongitude = city.longitude
                    }
                    cityResults = []
                    citySearchQuery = ""
                    Task { await store.refreshProvider(for: w) }
                }
                .buttonStyle(.link)
                .font(.system(size: 11))
            }

        case .notionCalendar:
            Stepper("Max events: \(w.settings.maxEvents)", value: settingBinding(w, get: \.maxEvents, set: { $0.maxEvents = $1 }), in: 2...12)
            Toggle("Merge Apple Calendar & .ics feeds into Notion Calendar", isOn: settingBinding(w, get: \.mergeAppleAndICalIntoNotion, set: { $0.mergeAppleAndICalIntoNotion = $1 }))
                .font(.system(size: 11))
            Toggle("Show recent past Notion events if 0 upcoming", isOn: settingBinding(w, get: \.includePastNotionFallback, set: { $0.includePastNotionFallback = $1 }))
                .font(.system(size: 11))
            Text("Optional .ics feed URLs (one per line):").font(.caption2).foregroundStyle(.secondary)
            TextField("https://calendar.google.com/calendar/ical/…/basic.ics", text: settingBinding(w, get: \.icalFeedURLs, set: { $0.icalFeedURLs = $1 }))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 10.5))

        case .appleCalendar, .icalCalendar:
            Stepper("Max events: \(w.settings.maxEvents)", value: settingBinding(w, get: \.maxEvents, set: { $0.maxEvents = $1 }), in: 2...12)
            if w.kind == .icalCalendar {
                Text("iCal (.ics) Feed URLs (comma or newline separated):").font(.caption2).foregroundStyle(.secondary)
                TextField("https://…/basic.ics", text: settingBinding(w, get: \.icalFeedURLs, set: { $0.icalFeedURLs = $1 }))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10.5))
            } else {
                Text("Reads all calendars signed into macOS Calendar (iCloud, Google, Outlook, Exchange) via native EventKit.")
                    .font(.caption2).foregroundStyle(.secondary)
            }

        case .bambuLab:
            if store.config.bambuPrinters.isEmpty {
                Text("Configure Bambu Cloud / LAN in Settings → Integrations → Bambu Lab.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Picker("Printer", selection: settingBinding(w, get: \.bambuPrinterSerial, set: { $0.bambuPrinterSerial = $1 })) {
                    Text("Auto (First Printer)").tag("")
                    ForEach(store.config.bambuPrinters) { p in
                        Text("\(p.name) (\(p.model))").tag(p.serial)
                    }
                }
            }

        case .printer3D:
            Picker("Printer Engine", selection: settingBinding(w, get: \.printer3DProvider, set: { $0.printer3DProvider = $1 })) {
                Text("Klipper (Moonraker / Mainsail)").tag("klipper")
                Text("OctoPrint").tag("octoprint")
                Text("Prusa Connect").tag("prusaconnect")
                Text("ESPHome Device").tag("esphome")
            }
            Text("Configure URL & API Key in Settings → Integrations → 3D Printing & Electronics.")
                .font(.caption2).foregroundStyle(.secondary)

        case .ollamaChat:
            Picker("Host", selection: Binding(
                get: { w.settings.ollamaHostID ?? store.config.ollamaHosts.first?.id },
                set: { id in update(w.id) { $0.settings.ollamaHostID = id; $0.settings.ollamaModel = "" } }
            )) {
                ForEach(store.config.ollamaHosts) { host in
                    Text("\(host.name) (\(host.baseURL))").tag(Optional(host.id))
                }
            }
            TextField("System prompt", text: settingBinding(w, get: \.ollamaSystemPrompt, set: { $0.ollamaSystemPrompt = $1 }))
                .textFieldStyle(.roundedBorder).font(.system(size: 11))
            sectionTitle("Lock Screen Quick-Prompt Chips")
            HStack {
                TextField("Add quick prompt…", text: $newQuickPrompt).textFieldStyle(.roundedBorder).font(.system(size: 11))
                Button("Add") {
                    let t = newQuickPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty {
                        update(w.id) { $0.settings.ollamaQuickPrompts.append(t) }
                        newQuickPrompt = ""
                    }
                }.controlSize(.small)
            }
            ForEach(Array(w.settings.ollamaQuickPrompts.enumerated()), id: \.offset) { idx, prompt in
                HStack {
                    Text(prompt).font(.system(size: 11)).lineLimit(1)
                    Spacer()
                    Button { update(w.id) { $0.settings.ollamaQuickPrompts.remove(at: idx) } } label: {
                        Image(systemName: "xmark").font(.system(size: 9))
                    }.buttonStyle(.plain)
                }
            }

        case .aiCloudChat:
            Picker("AI Provider", selection: settingBinding(w, get: \.aiCloudProvider, set: { $0.aiCloudProvider = $1 })) {
                Text("OpenRouter (+ Balance)").tag("openrouter")
                Text("OpenAI").tag("openai")
                Text("Anthropic Claude").tag("anthropic")
                Text("Google Gemini").tag("gemini")
                Text("LM Studio (Local)").tag("lmstudio")
            }
            TextField("Model ID (e.g. gpt-4o-mini, claude-3-5-haiku)", text: settingBinding(w, get: \.aiCloudModel, set: { $0.aiCloudModel = $1 }))
                .textFieldStyle(.roundedBorder).font(.system(size: 11))

        case .webhookReceiver:
            let hookURL = store.webhookServer.endpointURL(for: w.id, port: store.config.webhookPort)
            sectionTitle("Unique Endpoint URL")
            Text(hookURL)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.cyan)
                .textSelection(.enabled)
            HStack {
                Button("Copy URL") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(hookURL, forType: .string)
                }.controlSize(.small)
                Button("Send Test Payload") {
                    store.webhookServer.injectLocalTest(widgetID: w.id)
                }.controlSize(.small)
            }
            Text("POST JSON `{title, value, subtitle, progress, badge}` or plain text from Zapier, Make, n8n, IFTTT, or Python.")
                .font(.caption2).foregroundStyle(.secondary)

        case .mqttClient:
            TextField("Broker Host (e.g. 192.168.1.10)", text: settingBinding(w, get: \.mqttBrokerHost, set: { $0.mqttBrokerHost = $1 }))
                .textFieldStyle(.roundedBorder)
            HStack {
                numField("Port", value: Double(w.settings.mqttBrokerPort)) { v in update(w.id) { $0.settings.mqttBrokerPort = max(1, min(65535, Int(v))) } }
                Toggle("TLS", isOn: settingBinding(w, get: \.mqttUseTLS, set: { $0.mqttUseTLS = $1 }))
            }
            TextField("Username (optional)", text: settingBinding(w, get: \.mqttUsername, set: { $0.mqttUsername = $1 })).textFieldStyle(.roundedBorder)
            SecureField("Password (optional)", text: settingBinding(w, get: \.mqttPassword, set: { $0.mqttPassword = $1 })).textFieldStyle(.roundedBorder)
            TextField("Subscribe Topic (e.g. home/temp/#)", text: settingBinding(w, get: \.mqttTopic, set: { $0.mqttTopic = $1 })).textFieldStyle(.roundedBorder)
            TextField("JSON Path (optional, e.g. sensor.temp)", text: settingBinding(w, get: \.mqttJSONPath, set: { $0.mqttJSONPath = $1 })).textFieldStyle(.roundedBorder)
            TextField("Publish Topic (optional toggle button)", text: settingBinding(w, get: \.mqttPublishTopic, set: { $0.mqttPublishTopic = $1 })).textFieldStyle(.roundedBorder)
            TextField("Publish Payload (e.g. TOGGLE)", text: settingBinding(w, get: \.mqttPublishPayload, set: { $0.mqttPublishPayload = $1 })).textFieldStyle(.roundedBorder)

        case .htmlEmbed:
            Picker("Mode", selection: settingBinding(w, get: \.htmlEmbedMode, set: { $0.htmlEmbedMode = $1 })) {
                Text("Inline HTML/CSS/JS").tag("inline")
                Text("HTTPS Embed URL").tag("url")
            }
            .pickerStyle(.segmented)
            if w.settings.htmlEmbedMode == "url" {
                TextField("https://…", text: settingBinding(w, get: \.htmlEmbedURL, set: { $0.htmlEmbedURL = $1 })).textFieldStyle(.roundedBorder)
            } else {
                TextEditor(text: settingBinding(w, get: \.htmlEmbedContent, set: { $0.htmlEmbedContent = $1 }))
                    .font(.system(size: 10.5, design: .monospaced))
                    .frame(height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }

        case .customCommand:
            Picker("Mode", selection: settingBinding(w, get: \.customMode, set: { $0.customMode = $1 })) {
                ForEach(CustomCommandMode.allCases) { m in Text(m.label).tag(m) }
            }
            .pickerStyle(.segmented)
            if w.settings.customMode == .shell {
                TextField("zsh command…", text: settingBinding(w, get: \.customShellCommand, set: { $0.customShellCommand = $1 }))
                    .textFieldStyle(.roundedBorder).font(.system(size: 11, design: .monospaced))
            } else {
                TextField("GET URL", text: settingBinding(w, get: \.customHTTPURL, set: { $0.customHTTPURL = $1 })).textFieldStyle(.roundedBorder)
                TextField("Custom Headers (Header: Value; …)", text: settingBinding(w, get: \.customHTTPHeaders, set: { $0.customHTTPHeaders = $1 })).textFieldStyle(.roundedBorder)
                TextField("JSON dot-path(s) (e.g. data.amount or Price=data.amount)", text: settingBinding(w, get: \.customJSONPath, set: { $0.customJSONPath = $1 })).textFieldStyle(.roundedBorder)
                HStack {
                    TextField("Prefix", text: settingBinding(w, get: \.customValuePrefix, set: { $0.customValuePrefix = $1 })).textFieldStyle(.roundedBorder)
                    TextField("Suffix", text: settingBinding(w, get: \.customValueSuffix, set: { $0.customValueSuffix = $1 })).textFieldStyle(.roundedBorder)
                }
            }
            Stepper("Refresh every \(w.settings.customRefreshSeconds)s", value: settingBinding(w, get: \.customRefreshSeconds, set: { $0.customRefreshSeconds = $1 }), in: 5...600, step: 5)

        case .pomodoro:
            Stepper("Focus: \(w.settings.pomodoroFocusMinutes) min", value: settingBinding(w, get: \.pomodoroFocusMinutes, set: { $0.pomodoroFocusMinutes = $1 }), in: 5...90, step: 5)
            Stepper("Break: \(w.settings.pomodoroBreakMinutes) min", value: settingBinding(w, get: \.pomodoroBreakMinutes, set: { $0.pomodoroBreakMinutes = $1 }), in: 1...30)

        case .worldClocks:
            ForEach(w.settings.worldClocks) { entry in
                HStack {
                    Text("\(entry.label) (\(entry.timeZoneIdentifier))").font(.system(size: 11)).lineLimit(1)
                    Spacer()
                    Button { update(w.id) { $0.settings.worldClocks.removeAll { $0.id == entry.id } } } label: {
                        Image(systemName: "trash").font(.system(size: 10))
                    }.buttonStyle(.plain)
                }
            }
            TextField("City label", text: $newWorldLabel).textFieldStyle(.roundedBorder).font(.system(size: 11))
            TextField("Timezone ID (e.g. America/Los_Angeles)", text: $newWorldTZ).textFieldStyle(.roundedBorder).font(.system(size: 11))
            Button("Add City") {
                guard !newWorldLabel.isEmpty else { return }
                update(w.id) { $0.settings.worldClocks.append(WorldClockEntry(label: newWorldLabel, timeZoneIdentifier: newWorldTZ)) }
                newWorldLabel = ""
            }.controlSize(.small)

        case .rssFeed:
            Menu("Choose Feed Preset") {
                ForEach(RSSFeedProvider.presets, id: \.url) { preset in
                    Button(preset.name) {
                        update(w.id) { $0.settings.rssFeedTitle = preset.name; $0.settings.rssFeedURL = preset.url }
                        Task { await store.rssProvider.refresh(urlString: preset.url, maxItems: w.settings.rssMaxItems) }
                    }
                }
            }
            TextField("Feed Name", text: settingBinding(w, get: \.rssFeedTitle, set: { $0.rssFeedTitle = $1 })).textFieldStyle(.roundedBorder)
            TextField("RSS / Atom URL", text: settingBinding(w, get: \.rssFeedURL, set: { $0.rssFeedURL = $1 })).textFieldStyle(.roundedBorder)
            Stepper("Headlines: \(w.settings.rssMaxItems)", value: settingBinding(w, get: \.rssMaxItems, set: { $0.rssMaxItems = $1 }), in: 2...10)

        case .redditFeed:
            TextField("Subreddit (or 'hackernews')", text: settingBinding(w, get: \.subreddit, set: { $0.subreddit = $1 })).textFieldStyle(.roundedBorder)
            Stepper("Posts: \(w.settings.rssMaxItems)", value: settingBinding(w, get: \.rssMaxItems, set: { $0.rssMaxItems = $1 }), in: 2...10)

        case .photoFrame:
            Picker("Photo Source", selection: settingBinding(w, get: \.photoSource, set: { $0.photoSource = $1 })) {
                Text("Local Image / Folder").tag("local")
                Text("Unsplash (Settings Key)").tag("unsplash")
                Text("Immich Self-Hosted").tag("immich")
            }
            if w.settings.photoSource == "local" {
                TextField("Image or Folder Path", text: settingBinding(w, get: \.photoPath, set: { $0.photoPath = $1 })).textFieldStyle(.roundedBorder)
                Button("Browse…") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = true
                    panel.canChooseDirectories = true
                    if panel.runModal() == .OK, let url = panel.url { update(w.id) { $0.settings.photoPath = url.path } }
                }.controlSize(.small)
            } else {
                TextField("Search Topic / Album ID", text: settingBinding(w, get: \.photoQuery, set: { $0.photoQuery = $1 })).textFieldStyle(.roundedBorder)
            }
            Stepper("Slideshow: \(w.settings.photoSlideshowSeconds)s", value: settingBinding(w, get: \.photoSlideshowSeconds, set: { $0.photoSlideshowSeconds = $1 }), in: 5...600, step: 5)
            Toggle("Show Caption", isOn: settingBinding(w, get: \.photoShowCaption, set: { $0.photoShowCaption = $1 }))

        case .quotesBanner:
            Toggle("Use Custom Focus Text", isOn: settingBinding(w, get: \.quoteUseCustomText, set: { $0.quoteUseCustomText = $1 }))
            if w.settings.quoteUseCustomText {
                TextField("Quote / Focus message", text: settingBinding(w, get: \.quoteCustomText, set: { $0.quoteCustomText = $1 })).textFieldStyle(.roundedBorder)
                TextField("Author / Subtitle", text: settingBinding(w, get: \.quoteAuthor, set: { $0.quoteAuthor = $1 })).textFieldStyle(.roundedBorder)
            }

        case .privacyMode:
            Text("Tap this widget on Desktop or Lock Screen to immediately blur selected private widgets. Turning Privacy Mode off requires Touch ID or your Mac password.")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.75))
            HStack(spacing: 6) {
                Button("Select Sensitive") { store.selectSensitivePrivacyWidgets() }.controlSize(.small)
                Button("Clear All") { store.clearAllPrivacyWidgets() }.controlSize(.small)
            }
            let others = store.config.activeProfile.widgets.filter { $0.kind != .privacyMode }
            ForEach(others) { other in
                Toggle(other.effectiveTitle, isOn: Binding(
                    get: { store.widget(for: other.id)?.style.blurInPrivacyMode ?? false },
                    set: { val in
                        store.updateWidget(other.id, recordUndo: false, relayout: false) {
                            $0.style.blurInPrivacyMode = val
                        }
                    }
                ))
                .font(.system(size: 11))
            }

        case .networkMonitor:
            TextField("Ping Host (e.g. 1.1.1.1)", text: settingBinding(w, get: \.pingHost, set: { $0.pingHost = $1 })).textFieldStyle(.roundedBorder)

        // All 7-Category Native Service Widgets (with tailored provider pickers & query inputs)
        default:
            genericServiceControls(w)
        }
    }

    @ViewBuilder
    private func genericServiceControls(_ w: WidgetInstance) -> some View {
        let providers = Self.serviceChoices(for: w.kind)
        if !providers.isEmpty {
            Picker("Service", selection: Binding(
                get: { w.settings.serviceProvider.isEmpty ? providers[0].id : w.settings.serviceProvider },
                set: { v in update(w.id) { $0.settings.serviceProvider = v } }
            )) {
                ForEach(providers, id: \.id) { p in
                    Text(p.label).tag(p.id)
                }
            }
            .font(.system(size: 11.5))
        }

        let queryHint = Self.queryPlaceholder(for: w.kind)
        if !queryHint.isEmpty {
            Text(queryHint.title).font(.caption2).foregroundStyle(.secondary)
            TextField(queryHint.placeholder, text: settingBinding(w, get: \.serviceQuery, set: { $0.serviceQuery = $1 }))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
        }

        let extraHint = Self.extraPlaceholder(for: w.kind)
        if !extraHint.isEmpty {
            Text(extraHint.title).font(.caption2).foregroundStyle(.secondary)
            TextField(extraHint.placeholder, text: settingBinding(w, get: \.serviceExtra, set: { $0.serviceExtra = $1 }))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
        }

        Text("Manage API keys & server URLs in Settings → Integrations.")
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.55))
    }

    private static func serviceChoices(for kind: WidgetKind) -> [(id: String, label: String)] {
        switch kind {
        case .taskIntegration: return [("todoist", "Todoist"), ("ticktick", "TickTick"), ("trello", "Trello"), ("asana", "Asana"), ("obsidian", "Obsidian Local REST")]
        case .inboxMonitor: return [("gmail", "Gmail"), ("outlook", "Microsoft Outlook"), ("slack", "Slack"), ("discord", "Discord"), ("teams", "Microsoft Teams")]
        case .commuteDelivery: return [("commute", "Commute ETA (Maps/ORS)"), ("17track", "17TRACK Packages"), ("aftership", "AfterShip Packages")]
        case .homeAssistant: return [("homeAssistant", "Home Assistant REST")]
        case .smartLightControl: return [("hue", "Philips Hue"), ("shelly", "Shelly Plug/Relay"), ("wled", "WLED Strip"), ("govee", "Govee"), ("nanoleaf", "Nanoleaf"), ("switchbot", "SwitchBot"), ("smartthings", "SmartThings")]
        case .genericCamera: return [("frigate", "Frigate NVR Snapshot"), ("rtsp", "RTSP / MJPEG Live Stream")]
        case .energyEV: return [("enphase", "Enphase Solar"), ("solaredge", "SolarEdge"), ("octopus", "Octopus Energy"), ("tesla", "Tesla Vehicle/Powerwall"), ("emporia", "Emporia Energy")]
        case .mediaServer: return [("plex", "Plex Media Server"), ("tautulli", "Tautulli"), ("jellyfin", "Jellyfin"), ("emby", "Emby"), ("audiobookshelf", "Audiobookshelf")]
        case .entertainmentTracker: return [("twitch", "Twitch Live Followed"), ("youtube", "YouTube Channels"), ("trakt", "Trakt Upcoming"), ("letterboxd", "Letterboxd Diary (Free)"), ("lastfm", "Last.fm Recent/Stats")]
        case .gamingHub: return [("minecraft", "Minecraft Java Server (Free)"), ("steam", "Steam Friends & Games"), ("riot", "Riot / LoL / Valorant"), ("tcp", "Generic Game Server Ping")]
        case .marketsTicker: return [("yahoo", "Yahoo Finance (Free)"), ("finnhub", "Finnhub API"), ("alphavantage", "Alpha Vantage")]
        case .cryptoFX: return [("coingecko", "CoinGecko Crypto (Free)"), ("fx", "ECB Currency FX (Free)"), ("coinbase", "Coinbase Spot (Free)"), ("binance", "Binance 24h (Free)")]
        case .personalFinance: return [("ynab", "YNAB Budget"), ("firefly", "Firefly III"), ("actual", "Actual Budget")]
        case .sportsLive: return [("f1", "Formula 1 Standings & Next Race (Free)"), ("espn_soccer", "ESPN Football / LaLiga (Free)"), ("espn_nba", "ESPN NBA Live (Free)"), ("espn_nfl", "ESPN NFL Live (Free)")]
        case .fitnessStats: return [("strava", "Strava Activities"), ("oura", "Oura Ring Readiness/Sleep"), ("fitbit", "Fitbit Daily Steps")]
        case .habitsTracker: return [("duolingo", "Duolingo Daily Streak (Free)"), ("habitica", "Habitica Dailies"), ("wakatime", "WakaTime Coding Stats")]
        case .comfyUIQueue: return [("comfyui", "ComfyUI Queue & VRAM"), ("a1111", "Automatic1111 Progress")]
        case .creatorMetrics: return [("stripe", "Stripe Live Revenue"), ("youtube_studio", "YouTube Subscribers"), ("gumroad", "Gumroad Sales"), ("patreon", "Patreon Members"), ("shopify", "Shopify Daily Orders")]
        case .devWorkflow: return [("github", "GitHub PRs & Notifications"), ("gitlab", "GitLab MRs & Pipelines"), ("linear", "Linear Assigned Issues"), ("jira", "Jira Open Issues"), ("vercel", "Vercel Deployments"), ("cloudflare", "Cloudflare Zones"), ("sentry", "Sentry Unresolved Issues")]
        case .serverMonitor: return [("glances", "Glances System Stats"), ("proxmox", "Proxmox VE Nodes/VMs"), ("portainer", "Portainer Containers"), ("uptime_kuma", "Uptime Kuma Status Page"), ("uptimerobot", "UptimeRobot Monitors"), ("synology", "Synology / TrueNAS")]
        case .dnsAdblock: return [("pihole", "Pi-hole"), ("adguard", "AdGuard Home")]
        case .arrDownloads: return [("sonarr", "Sonarr TV Calendar/Queue"), ("radarr", "Radarr Movie Queue"), ("lidarr", "Lidarr Music Queue"), ("qbittorrent", "qBittorrent Speeds"), ("transmission", "Transmission Torrents")]
        default: return []
        }
    }

    private static func queryPlaceholder(for kind: WidgetKind) -> (title: String, placeholder: String, isEmpty: Bool) {
        switch kind {
        case .homeAssistant: return ("Entity IDs (comma separated)", "sensor.temp, light.desk, switch.printer", false)
        case .genericCamera: return ("Camera Name (Frigate) or RTSP/HTTP URL", "front_door or rtsp://user:pass@ip/stream", false)
        case .marketsTicker: return ("Stock/ETF Symbols (comma separated)", "AAPL, NVDA, MSFT, SPY, ^IBEX", false)
        case .cryptoFX: return ("Coins (bitcoin,ethereum,solana) or FX (EUR:USD,GBP,JPY)", "bitcoin,ethereum,solana", false)
        case .gamingHub: return ("Minecraft host:port or Steam/Riot ID", "mc.hypixel.net:25565", false)
        case .habitsTracker: return ("Duolingo Username (zero key) or custom filter", "your_duolingo_username", false)
        case .entertainmentTracker: return ("Username / Channel / Letterboxd handle", "username", false)
        case .sportsLive: return ("Optional ESPN league code (esp.1, eng.1, uefa.champions)", "esp.1", false)
        case .commuteDelivery: return ("Route (origin|dest) or Tracking #", "Madrid|Barajas", false)
        case .devWorkflow: return ("Repo / Owner / Project filter (optional)", "owner/repo", false)
        default: return ("", "", true)
        }
    }

    private static func extraPlaceholder(for kind: WidgetKind) -> (title: String, placeholder: String, isEmpty: Bool) {
        switch kind {
        case .cryptoFX: return ("Quote Currency (eur, usd)", "eur", false)
        case .smartLightControl: return ("Target Light/Device ID (optional)", "1", false)
        default: return ("", "", true)
        }
    }

    // MARK: - Helpers

    private func update(_ id: UUID, _ mutate: (inout WidgetInstance) -> Void) {
        store.updateWidget(id, recordUndo: false, relayout: false, mutate)
    }

    private func styleBinding<T>(_ w: WidgetInstance, get: KeyPath<BoxStyle, T>, set: @escaping (inout BoxStyle, T) -> Void) -> Binding<T> {
        Binding(
            get: {
                let effective = ThemeEngine.resolvedStyle(for: w, globalTheme: store.config.activeProfile.globalTheme)
                return effective[keyPath: get]
            },
            set: { newValue in
                if w.style.useGlobalTheme {
                    set(&store.config.activeProfile.globalTheme, newValue)
                    store.saveConfig()
                } else {
                    update(w.id) { inst in set(&inst.style, newValue) }
                }
            }
        )
    }

    private func settingBinding<T>(_ w: WidgetInstance, get: KeyPath<WidgetSpecificSettings, T>, set: @escaping (inout WidgetSpecificSettings, T) -> Void) -> Binding<T> {
        Binding(
            get: { w.settings[keyPath: get] },
            set: { newVal in update(w.id) { set(&$0.settings, newVal) } }
        )
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 9.5, weight: .bold, design: .rounded))
            .tracking(0.7)
            .foregroundStyle(.white.opacity(0.55))
    }

    private func numField(_ label: String, value: Double, onChange: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 4) {
            Text(label).font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.65)).frame(width: 22)
            TextField("", value: Binding(get: { Int(round(value)) }, set: { onChange(Double($0)) }), format: .number)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
        }
    }

    private func snapBtn(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 9.5, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .buttonStyle(.plain)
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11)).foregroundStyle(.white.opacity(0.84))
            Slider(value: value, in: range).controlSize(.small)
        }
    }

    private func colorSwatch(_ label: String, hex: Binding<String>) -> some View {
        VStack(spacing: 3) {
            ColorPicker("", selection: Binding(
                get: { Color(hex: hex.wrappedValue) },
                set: { hex.wrappedValue = $0.toHexString() }
            ), supportsOpacity: false)
            .labelsHidden()
            Text(label).font(.system(size: 9)).foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
    }
}
