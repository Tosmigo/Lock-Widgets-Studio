import AppKit
import SwiftUI
import WebKit

// MARK: - 1. Shared Rich Integration Card Widget View (Renders all 7-Category Native Snapshots!)

struct IntegrationCardWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var hub: IntegrationHubProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette
    let isLockScreen: Bool

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let snap = hub.snapshotsByWidget[instance.id]
        let accent: Color = {
            if style.colorSource == .spotifySong || style.colorSource == .spotifyAccentOnly {
                return palette.highlight
            }
            if let hex = snap?.accentHex, !hex.isEmpty {
                return Color(hex: hex)
            }
            return palette.highlight
        }()

        VStack(alignment: .leading, spacing: 7) {
            if !style.hideHeader {
                HStack(spacing: 6) {
                    Image(systemName: snap?.sfSymbol ?? instance.kind.sfSymbol)
                        .font(.system(size: 11 * scale, weight: .bold))
                        .foregroundStyle(accent)
                    Text((instance.customTitle.isEmpty ? (snap?.serviceName ?? instance.kind.displayName) : instance.customTitle).uppercased())
                        .font(.system(size: 9.8 * scale, weight: .bold, design: design))
                        .tracking(0.7)
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let badge = snap?.badge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 9.2 * scale, weight: .bold, design: design))
                            .monospacedDigit()
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(accent)
                            .clipShape(Capsule())
                    }
                }
            }

            if let snap {
                if let err = snap.errorMessage, !err.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.system(size: 14))
                        Text(err)
                            .font(.system(size: 11 * scale, weight: .medium, design: design))
                            .foregroundStyle(textColor.opacity(0.84))
                            .lineLimit(3)
                    }
                    Spacer(minLength: 0)
                } else if let status = snap.statusMessage, !status.isEmpty, snap.headline.isEmpty && snap.rows.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "gearshape.fill")
                            .foregroundStyle(accent.opacity(0.85))
                            .font(.system(size: 14))
                        Text(status)
                            .font(.system(size: 11 * scale, weight: .medium, design: design))
                            .foregroundStyle(textColor.opacity(0.82))
                            .lineLimit(3)
                    }
                    Spacer(minLength: 0)
                } else {
                    if !snap.headline.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(snap.headline)
                                .font(.system(size: (snap.rows.isEmpty ? 20 : 15) * scale, weight: .bold, design: design))
                                .monospacedDigit()
                                .foregroundStyle(textColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Spacer(minLength: 4)
                            if snap.sparkline.count >= 3 {
                                MiniSparklineView(values: snap.sparkline, color: accent)
                                    .frame(width: 72, height: 22)
                            }
                        }
                    }

                    if !snap.subheadline.isEmpty {
                        Text(snap.subheadline)
                            .font(.system(size: 10.5 * scale, weight: .medium, design: design))
                            .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                            .lineLimit(1)
                    }

                    if let prog = snap.progress {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.14))
                                Capsule().fill(accent).frame(width: max(4, g.size.width * CGFloat(max(0, min(1, prog)))))
                            }
                        }
                        .frame(height: 5)
                    }

                    if !snap.metrics.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(snap.metrics.prefix(4)) { m in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(m.label.uppercased())
                                        .font(.system(size: 8.5 * scale, weight: .bold, design: design))
                                        .foregroundStyle(textColor.opacity(0.55))
                                        .lineLimit(1)
                                    Text(m.value)
                                        .font(.system(size: 11.5 * scale, weight: .bold, design: design))
                                        .monospacedDigit()
                                        .foregroundStyle(m.colorHex.map { Color(hex: $0) } ?? textColor)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                        }
                    }

                    if !snap.rows.isEmpty {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 5.5) {
                                ForEach(snap.rows) { row in
                                    rowView(row, accent: accent)
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).scaleEffect(0.75)
                    Text("Loading \(instance.effectiveTitle)…")
                        .font(.system(size: 11 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor.opacity(0.72))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func rowView(_ row: IntegrationRowItem, accent: Color) -> some View {
        let rowColor = Color(hex: row.colorHex)
        let inner = HStack(spacing: 7) {
            if let checked = row.isChecked {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12 * scale, weight: .semibold))
                    .foregroundStyle(checked ? rowColor : textColor.opacity(0.5))
            } else {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(rowColor)
                    .frame(width: 2.5, height: row.subtitle.isEmpty ? 14 : 22)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(row.title)
                    .font(.system(size: 11.2 * scale, weight: .semibold, design: design))
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                if !row.subtitle.isEmpty {
                    Text(row.subtitle)
                        .font(.system(size: 9.5 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity * 0.85))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if !row.value.isEmpty {
                Text(row.value)
                    .font(.system(size: 11 * scale, weight: .bold, design: design))
                    .monospacedDigit()
                    .foregroundStyle(textColor.opacity(0.92))
                    .lineLimit(1)
            }

            if !row.badge.isEmpty {
                Text(row.badge)
                    .font(.system(size: 9 * scale, weight: .bold, design: design))
                    .monospacedDigit()
                    .foregroundStyle(rowColor)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 2)
                    .background(rowColor.opacity(0.18))
                    .clipShape(Capsule())
            }
        }

        if let payload = row.actionPayload {
            Button {
                Task { await hub.performAction(widget: instance, payload: payload, config: store.config) }
            } label: { inner }
            .buttonStyle(.plain)
        } else if !isLockScreen, let link = row.openURL, let url = URL(string: link) {
            Button {
                NSWorkspace.shared.open(url)
            } label: { inner }
            .buttonStyle(.plain)
        } else {
            inner
        }
    }
}

struct MiniSparklineView: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let minV = values.min() ?? 0
            let maxV = values.max() ?? 1
            let span = max(0.0001, maxV - minV)
            let stepX = values.count > 1 ? geo.size.width / CGFloat(values.count - 1) : geo.size.width

            Path { p in
                for (i, v) in values.enumerated() {
                    let x = CGFloat(i) * stepX
                    let y = geo.size.height - CGFloat((v - minV) / span) * (geo.size.height - 2) - 1
                    if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - 2. Universal Local Webhook Receiver Widget

struct WebhookWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var webhook: WebhookReceiverServer
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let payload = webhook.payloadsByWidget[instance.id]
        let accent = payload?.colorHex.map { Color(hex: $0) } ?? palette.highlight

        VStack(alignment: .leading, spacing: 7) {
            if !style.hideHeader {
                HStack(spacing: 6) {
                    Circle().fill(webhook.isRunning ? Color.green : Color.orange).frame(width: 6.5, height: 6.5)
                    Text((instance.customTitle.isEmpty ? (payload?.title ?? "WEBHOOK RECEIVER") : instance.customTitle).uppercased())
                        .font(.system(size: 9.8 * scale, weight: .bold, design: design))
                        .tracking(0.7)
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                        .lineLimit(1)
                    Spacer()
                    if let badge = payload?.badge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 9 * scale, weight: .bold, design: design))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(accent)
                            .clipShape(Capsule())
                    }
                }
            }

            if let payload {
                if !payload.value.isEmpty {
                    Text(payload.value)
                        .font(.system(size: 20 * scale, weight: .bold, design: design))
                        .foregroundStyle(textColor)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                if !payload.subtitle.isEmpty {
                    Text(payload.subtitle)
                        .font(.system(size: 10.5 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                        .lineLimit(2)
                }
                if let prog = payload.progress {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.14))
                            Capsule().fill(accent).frame(width: max(4, g.size.width * CGFloat(prog)))
                        }
                    }
                    .frame(height: 5)
                }
                if !payload.metrics.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(payload.metrics.prefix(3)) { m in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(m.key.uppercased()).font(.system(size: 8.5 * scale, weight: .bold)).foregroundStyle(textColor.opacity(0.55))
                                Text(m.value).font(.system(size: 11 * scale, weight: .bold)).foregroundStyle(textColor).lineLimit(1)
                            }
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
            } else {
                let url = webhook.endpointURL(for: instance.id, port: store.config.webhookPort)
                Text("Waiting for HTTP POST…")
                    .font(.system(size: 12 * scale, weight: .semibold, design: design))
                    .foregroundStyle(textColor)
                Text(url)
                    .font(.system(size: 9.5 * scale, design: .monospaced))
                    .foregroundStyle(palette.highlight)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Button("Copy URL") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url, forType: .string)
                    }
                    .font(.system(size: 9.5, weight: .bold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.white.opacity(0.14)).clipShape(Capsule()).buttonStyle(.plain)

                    Button("Test") { webhook.injectLocalTest(widgetID: instance.id) }
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(palette.highlight.opacity(0.25)).clipShape(Capsule()).buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - 3. Universal Generic MQTT Sensor & Switch Widget

struct MQTTClientWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var mqtt: GenericMQTTManager
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let state = mqtt.statesByWidget[instance.id] ?? MQTTWidgetState()

        VStack(alignment: .leading, spacing: 7) {
            if !style.hideHeader {
                HStack(spacing: 6) {
                    Circle().fill(state.isConnected ? Color.green : Color.orange).frame(width: 6.5, height: 6.5)
                    Text((instance.customTitle.isEmpty ? "MQTT CLIENT" : instance.customTitle).uppercased())
                        .font(.system(size: 9.8 * scale, weight: .bold, design: design))
                        .tracking(0.7)
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                        .lineLimit(1)
                    Spacer()
                    Text("\(instance.settings.mqttBrokerHost):\(instance.settings.mqttBrokerPort)")
                        .font(.system(size: 9 * scale, design: .monospaced))
                        .foregroundStyle(textColor.opacity(0.55))
                        .lineLimit(1)
                }
            }

            if !state.lastValue.isEmpty {
                Text(state.lastValue)
                    .font(.system(size: 21 * scale, weight: .bold, design: design))
                    .monospacedDigit()
                    .foregroundStyle(textColor)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Text(state.lastTopic)
                    .font(.system(size: 9.5 * scale, design: .monospaced))
                    .foregroundStyle(palette.highlight.opacity(0.88))
                    .lineLimit(1)
            } else {
                Text(state.statusText)
                    .font(.system(size: 11.5 * scale, weight: .medium, design: design))
                    .foregroundStyle(textColor.opacity(0.78))
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            if !instance.settings.mqttPublishTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    mqtt.publish(
                        widgetID: instance.id,
                        topic: instance.settings.mqttPublishTopic,
                        payload: instance.settings.mqttPublishPayload
                    )
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "paperplane.fill").font(.system(size: 10))
                        Text("Publish: \(instance.settings.mqttPublishPayload)")
                            .font(.system(size: 10.5 * scale, weight: .bold, design: design))
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.highlight)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - 4. Universal Sandboxed HTML / WebView Block

struct TransparentWebViewRepresentable: NSViewRepresentable {
    let mode: String // "inline" or "url"
    let htmlContent: String
    let urlString: String

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.setValue(false, forKey: "drawsBackground")
        loadContent(into: web)
        return web
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        let key = "\(mode)|\(htmlContent)|\(urlString)"
        if context.coordinator.lastKey != key {
            context.coordinator.lastKey = key
            loadContent(into: nsView)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var lastKey: String = "" }

    private func loadContent(into web: WKWebView) {
        if mode == "url", let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
           url.scheme?.lowercased() == "https" || url.scheme?.lowercased() == "http" {
            web.load(URLRequest(url: url))
        } else {
            let wrapped = """
            <!doctype html><html><head><meta charset='utf-8'><style>
            html,body{margin:0;padding:0;background:transparent;color:#fff;font-family:-apple-system,BlinkMacSystemFont,sans-serif;overflow:hidden;}
            </style></head><body>\(htmlContent)</body></html>
            """
            web.loadHTMLString(wrapped, baseURL: nil)
        }
    }
}

struct HTMLEmbedWidgetView: View {
    let instance: WidgetInstance
    let style: BoxStyle
    let isStudioPreview: Bool

    var body: some View {
        ZStack {
            TransparentWebViewRepresentable(
                mode: instance.settings.htmlEmbedMode,
                htmlContent: instance.settings.htmlEmbedContent,
                urlString: instance.settings.htmlEmbedURL
            )
            .allowsHitTesting(!isStudioPreview)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 5. Apple Calendar, iCal (.ics) & Apple Reminders Widgets

struct UnifiedCalendarListView: View {
    let title: String
    let symbol: String
    let events: [NotionCalendarEvent]
    let statusMessage: String?
    let use24h: Bool
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !style.hideHeader {
                HStack(spacing: 6) {
                    Image(systemName: symbol).font(.system(size: 11 * scale, weight: .bold)).foregroundStyle(palette.highlight)
                    Text(title.uppercased())
                        .font(.system(size: 9.8 * scale, weight: .bold, design: design))
                        .tracking(0.7)
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                    Spacer()
                    if !events.isEmpty {
                        Text("\(events.count) upcoming")
                            .font(.system(size: 9.5 * scale, weight: .semibold, design: design))
                            .foregroundStyle(textColor.opacity(0.55))
                    }
                }
            }

            if events.isEmpty {
                Text(statusMessage ?? "No upcoming events")
                    .font(.system(size: 11.5 * scale, weight: .medium, design: design))
                    .foregroundStyle(textColor.opacity(0.76))
                    .lineLimit(3)
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6.5) {
                        ForEach(NotionCalendarEvent.deduplicated(events)) { event in
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 2).fill(Color(hex: event.colorHex)).frame(width: 3, height: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(event.title).font(.system(size: 11.8 * scale, weight: .semibold, design: design)).foregroundStyle(textColor).lineLimit(1)
                                    HStack(spacing: 4) {
                                        Text(event.timeLabel(use24h: use24h)).monospacedDigit()
                                        Text("•").opacity(0.45)
                                        Text(event.databaseTitle).lineLimit(1)
                                    }
                                    .font(.system(size: 10 * scale, weight: .medium, design: design))
                                    .foregroundStyle(textColor.opacity(style.secondaryTextOpacity * 0.85))
                                }
                                Spacer(minLength: 4)
                                Text(event.dayBadge(reference: Date()))
                                    .font(.system(size: 9.5 * scale, weight: .bold, design: design))
                                    .foregroundStyle(event.isHappeningNow ? .black : textColor.opacity(0.88))
                                    .padding(.horizontal, 6.5).padding(.vertical, 2)
                                    .background(event.isHappeningNow ? palette.highlight : Color.white.opacity(0.11))
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct AppleCalendarWidgetView: View {
    @ObservedObject var eventKit: EventKitProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    var body: some View {
        UnifiedCalendarListView(
            title: instance.customTitle.isEmpty ? "Apple Calendar" : instance.customTitle,
            symbol: "calendar.badge.clock",
            events: Array(eventKit.calendarEvents.prefix(max(1, instance.settings.maxEvents))),
            statusMessage: eventKit.calendarStatusMessage,
            use24h: instance.settings.use24HourClock,
            style: style,
            palette: palette
        )
    }
}

struct ICalCalendarWidgetView: View {
    @ObservedObject var ical: ICalFeedProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var urls: [String] {
        instance.settings.icalFeedURLs
            .replacingOccurrences(of: ",", with: "\n")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        let merged = urls.flatMap { ical.eventsByURL[$0] ?? [] }.sorted { $0.startDate < $1.startDate }
        let err = urls.compactMap { ical.errorsByURL[$0] }.first
        UnifiedCalendarListView(
            title: instance.customTitle.isEmpty ? "iCal Calendar" : instance.customTitle,
            symbol: "calendar.badge.plus",
            events: Array(merged.prefix(max(1, instance.settings.maxEvents))),
            statusMessage: urls.isEmpty ? "Paste any Google / iCloud / Outlook .ics URL in Inspector" : (err ?? "No upcoming events"),
            use24h: instance.settings.use24HourClock,
            style: style,
            palette: palette
        )
    }
}

struct AppleRemindersWidgetView: View {
    @ObservedObject var eventKit: EventKitProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !style.hideHeader {
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet.circle.fill").font(.system(size: 11 * scale, weight: .bold)).foregroundStyle(palette.highlight)
                    Text((instance.customTitle.isEmpty ? "APPLE REMINDERS" : instance.customTitle).uppercased())
                        .font(.system(size: 9.8 * scale, weight: .bold, design: design))
                        .tracking(0.7)
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                    Spacer()
                    Text("\(eventKit.reminders.count)").font(.system(size: 10 * scale, weight: .bold)).foregroundStyle(palette.highlight)
                }
            }
            if eventKit.reminders.isEmpty {
                Text(eventKit.remindersStatusMessage ?? "All caught up!")
                    .font(.system(size: 11.5 * scale, weight: .medium, design: design))
                    .foregroundStyle(textColor.opacity(0.76))
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(eventKit.reminders) { rem in
                            Button { eventKit.toggleReminder(identifier: rem.id) } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: rem.isCompleted ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 12.5 * scale))
                                        .foregroundStyle(Color(hex: rem.colorHex))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(rem.title).font(.system(size: 11.5 * scale, weight: .semibold, design: design)).foregroundStyle(textColor).lineLimit(1)
                                        Text(rem.listName).font(.system(size: 9.5 * scale)).foregroundStyle(textColor.opacity(0.58)).lineLimit(1)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - 6. Apple Music Widget

struct AppleMusicWidgetView: View {
    @ObservedObject var music: AppleMusicProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !style.hideHeader {
                HStack(spacing: 6) {
                    Image(systemName: "music.quarternote.3").font(.system(size: 11 * scale, weight: .bold)).foregroundStyle(Color(hex: "#FA243C"))
                    Text((instance.customTitle.isEmpty ? "APPLE MUSIC" : instance.customTitle).uppercased())
                        .font(.system(size: 9.8 * scale, weight: .bold, design: design)).tracking(0.7).foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                    Spacer()
                }
            }

            if music.isRunning && !music.trackTitle.isEmpty {
                Text(music.trackTitle)
                    .font(.system(size: 14 * scale, weight: .bold, design: design))
                    .foregroundStyle(textColor).lineLimit(1)
                Text(music.artist)
                    .font(.system(size: 11.5 * scale, weight: .medium, design: design))
                    .foregroundStyle(textColor.opacity(style.secondaryTextOpacity)).lineLimit(1)

                if music.duration > 0 {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.16))
                            Capsule().fill(Color(hex: "#FA243C")).frame(width: g.size.width * CGFloat(max(0, min(1, music.position / music.duration))))
                        }
                    }
                    .frame(height: 4)
                }

                HStack(spacing: 14) {
                    Button { music.command("previous track") } label: { Image(systemName: "backward.fill") }.buttonStyle(.plain)
                    Button { music.command("playpause") } label: {
                        Image(systemName: music.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 22 * scale))
                    }.buttonStyle(.plain)
                    Button { music.command("next track") } label: { Image(systemName: "forward.fill") }.buttonStyle(.plain)
                }
                .foregroundStyle(textColor)
            } else {
                Text("Apple Music is paused")
                    .font(.system(size: 12 * scale, weight: .semibold, design: design))
                    .foregroundStyle(textColor.opacity(0.75))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - 7. Generic Camera (Frigate Snapshot + Live RTSP/MJPEG Hard-Cropped)

struct GenericCameraWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var hub: IntegrationHubProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let isLive = hub.activeCameraWidgets.contains(instance.id)
        let frameImg = hub.cameraFramesByWidget[instance.id]
        let snap = hub.snapshotsByWidget[instance.id]

        VStack(alignment: .leading, spacing: 6) {
            if !style.hideHeader {
                HStack(spacing: 6) {
                    Circle().fill(isLive ? Color.red : Color.cyan).frame(width: 6.5, height: 6.5)
                    Text((instance.customTitle.isEmpty ? (snap?.serviceName ?? "LIVE CAMERA") : instance.customTitle).uppercased())
                        .font(.system(size: 9.8 * scale, weight: .bold, design: design))
                        .tracking(0.7)
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                        .lineLimit(1)
                    Spacer()
                    if instance.settings.serviceProvider == "rtsp" {
                        Button {
                            hub.toggleGenericCameraStream(widget: instance, urlString: instance.settings.serviceQuery)
                        } label: {
                            Text(isLive ? "Stop" : "Live")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(isLive ? .white : .black)
                                .padding(.horizontal, 8).padding(.vertical, 2.5)
                                .background(isLive ? Color.red : palette.highlight)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            GeometryReader { geo in
                ZStack {
                    Color.black.opacity(0.45)
                    if let img = frameImg {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                    } else {
                        VStack(spacing: 4) {
                            Image(systemName: "video.fill").font(.system(size: 18)).foregroundStyle(palette.highlight)
                            Text(hub.cameraStatusByWidget[instance.id] ?? snap?.statusMessage ?? snap?.subheadline ?? "No camera frame")
                                .font(.system(size: 10.5 * scale, weight: .medium))
                                .foregroundStyle(textColor.opacity(0.75))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 8)
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - 8. AI Cloud Chat Widget (OpenRouter + Balance, OpenAI, Claude, Gemini, LM Studio)

struct AICloudChatWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var hub: IntegrationHubProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette
    let isLockScreen: Bool

    @State private var draft: String = ""

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let msgs = hub.aiCloudMessagesByWidget[instance.id] ?? []
        let sending = hub.aiCloudSending.contains(instance.id)
        let balance = hub.aiCloudBalance[instance.id]
        let err = hub.aiCloudErrors[instance.id]
        let providerTitle = instance.settings.aiCloudProvider.isEmpty ? "OpenRouter" : instance.settings.aiCloudProvider.capitalized

        VStack(alignment: .leading, spacing: 7) {
            if !style.hideHeader {
                HStack(spacing: 6) {
                    Image(systemName: "brain.head.profile").font(.system(size: 11 * scale, weight: .bold)).foregroundStyle(palette.highlight)
                    Text((instance.customTitle.isEmpty ? "\(providerTitle) AI" : instance.customTitle).uppercased())
                        .font(.system(size: 9.8 * scale, weight: .bold, design: design)).tracking(0.7).foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                    Spacer()
                    if let balance, !balance.isEmpty {
                        Text(balance)
                            .font(.system(size: 9 * scale, weight: .bold, design: .monospaced))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(palette.highlight).clipShape(Capsule())
                    }
                    if !msgs.isEmpty {
                        Button { hub.clearAICloudChat(widgetID: instance.id) } label: {
                            Image(systemName: "trash").font(.system(size: 10)).foregroundStyle(textColor.opacity(0.6))
                        }.buttonStyle(.plain)
                    }
                }
            }

            if let err, !err.isEmpty {
                Text(err).font(.system(size: 10.5 * scale)).foregroundStyle(.orange).lineLimit(2)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    if msgs.isEmpty {
                        Text("Ask \(providerTitle) (\(instance.settings.aiCloudModel)) anything…")
                            .font(.system(size: 11 * scale)).foregroundStyle(textColor.opacity(0.65))
                    } else {
                        ForEach(msgs.suffix(6)) { m in
                            HStack {
                                if m.role == "user" { Spacer(minLength: 20) }
                                Text(m.content)
                                    .font(.system(size: 11 * scale, weight: m.role == "user" ? .semibold : .regular, design: design))
                                    .foregroundStyle(textColor)
                                    .padding(.horizontal, 8).padding(.vertical, 5)
                                    .background(m.role == "user" ? palette.highlight.opacity(0.24) : Color.white.opacity(0.09))
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                if m.role != "user" { Spacer(minLength: 14) }
                            }
                        }
                    }
                }
            }

            if isLockScreen {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(instance.settings.ollamaQuickPrompts, id: \.self) { chip in
                            Button {
                                hub.sendAICloudPrompt(widget: instance, prompt: chip, config: store.config)
                            } label: {
                                Text(chip).font(.system(size: 9.5 * scale, weight: .semibold))
                                    .foregroundStyle(textColor)
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(Color.white.opacity(0.14)).clipShape(Capsule())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            } else {
                HStack(spacing: 6) {
                    TextField("Prompt \(providerTitle)…", text: $draft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11 * scale))
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(Color.white.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .onSubmit { submit() }
                    Button(action: submit) {
                        if sending {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.up.circle.fill").font(.system(size: 18)).foregroundStyle(palette.highlight)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func submit() {
        let q = draft
        draft = ""
        hub.sendAICloudPrompt(widget: instance, prompt: q, config: store.config)
    }
}
