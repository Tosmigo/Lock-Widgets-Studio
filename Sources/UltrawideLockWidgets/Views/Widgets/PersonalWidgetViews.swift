import AppKit
import Combine
import SwiftUI

// MARK: - 15. Mini Month Calendar Widget

struct MiniCalendarWidgetView: View {
    @ObservedObject var store: WidgetStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    @State private var monthOffset: Int = 0

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let cal = Calendar.current
        let baseMonth = cal.date(byAdding: .month, value: monthOffset, to: Date()) ?? Date()
        let monthTitle = Self.monthFormatter.string(from: baseMonth)
        let days = generateGridDays(for: baseMonth, calendar: cal)
        let eventDays = Set(store.calendarEvents.map { cal.startOfDay(for: $0.startDate) })

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(monthTitle)
                    .font(.system(size: 12.5 * scale, weight: .bold, design: design))
                    .foregroundStyle(textColor)
                Spacer()
                HStack(spacing: 6) {
                    Button { monthOffset -= 1 } label: {
                        Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                    }.buttonStyle(.plain)
                    if monthOffset != 0 {
                        Button("Today") { monthOffset = 0 }
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(palette.highlight)
                            .buttonStyle(.plain)
                    }
                    Button { monthOffset += 1 } label: {
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }.buttonStyle(.plain)
                }
                .foregroundStyle(textColor.opacity(0.75))
            }

            let weekdays = ["M", "T", "W", "T", "F", "S", "S"]
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, wd in
                    Text(wd)
                        .font(.system(size: 9.5 * scale, weight: .bold, design: design))
                        .foregroundStyle(textColor.opacity(0.48))
                }

                ForEach(Array(days.enumerated()), id: \.offset) { _, maybeDate in
                    if let d = maybeDate {
                        let isToday = cal.isDateInToday(d)
                        let hasEvent = eventDays.contains(cal.startOfDay(for: d))
                        VStack(spacing: 1) {
                            Text("\(cal.component(.day, from: d))")
                                .font(.system(size: 10.5 * scale, weight: isToday ? .bold : .medium, design: design))
                                .monospacedDigit()
                                .foregroundStyle(isToday ? .black : textColor.opacity(0.90))
                                .frame(width: 22, height: 20)
                                .background(isToday ? palette.highlight : Color.clear)
                                .clipShape(Circle())

                            Circle()
                                .fill(hasEvent ? palette.highlight : Color.clear)
                                .frame(width: 3.5, height: 3.5)
                        }
                    } else {
                        Color.clear.frame(height: 24)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private static let monthFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US")
        df.dateFormat = "MMMM yyyy"
        return df
    }()

    private func generateGridDays(for date: Date, calendar: Calendar) -> [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: date),
              let firstOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: date))
        else { return [] }

        // Monday-first weekday offset (1=Sun -> 6, 2=Mon -> 0, ...)
        let firstWeekday = calendar.component(.weekday, from: firstOfMonth)
        let leadingBlanks = (firstWeekday + 5) % 7

        var result: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for day in range {
            if let d = calendar.date(byAdding: .day, value: day - 1, to: firstOfMonth) {
                result.append(d)
            }
        }
        return result
    }
}

// MARK: - 16. Sticky Scratchpad Widget

struct ScratchpadWidgetView: View {
    @ObservedObject var store: WidgetStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette
    let isLockScreen: Bool

    @State private var copied: Bool = false

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "note.text")
                    .font(.system(size: 11 * scale, weight: .bold))
                    .foregroundStyle(palette.highlight)
                Text(instance.customTitle.isEmpty ? "SCRATCHPAD" : instance.customTitle.uppercased())
                    .font(.system(size: 10 * scale, weight: .bold, design: design))
                    .tracking(0.8)
                    .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(instance.settings.scratchpadText, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(copied ? palette.highlight : textColor.opacity(0.68))
                }
                .buttonStyle(.plain)
            }

            if isLockScreen {
                ScrollView(.vertical, showsIndicators: false) {
                    Text(instance.settings.scratchpadText)
                        .font(.system(size: 12 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor.opacity(0.92))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                TextEditor(
                    text: Binding(
                        get: { instance.settings.scratchpadText },
                        set: { newVal in
                            store.updateWidget(instance.id, relayout: false) {
                                $0.settings.scratchpadText = newVal
                            }
                        }
                    )
                )
                .font(.system(size: 12 * scale, weight: .medium, design: design))
                .foregroundStyle(textColor)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - 17. Multi-Countdown Grid Widget

struct MultiCountdownWidgetView: View {
    @ObservedObject var store: WidgetStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "hourglass")
                    .font(.system(size: 11 * scale, weight: .bold))
                    .foregroundStyle(palette.highlight)
                Text(instance.customTitle.isEmpty ? "COUNTDOWNS" : instance.customTitle.uppercased())
                    .font(.system(size: 10 * scale, weight: .bold, design: design))
                    .tracking(0.8)
                    .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                Spacer()
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 7) {
                    ForEach(instance.settings.multiCountdowns) { target in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(hex: target.colorHex))
                                .frame(width: 3, height: 26)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(target.title)
                                    .font(.system(size: 12 * scale, weight: .semibold, design: design))
                                    .foregroundStyle(textColor)
                                    .lineLimit(1)
                                Text(Self.dateFmt.string(from: target.targetDate))
                                    .font(.system(size: 9.5 * scale, weight: .medium, design: design))
                                    .foregroundStyle(textColor.opacity(0.55))
                            }
                            Spacer()
                            TimelineView(.periodic(from: .now, by: 30.0)) { context in
                                Text(remainingString(to: target.targetDate, now: context.date))
                                    .font(.system(size: 11.5 * scale, weight: .bold, design: design))
                                    .monospacedDigit()
                                    .foregroundStyle(Color(hex: target.colorHex))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color(hex: target.colorHex).opacity(0.16))
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private static let dateFmt: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US")
        df.dateFormat = "MMM d, yyyy"
        return df
    }()

    private func remainingString(to target: Date, now: Date) -> String {
        let diff = target.timeIntervalSince(now)
        if diff <= 0 { return "Done!" }
        let mins = Int(diff / 60)
        let d = mins / 1440
        let h = (mins % 1440) / 60
        let m = mins % 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(max(1, m))m"
    }
}

// MARK: - 18. Photo / Slideshow Frame Widget (Local Folder + Unsplash + Immich)

struct PhotoFrameWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var hub: IntegrationHubProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    @State private var loadedImage: NSImage? = nil
    @State private var imageFiles: [URL] = []
    @State private var currentIdx: Int = 0

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    private var displayedImage: NSImage? {
        if instance.settings.photoSource != "local" {
            if let url = hub.snapshotsByWidget[instance.id]?.imageURL,
               let remote = hub.remoteImagesByURL[url] {
                return remote
            }
            return nil
        }
        return loadedImage
    }

    var body: some View {
        let remoteSnap = hub.snapshotsByWidget[instance.id]
        ZStack(alignment: .bottomLeading) {
            if let img = displayedImage {
                GeometryReader { geo in
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
                .clipShape(RoundedRectangle(cornerRadius: max(4, CGFloat(style.cornerRadius) - 6), style: .continuous))
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 26))
                        .foregroundStyle(palette.highlight)
                    Text("Photo Frame")
                        .font(.system(size: 12.5 * scale, weight: .semibold, design: design))
                        .foregroundStyle(textColor)
                    Text(remoteSnap?.statusMessage ?? remoteSnap?.errorMessage ?? "Pick a local folder, Unsplash or Immich in Inspector")
                        .font(.system(size: 10.5 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor.opacity(0.60))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if instance.settings.photoShowCaption {
                let caption = !instance.customTitle.isEmpty ? instance.customTitle : (remoteSnap?.headline ?? "")
                if !caption.isEmpty {
                    Text(caption)
                        .font(.system(size: 11 * scale, weight: .semibold, design: design))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.55))
                        .clipShape(Capsule())
                        .padding(8)
                }
            }
        }
        .onAppear { reloadPhotos() }
        .onChange(of: instance.settings.photoPath) { _ in reloadPhotos() }
        .onReceive(Timer.publish(every: Double(max(5, instance.settings.photoSlideshowSeconds)), on: .main, in: .common).autoconnect()) { _ in
            if instance.settings.photoSource == "local" {
                advanceSlideshow()
            }
        }
    }

    private func reloadPhotos() {
        let path = instance.settings.photoPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            loadedImage = nil
            imageFiles = []
            return
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else {
            loadedImage = nil
            return
        }
        if isDir.boolValue {
            let exts: Set<String> = ["jpg", "jpeg", "png", "heic", "webp", "gif"]
            let urls = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil))?
                .filter { exts.contains($0.pathExtension.lowercased()) }
                .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
            imageFiles = urls
            currentIdx = 0
            loadedImage = urls.first.flatMap { NSImage(contentsOf: $0) }
        } else {
            imageFiles = [URL(fileURLWithPath: path)]
            currentIdx = 0
            loadedImage = NSImage(contentsOfFile: path)
        }
    }

    private func advanceSlideshow() {
        guard imageFiles.count > 1 else { return }
        currentIdx = (currentIdx + 1) % imageFiles.count
        loadedImage = NSImage(contentsOf: imageFiles[currentIdx])
    }
}

// MARK: - 19. Quotes & Custom Focus Banner Widget

struct QuotesBannerWidgetView: View {
    @ObservedObject var store: WidgetStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private static let builtInQuotes: [(text: String, author: String)] = [
        ("Simplicity is about subtracting the obvious and adding the meaningful.", "John Maeda"),
        ("Make it work, make it right, make it fast.", "Kent Beck"),
        ("We are what we repeatedly do. Excellence, then, is not an act, but a habit.", "Will Durant"),
        ("Focus is a matter of deciding what things you're not going to do.", "John Carmack"),
        ("Details are not the details. They make the design.", "Charles Eames"),
        ("The best way to predict the future is to invent it.", "Alan Kay")
    ]

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let dayIdx = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        let quote = instance.settings.quoteUseCustomText
            ? (instance.settings.quoteCustomText, instance.settings.quoteAuthor)
            : Self.builtInQuotes[dayIdx % Self.builtInQuotes.count]

        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "quote.opening")
                    .font(.system(size: 13 * scale, weight: .bold))
                    .foregroundStyle(palette.highlight)
                Text(quote.0)
                    .font(.system(size: 13 * scale, weight: .medium, design: design))
                    .foregroundStyle(textColor.opacity(0.94))
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(3)
            }
            if !quote.1.isEmpty {
                HStack {
                    Spacer()
                    Text("— \(quote.1)")
                        .font(.system(size: 10.5 * scale, weight: .semibold, design: design))
                        .foregroundStyle(palette.highlight.opacity(0.88))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}
