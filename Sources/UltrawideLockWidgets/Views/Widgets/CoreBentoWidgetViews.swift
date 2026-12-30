import SwiftUI

// MARK: - 1. Clock & Date Widget

struct ClockWidgetView: View {
    @ObservedObject var store: WidgetStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette
    let isLockScreen: Bool

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: instance.settings.showSeconds ? 1.0 : 15.0)) { context in
            let now = context.date
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(mainTimeString(now))
                        .font(.system(size: 44 * scale, weight: .semibold, design: design))
                        .monospacedDigit()
                        .foregroundStyle(textColor)
                        .tracking(-1.0)
                        .minimumScaleFactor(0.55)
                        .lineLimit(1)

                    if instance.settings.showSeconds {
                        Text(secondsString(now))
                            .font(.system(size: 21 * scale, weight: .semibold, design: design))
                            .monospacedDigit()
                            .foregroundStyle(palette.highlight.opacity(0.92))
                    }

                    if !instance.settings.use24HourClock {
                        Text(amPmString(now))
                            .font(.system(size: 12 * scale, weight: .bold, design: design))
                            .foregroundStyle(textColor.opacity(0.68))
                            .padding(.leading, 2)
                    }

                    Spacer(minLength: 4)

                    if isLockScreen || store.previewLockLayer {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.fill").font(.system(size: 8.5, weight: .bold))
                            Text("400").font(.system(size: 8.5, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(palette.highlight)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(palette.primary.opacity(0.24))
                        .clipShape(Capsule())
                        .overlay(Capsule().strokeBorder(palette.highlight.opacity(0.35), lineWidth: 1))
                    }
                }

                if instance.settings.showDate {
                    HStack(spacing: 6) {
                        Text(dateString(now))
                            .font(.system(size: 13 * scale, weight: .medium, design: design))
                            .foregroundStyle(textColor.opacity(style.secondaryTextOpacity + 0.12))
                            .lineLimit(1)

                        Spacer()

                        if instance.settings.showWeekNumber {
                            Text("W\(Calendar.current.component(.weekOfYear, from: now))")
                                .font(.system(size: 10.5 * scale, weight: .semibold, design: design))
                                .foregroundStyle(textColor.opacity(style.secondaryTextOpacity * 0.7))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private static let time24Formatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "HH:mm"
        return df
    }()

    private static let time12Formatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "h:mm"
        return df
    }()

    private static let secondsFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = ":ss"
        return df
    }()

    private static let amPmFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "a"
        return df
    }()

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US")
        df.dateFormat = "EEEE, MMMM d"
        return df
    }()

    private func mainTimeString(_ now: Date) -> String {
        (instance.settings.use24HourClock ? Self.time24Formatter : Self.time12Formatter).string(from: now)
    }

    private func secondsString(_ now: Date) -> String {
        Self.secondsFormatter.string(from: now)
    }

    private func amPmString(_ now: Date) -> String {
        Self.amPmFormatter.string(from: now)
    }

    private func dateString(_ now: Date) -> String {
        Self.dateFormatter.string(from: now)
    }
}

// MARK: - 2. Weather Widget (with optional 6h hourly forecast)

struct WeatherWidgetView: View {
    @ObservedObject var store: WidgetStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    private var key: String {
        WidgetStore.weatherKey(lat: instance.settings.weatherLatitude, lon: instance.settings.weatherLongitude)
    }

    var body: some View {
        let weather = store.weatherByKey[key]
        let unit = instance.settings.temperatureUnit

        VStack(alignment: .leading, spacing: 8) {
            if let w = weather {
                HStack(alignment: .center, spacing: 11) {
                    Image(systemName: w.sfSymbolName)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 28 * scale, weight: .medium))
                        .frame(width: 36, height: 36)

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(w.formattedTemp(w.temperatureC, unit: unit))
                                .font(.system(size: 27 * scale, weight: .semibold, design: design))
                                .monospacedDigit()
                                .foregroundStyle(textColor)

                            Text(w.conditionText)
                                .font(.system(size: 12.5 * scale, weight: .semibold, design: design))
                                .foregroundStyle(textColor.opacity(0.88))
                                .lineLimit(1)
                        }

                        HStack(spacing: 6) {
                            Label(instance.settings.weatherCity, systemImage: "location.fill")
                                .lineLimit(1)
                            Text("•").opacity(0.4)
                            Text("Feels \(w.formattedTemp(w.feelsLikeC, unit: unit))")
                                .monospacedDigit()
                        }
                        .font(.system(size: 11 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                    }

                    Spacer(minLength: 4)

                    VStack(alignment: .trailing, spacing: 3) {
                        HStack(spacing: 5) {
                            Text("H:\(w.formattedTemp(w.highC, unit: unit))").foregroundStyle(palette.highlight)
                            Text("L:\(w.formattedTemp(w.lowC, unit: unit))").foregroundStyle(textColor.opacity(0.72))
                        }
                        .font(.system(size: 11 * scale, weight: .semibold, design: design))
                        .monospacedDigit()

                        HStack(spacing: 5) {
                            Label("\(Int(round(w.windKmh)))", systemImage: "wind")
                            Label("\(w.humidity)%", systemImage: "drop.fill")
                        }
                        .font(.system(size: 10 * scale, weight: .medium, design: design))
                        .monospacedDigit()
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity * 0.85))
                    }
                }

                if instance.settings.showHourlyForecast && !w.hourly.isEmpty {
                    Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
                    HStack(spacing: 4) {
                        ForEach(w.hourly.prefix(6)) { pt in
                            VStack(spacing: 3) {
                                Text(pt.hourLabel.prefix(2))
                                    .font(.system(size: 9.5 * scale, weight: .semibold, design: design))
                                    .foregroundStyle(textColor.opacity(0.60))
                                Image(systemName: pt.sfSymbolName)
                                    .symbolRenderingMode(.multicolor)
                                    .font(.system(size: 13 * scale))
                                Text(w.formattedTemp(pt.temperatureC, unit: unit))
                                    .font(.system(size: 10.5 * scale, weight: .bold, design: design))
                                    .monospacedDigit()
                                    .foregroundStyle(textColor)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 22))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(instance.settings.weatherCity)
                            .font(.system(size: 13 * scale, weight: .semibold, design: design))
                            .foregroundStyle(textColor)
                        Text(store.weatherErrorsByKey[key] ?? "Loading weather...")
                            .font(.system(size: 11 * scale, weight: .medium, design: design))
                            .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                    }
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

// MARK: - 3. Notion Calendar Widget (with optional Apple Calendar & .ics seamless merge!)

struct NotionCalendarWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var eventKit: EventKitProvider
    @ObservedObject var ical: ICalFeedProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    private var mergedEvents: [NotionCalendarEvent] {
        var all = store.calendarEvents
        if instance.settings.mergeAppleAndICalIntoNotion {
            var seenIDs = Set(all.map(\.id))
            for ev in eventKit.calendarEvents where !seenIDs.contains(ev.id) {
                seenIDs.insert(ev.id)
                all.append(ev)
            }
            let urls = instance.settings.icalFeedURLs
                .replacingOccurrences(of: ",", with: "\n")
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            for u in urls {
                for ev in (ical.eventsByURL[u] ?? []) where !seenIDs.contains(ev.id) {
                    seenIDs.insert(ev.id)
                    all.append(ev)
                }
            }
            all.sort { $0.startDate < $1.startDate }
        }
        return Array(NotionCalendarEvent.deduplicated(all).prefix(max(1, instance.settings.maxEvents)))
    }

    var body: some View {
        let events = mergedEvents

        VStack(alignment: .leading, spacing: 8) {
            if !style.hideHeader {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.system(size: 11 * scale, weight: .bold))
                        .foregroundStyle(palette.highlight)
                    Text(instance.customTitle.isEmpty ? "NOTION CALENDAR" : instance.customTitle.uppercased())
                        .font(.system(size: 10 * scale, weight: .bold, design: design))
                        .tracking(0.8)
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                    Spacer()
                    if store.isRefreshingCalendar {
                        ProgressView().controlSize(.mini).scaleEffect(0.7)
                    } else if !events.isEmpty {
                        Text("\(events.count) upcoming")
                            .font(.system(size: 10 * scale, weight: .semibold, design: design))
                            .foregroundStyle(textColor.opacity(0.55))
                    }
                }
            }

            if events.isEmpty {
                HStack(spacing: 9) {
                    Image(systemName: store.config.notionToken.isEmpty ? "key.fill" : "calendar.badge.exclamationmark")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.highlight.opacity(0.85))
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(store.config.notionToken.isEmpty ? "Notion API not connected" : (store.calendarStatusMessage ?? "No upcoming events"))
                            .font(.system(size: 11.5 * scale, weight: .semibold, design: design))
                            .foregroundStyle(textColor.opacity(0.88))
                            .lineLimit(2)
                        if !store.config.notionToken.isEmpty {
                            Text(store.config.notionDatabases.isEmpty
                                 ? "Share a calendar DB in Notion (⋯ → Connections)"
                                 : "Tip: Add future dates in Notion or enable Apple Calendar / .ics URL in Inspector.")
                                .font(.system(size: 10 * scale, weight: .medium, design: design))
                                .foregroundStyle(textColor.opacity(0.60))
                                .lineLimit(2)
                        }
                    }
                }
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(events) { event in
                            HStack(alignment: .center, spacing: 9) {
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(Color(hex: event.colorHex))
                                    .frame(width: 3, height: 28)

                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text(event.title)
                                        .font(.system(size: 12 * scale, weight: .semibold, design: design))
                                        .foregroundStyle(textColor)
                                        .lineLimit(1)

                                    HStack(spacing: 5) {
                                        Text(event.timeLabel(use24h: instance.settings.use24HourClock))
                                            .monospacedDigit()
                                        Text("•").opacity(0.45)
                                        Text(event.databaseTitle).lineLimit(1)
                                    }
                                    .font(.system(size: 10.5 * scale, weight: .medium, design: design))
                                    .foregroundStyle(textColor.opacity(style.secondaryTextOpacity * 0.85))
                                }

                                Spacer(minLength: 4)

                                Text(event.dayBadge(reference: Date()))
                                    .font(.system(size: 10 * scale, weight: .bold, design: design))
                                    .monospacedDigit()
                                    .foregroundStyle(event.isHappeningNow ? .black : textColor.opacity(0.88))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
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

// MARK: - 4. To-Do & Countdown Widget

struct TodoCountdownWidgetView: View {
    @ObservedObject var store: WidgetStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.config.countdown.isEnabled {
                HStack(spacing: 7) {
                    Image(systemName: "hourglass")
                        .font(.system(size: 11 * scale, weight: .bold))
                        .foregroundStyle(palette.highlight)
                    Text(store.config.countdown.title)
                        .font(.system(size: 12 * scale, weight: .semibold, design: design))
                        .foregroundStyle(textColor)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    TimelineView(.periodic(from: .now, by: 30.0)) { context in
                        Text(countdownText(at: context.date))
                            .font(.system(size: 11 * scale, weight: .bold, design: design))
                            .monospacedDigit()
                            .foregroundStyle(palette.highlight)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(palette.primary.opacity(0.24))
                            .clipShape(Capsule())
                    }
                }
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            }

            HStack(spacing: 6) {
                Image(systemName: "checklist")
                    .font(.system(size: 11 * scale, weight: .bold))
                    .foregroundStyle(palette.highlight)
                Text("TO-DO")
                    .font(.system(size: 10 * scale, weight: .bold, design: design))
                    .tracking(0.8)
                    .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                Spacer()
                let rem = store.config.todos.filter { !$0.isCompleted }.count
                Text(rem == 0 ? "All clear" : "\(rem) left")
                    .font(.system(size: 10 * scale, weight: .semibold, design: design))
                    .foregroundStyle(textColor.opacity(0.55))
            }

            if store.config.todos.isEmpty {
                Text("No tasks — add one in the menu bar.")
                    .font(.system(size: 11.5 * scale, weight: .medium, design: design))
                    .foregroundStyle(textColor.opacity(0.58))
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(sortedTodos) { item in
                            Button {
                                store.toggleTodo(item.id)
                            } label: {
                                HStack(alignment: .center, spacing: 8) {
                                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 14 * scale, weight: .semibold))
                                        .foregroundStyle(item.isCompleted ? palette.highlight : textColor.opacity(0.58))
                                    Text(item.title)
                                        .font(.system(size: 12 * scale, weight: .medium, design: design))
                                        .strikethrough(item.isCompleted, color: textColor.opacity(0.45))
                                        .foregroundStyle(item.isCompleted ? textColor.opacity(0.45) : textColor.opacity(0.94))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var sortedTodos: [TodoItem] {
        store.config.todos.sorted { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted { return !lhs.isCompleted }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private func countdownText(at now: Date) -> String {
        let diff = store.config.countdown.targetDate.timeIntervalSince(now)
        if diff <= 0 { return "Done!" }
        let mins = Int(diff / 60)
        let d = mins / 1440
        let h = (mins % 1440) / 60
        let m = mins % 60
        if d > 0 { return "\(d)d \(h)h \(m)m" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(max(1, m))m"
    }
}

// MARK: - 5. System & Battery Vitals Bar

struct SystemStatsWidgetView: View {
    @ObservedObject var statsStore: SystemStatsStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let stats = statsStore.snapshot

        HStack(spacing: 0) {
            statColumn(
                icon: batteryIcon(stats),
                iconColor: batteryColor(stats),
                value: stats.hasBattery ? "\(stats.batteryPercent)%" : "AC",
                sublabel: stats.isCharging ? "Charging" : (stats.isPluggedIn ? "Plugged" : "Battery")
            )
            divider
            statColumn(
                icon: "cpu",
                iconColor: stats.cpuPercent > 80 ? .orange : palette.highlight,
                value: "\(Int(round(stats.cpuPercent)))%",
                sublabel: "CPU"
            )
            divider
            statColumn(
                icon: "memorychip",
                iconColor: stats.ramPercent > 85 ? .orange : palette.highlight,
                value: "\(Int(round(stats.ramPercent)))%",
                sublabel: String(format: "%.1fG", stats.ramUsedGB)
            )
            divider
            statColumn(
                icon: stats.networkConnected ? "wifi" : "wifi.slash",
                iconColor: stats.networkConnected ? palette.highlight : textColor.opacity(0.45),
                value: "↓\(stats.formattedRate(stats.downloadBytesPerSec))",
                sublabel: "↑\(stats.formattedRate(stats.uploadBytesPerSec))"
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 28).padding(.horizontal, 4)
    }

    private func statColumn(icon: String, iconColor: Color, value: String, sublabel: String) -> some View {
        VStack(spacing: 2.5) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11 * scale, weight: .semibold))
                    .foregroundStyle(iconColor)
                Text(value)
                    .font(.system(size: 12 * scale, weight: .bold, design: design))
                    .monospacedDigit()
                    .foregroundStyle(textColor)
                    .lineLimit(1)
            }
            Text(sublabel)
                .font(.system(size: 9.5 * scale, weight: .medium, design: design))
                .monospacedDigit()
                .foregroundStyle(textColor.opacity(style.secondaryTextOpacity * 0.8))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func batteryIcon(_ s: SystemStatsSnapshot) -> String {
        guard s.hasBattery else { return "powerplug.fill" }
        if s.isCharging { return "battery.100.bolt" }
        switch s.batteryPercent {
        case 85...100: return "battery.100"
        case 60..<85: return "battery.75"
        case 35..<60: return "battery.50"
        case 15..<35: return "battery.25"
        default: return "battery.0"
        }
    }

    private func batteryColor(_ s: SystemStatsSnapshot) -> Color {
        guard s.hasBattery else { return palette.highlight }
        if s.isCharging { return Color(red: 0.25, green: 0.88, blue: 0.48) }
        if s.batteryPercent <= 15 { return Color(red: 1.0, green: 0.36, blue: 0.36) }
        if s.batteryPercent <= 30 { return Color(red: 1.0, green: 0.72, blue: 0.25) }
        return palette.highlight
    }
}
