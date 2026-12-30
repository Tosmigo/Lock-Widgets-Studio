import CoreGraphics
import Foundation

// MARK: - Responsive Screen-Aware Setup Layout Styles & Starter Packs

public enum SetupLayoutStyle: String, Codable, CaseIterable, Identifiable {
    case bottomCorners
    case leftSidebar
    case rightSidebar
    case topBottomStrips
    case blank

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .bottomCorners: return "Bottom Corners"
        case .leftSidebar: return "Left Column"
        case .rightSidebar: return "Right Column"
        case .topBottomStrips: return "Top & Bottom"
        case .blank: return "Start Blank"
        }
    }

    public var subtitle: String {
        switch self {
        case .bottomCorners: return "Balanced stacks in bottom-left & bottom-right"
        case .leftSidebar: return "Clean vertical rail along the left edge"
        case .rightSidebar: return "Clean vertical rail along the right edge"
        case .topBottomStrips: return "Open center wallpaper with top & bottom rows"
        case .blank: return "Empty canvas — place everything in Studio Mode"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .bottomCorners: return "rectangle.bottomhalf.inset.filled"
        case .leftSidebar: return "sidebar.leading"
        case .rightSidebar: return "sidebar.trailing"
        case .topBottomStrips: return "rectangle.split.1x2.fill"
        case .blank: return "square.dashed"
        }
    }
}

public struct SetupStarterPack: Identifiable, Equatable {
    public let id: String
    public let name: String
    public let tagline: String
    public let sfSymbol: String
    public let accentHex: String
    public let widgets: [WidgetKind]

    public static let allPacks: [SetupStarterPack] = [
        SetupStarterPack(
            id: "everyday",
            name: "Everyday Essentials",
            tagline: "Clock, Weather, Apple Calendar, Spotify+, To-Do & System",
            sfSymbol: "sparkles",
            accentHex: "#38BDF8",
            widgets: [.clock, .weather, .appleCalendar, .spotify, .todoCountdown, .systemStats]
        ),
        SetupStarterPack(
            id: "productivity",
            name: "Deep Productivity",
            tagline: "Clock, Notion Calendar, Reminders, Pomodoro & Scratchpad",
            sfSymbol: "calendar.badge.checkmark",
            accentHex: "#A78BFA",
            widgets: [.clock, .notionCalendar, .appleReminders, .pomodoro, .scratchpad, .worldClocks]
        ),
        SetupStarterPack(
            id: "maker_ai",
            name: "Maker, 3D & AI",
            tagline: "Bambu Lab 3D Printer, Ollama AI, Clock, Weather & Hardware",
            sfSymbol: "cube.transparent.fill",
            accentHex: "#10B981",
            widgets: [.clock, .weather, .bambuLab, .ollamaChat, .deepHardware, .systemStats]
        ),
        SetupStarterPack(
            id: "developer",
            name: "Developer & Self-Hosted",
            tagline: "GitHub/Linear, Docker, Network/Tailscale, RSS & System",
            sfSymbol: "chevron.left.forwardslash.chevron.right",
            accentHex: "#60A5FA",
            widgets: [.clock, .devWorkflow, .dockerMonitor, .networkMonitor, .rssFeed, .systemStats]
        ),
        SetupStarterPack(
            id: "smarthome",
            name: "Smart Home & IoT",
            tagline: "Home Assistant, Smart Lights, Air Quality, Solar/EV & Clock",
            sfSymbol: "house.fill",
            accentHex: "#F59E0B",
            widgets: [.clock, .weather, .airQuality, .homeAssistant, .smartLightControl, .energyEV]
        ),
        SetupStarterPack(
            id: "finance_sports",
            name: "Finance, Crypto & Sports",
            tagline: "Yahoo Stocks, CoinGecko Crypto, F1/ESPN Live & Reddit/HN",
            sfSymbol: "chart.line.uptrend.xyaxis",
            accentHex: "#34D399",
            widgets: [.clock, .weather, .marketsTicker, .cryptoFX, .sportsLive, .redditFeed]
        )
    ]
}

/// Pure, unit-testable responsive widget placement engine that automatically adapts widths,
/// heights, margins, and multi-column wrapping to ANY macOS screen size (13" Air to 5K/Ultrawide!).
public enum SetupLayoutEngine {
    public static func recommendedColumnWidth(for screenWidth: CGFloat) -> CGFloat {
        if screenWidth <= 1360 { return max(250, floor((screenWidth - 56) * 0.44)) }
        if screenWidth <= 1520 { return max(290, floor((screenWidth - 64) * 0.42)) }
        if screenWidth <= 1920 { return 348 }
        return 382
    }

    public static func generateWidgets(
        kinds: [WidgetKind],
        layoutStyle: SetupLayoutStyle,
        screens: [StudioScreenDescriptor],
        visibility: WidgetVisibility = .both,
        weatherCity: String = "Madrid",
        weatherLat: Double = 40.4168,
        weatherLon: Double = -3.7038,
        temperatureUnit: String = "C",
        defaultOllamaHostID: UUID? = nil,
        defaultBambuSerial: String = ""
    ) -> [WidgetInstance] {
        guard layoutStyle != .blank, !kinds.isEmpty, !screens.isEmpty else {
            return []
        }

        // Preserve unique order
        var orderedKinds: [WidgetKind] = []
        for k in kinds where !orderedKinds.contains(k) {
            orderedKinds.append(k)
        }

        // Distribute across selected screens cleanly (if 1 screen, all go on screen[0]; if >1, split evenly)
        var buckets: [[WidgetKind]] = Array(repeating: [], count: screens.count)
        if screens.count == 1 {
            buckets[0] = orderedKinds
        } else {
            for (idx, kind) in orderedKinds.enumerated() {
                buckets[idx % screens.count].append(kind)
            }
        }

        var result: [WidgetInstance] = []
        var zCounter = 1

        for (sIdx, screen) in screens.enumerated() {
            let screenKinds = buckets[sIdx]
            guard !screenKinds.isEmpty else { continue }

            let placed = placeOnSingleScreen(
                kinds: screenKinds,
                layoutStyle: layoutStyle,
                screen: screen,
                visibility: visibility,
                startingZ: zCounter,
                weatherCity: weatherCity,
                weatherLat: weatherLat,
                weatherLon: weatherLon,
                temperatureUnit: temperatureUnit,
                defaultOllamaHostID: defaultOllamaHostID,
                defaultBambuSerial: defaultBambuSerial
            )
            result.append(contentsOf: placed)
            zCounter += placed.count
        }

        return result
    }

    private static func placeOnSingleScreen(
        kinds: [WidgetKind],
        layoutStyle: SetupLayoutStyle,
        screen: StudioScreenDescriptor,
        visibility: WidgetVisibility,
        startingZ: Int,
        weatherCity: String,
        weatherLat: Double,
        weatherLon: Double,
        temperatureUnit: String,
        defaultOllamaHostID: UUID?,
        defaultBambuSerial: String
    ) -> [WidgetInstance] {
        let sw = max(800, screen.frame.width)
        let sh = max(600, screen.frame.height)
        let marginX: CGFloat = sw <= 1440 ? 18 : 28
        let marginBottom: CGFloat = sh <= 900 ? 22 : 28
        let marginTop: CGFloat = 44 // Leaves clean breathing room below macOS Menu Bar
        let gap: CGFloat = 10
        let colW = recommendedColumnWidth(for: sw)
        let usableH = max(240, sh - marginBottom - marginTop)

        func makeInstance(kind: WidgetKind, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, z: Int) -> WidgetInstance {
            var settings = WidgetSpecificSettings()
            settings.weatherCity = weatherCity
            settings.weatherLatitude = weatherLat
            settings.weatherLongitude = weatherLon
            settings.temperatureUnit = temperatureUnit
            if kind == .ollamaChat { settings.ollamaHostID = defaultOllamaHostID }
            if kind == .bambuLab { settings.bambuPrinterSerial = defaultBambuSerial }

            let clamped = StudioDragMath.clampLocalRect(
                CGRect(x: x, y: y, width: w, height: h),
                inside: CGSize(width: sw, height: sh)
            )
            return WidgetInstance(
                kind: kind,
                displayName: screen.name,
                x: Double(clamped.origin.x),
                y: Double(clamped.origin.y),
                width: Double(clamped.width),
                height: Double(clamped.height),
                zIndex: z,
                visibility: visibility,
                settings: settings
            )
        }

        /// Stacks a vertical column starting from `marginBottom` going upward; scales heights proportionally if column exceeds `usableH`.
        func stackColumn(columnKinds: [WidgetKind], x: CGFloat, startZ: Int) -> [WidgetInstance] {
            guard !columnKinds.isEmpty else { return [] }
            let rawHeights = columnKinds.map { $0.defaultSize.height }
            let totalGaps = gap * CGFloat(max(0, columnKinds.count - 1))
            let totalRaw = rawHeights.reduce(0, +) + totalGaps
            let scaleRatio: CGFloat = totalRaw > usableH ? max(0.68, (usableH - totalGaps) / max(1, rawHeights.reduce(0, +))) : 1.0

            // Reverse order so the first kind (e.g. Clock) sits at the TOP of the bottom-anchored stack!
            let bottomToTop = Array(columnKinds.reversed())
            var curY = marginBottom
            var out: [WidgetInstance] = []
            for (idx, k) in bottomToTop.enumerated() {
                let h = round(max(k.minimumSize.height, k.defaultSize.height * scaleRatio))
                let clampedY = min(curY, max(marginBottom, sh - marginTop - h))
                out.append(makeInstance(kind: k, x: x, y: clampedY, w: colW, h: h, z: startZ + idx))
                curY += h + gap
            }
            return out
        }

        switch layoutStyle {
        case .bottomCorners:
            let split = Int(ceil(Double(kinds.count) / 2.0))
            let leftKinds = Array(kinds.prefix(split))
            let rightKinds = Array(kinds.dropFirst(split))
            let leftX = marginX
            let rightX = max(marginX + colW + gap, sw - marginX - colW)
            let leftBoxes = stackColumn(columnKinds: leftKinds, x: leftX, startZ: startingZ)
            let rightBoxes = stackColumn(columnKinds: rightKinds, x: rightX, startZ: startingZ + leftBoxes.count)
            return leftBoxes + rightBoxes

        case .leftSidebar, .rightSidebar:
            // Pack cleanly into 1 column (or 2 adjacent columns if >4 tall widgets)
            let maxPerCol = sh >= 1000 ? 5 : 4
            let col1Kinds = Array(kinds.prefix(maxPerCol))
            let col2Kinds = Array(kinds.dropFirst(maxPerCol))
            let primaryX = (layoutStyle == .leftSidebar) ? marginX : max(marginX, sw - marginX - colW)
            let secondaryX = (layoutStyle == .leftSidebar)
                ? min(sw - marginX - colW, primaryX + colW + gap)
                : max(marginX, primaryX - colW - gap)
            let c1 = stackColumn(columnKinds: col1Kinds, x: primaryX, startZ: startingZ)
            let c2 = stackColumn(columnKinds: col2Kinds, x: secondaryX, startZ: startingZ + c1.count)
            return c1 + c2

        case .topBottomStrips:
            let split = Int(ceil(Double(kinds.count) / 2.0))
            let bottomRow = Array(kinds.prefix(split))
            let topRow = Array(kinds.dropFirst(split))
            var out: [WidgetInstance] = []
            var z = startingZ

            func placeRow(_ row: [WidgetKind], atTop: Bool) {
                guard !row.isEmpty else { return }
                let usableW = max(300, sw - marginX * 2)
                let rowGap = gap * CGFloat(max(0, row.count - 1))
                let itemW = round(min(colW, max(220, (usableW - rowGap) / CGFloat(row.count))))
                let totalW = itemW * CGFloat(row.count) + rowGap
                let startX = round(marginX + max(0, (usableW - totalW) / 2.0))
                for (i, k) in row.enumerated() {
                    let h = round(min(210, max(k.minimumSize.height, k.defaultSize.height)))
                    let x = startX + CGFloat(i) * (itemW + gap)
                    let y = atTop ? (sh - marginTop - h) : marginBottom
                    out.append(makeInstance(kind: k, x: x, y: y, w: itemW, h: h, z: z))
                    z += 1
                }
            }

            placeRow(bottomRow, atTop: false)
            placeRow(topRow, atTop: true)
            return out

        case .blank:
            return []
        }
    }
}
