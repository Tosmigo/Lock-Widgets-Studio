import AppKit
import Foundation

// MARK: - Shared Rich Telemetry Snapshot for All 7 Integration Categories

public struct IntegrationMetricTile: Identifiable, Equatable {
    public var id: String { label + value }
    public let label: String
    public let value: String
    public let colorHex: String?

    public init(label: String, value: String, colorHex: String? = nil) {
        self.label = label
        self.value = value
        self.colorHex = colorHex
    }
}

public struct IntegrationRowItem: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let value: String
    public let badge: String
    public let colorHex: String
    public let sfSymbol: String?
    public let isChecked: Bool?
    public let actionPayload: String?
    public let openURL: String?

    public init(
        id: String = UUID().uuidString,
        title: String,
        subtitle: String = "",
        value: String = "",
        badge: String = "",
        colorHex: String = "#60A5FA",
        sfSymbol: String? = nil,
        isChecked: Bool? = nil,
        actionPayload: String? = nil,
        openURL: String? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.value = value
        self.badge = badge
        self.colorHex = colorHex
        self.sfSymbol = sfSymbol
        self.isChecked = isChecked
        self.actionPayload = actionPayload
        self.openURL = openURL
    }
}

public struct IntegrationCardSnapshot: Equatable {
    public var serviceName: String
    public var sfSymbol: String
    public var accentHex: String
    public var headline: String
    public var subheadline: String
    public var badge: String
    public var progress: Double?
    public var sparkline: [Double]
    public var metrics: [IntegrationMetricTile]
    public var rows: [IntegrationRowItem]
    public var imageURL: String?
    public var isActiveHighlight: Bool
    public var statusMessage: String?
    public var errorMessage: String?
    public var updatedAt: Date

    public init(
        serviceName: String,
        sfSymbol: String,
        accentHex: String = "#60A5FA",
        headline: String = "",
        subheadline: String = "",
        badge: String = "",
        progress: Double? = nil,
        isActiveHighlight: Bool = false,
        sparkline: [Double] = [],
        metrics: [IntegrationMetricTile] = [],
        rows: [IntegrationRowItem] = [],
        imageURL: String? = nil,
        statusMessage: String? = nil,
        errorMessage: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.serviceName = serviceName
        self.sfSymbol = sfSymbol
        self.accentHex = accentHex
        self.headline = headline
        self.subheadline = subheadline
        self.badge = badge
        self.progress = progress
        self.sparkline = sparkline
        self.metrics = metrics
        self.rows = rows
        self.imageURL = imageURL
        self.isActiveHighlight = isActiveHighlight
        self.statusMessage = statusMessage
        self.errorMessage = errorMessage
        self.updatedAt = updatedAt
    }

    public static func needsSetup(service: String, symbol: String, hint: String) -> IntegrationCardSnapshot {
        IntegrationCardSnapshot(
            serviceName: service,
            sfSymbol: symbol,
            statusMessage: hint
        )
    }

    public static func failed(service: String, symbol: String, error: String) -> IntegrationCardSnapshot {
        IntegrationCardSnapshot(
            serviceName: service,
            sfSymbol: symbol,
            errorMessage: error
        )
    }
}

// MARK: - Clean Non-Cached HTTP Helper (Shared by All Providers)

public enum IntegrationHTTPError: LocalizedError {
    case invalidURL(String)
    case httpStatus(Int, String)
    case invalidJSON

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let u): return "Invalid URL: \(u)"
        case .httpStatus(let code, let msg): return "HTTP \(code): \(msg)"
        case .invalidJSON: return "Unexpected JSON response"
        }
    }
}

public enum IntegrationHTTP {
    public static func cleanBaseURL(_ raw: String, defaultScheme: String = "http") -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if !s.isEmpty && !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "\(defaultScheme)://\(s)"
        }
        return s
    }

    public static func requestData(
        url urlString: String,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: TimeInterval = 12
    ) async throws -> (Data, Int) {
        guard let url = URL(string: urlString) else {
            throw IntegrationHTTPError.invalidURL(urlString)
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("LockWidgetsStudio/3.0", forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = body

        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else {
            let preview = String(data: data.prefix(160), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? HTTPURLResponse.localizedString(forStatusCode: code)
            throw IntegrationHTTPError.httpStatus(code, preview.isEmpty ? HTTPURLResponse.localizedString(forStatusCode: code) : preview)
        }
        return (data, code)
    }

    public static func getJSON(
        url: String,
        headers: [String: String] = [:],
        timeout: TimeInterval = 12
    ) async throws -> Any {
        let (data, _) = try await requestData(url: url, method: "GET", headers: headers, timeout: timeout)
        return try JSONSerialization.jsonObject(with: data)
    }

    public static func postJSON(
        url: String,
        headers: [String: String] = [:],
        jsonObject: Any,
        timeout: TimeInterval = 15
    ) async throws -> Any {
        var h = headers
        if h["Content-Type"] == nil { h["Content-Type"] = "application/json" }
        let body = try JSONSerialization.data(withJSONObject: jsonObject)
        let (data, _) = try await requestData(url: url, method: "POST", headers: h, body: body, timeout: timeout)
        if data.isEmpty { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) ?? [:]
    }

    public static func putJSON(
        url: String,
        headers: [String: String] = [:],
        jsonObject: Any,
        timeout: TimeInterval = 12
    ) async throws -> Any {
        var h = headers
        if h["Content-Type"] == nil { h["Content-Type"] = "application/json" }
        let body = try JSONSerialization.data(withJSONObject: jsonObject)
        let (data, _) = try await requestData(url: url, method: "PUT", headers: h, body: body, timeout: timeout)
        if data.isEmpty { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) ?? [:]
    }

    public static func basicAuthHeader(user: String, pass: String) -> String {
        let token = Data("\(user):\(pass)".utf8).base64EncodedString()
        return "Basic \(token)"
    }
}

// MARK: - Unified Integration Hub Coordinator (Lazy-Loaded Per Active Widget)

@MainActor
final class IntegrationHubProvider: ObservableObject {
    @Published var snapshotsByWidget: [UUID: IntegrationCardSnapshot] = [:]
    @Published var cameraFramesByWidget: [UUID: NSImage] = [:]
    @Published var cameraStatusByWidget: [UUID: String] = [:]
    @Published var activeCameraWidgets: Set<UUID> = []
    @Published var remoteImagesByURL: [String: NSImage] = [:]

    // Cloud AI Chat state (OpenAI / Claude / Gemini / OpenRouter / LM Studio)
    @Published var aiCloudMessagesByWidget: [UUID: [OllamaMessage]] = [:]
    @Published var aiCloudSending: Set<UUID> = []
    @Published var aiCloudBalance: [UUID: String] = [:]
    @Published var aiCloudErrors: [UUID: String] = [:]

    private var genericCameraStreams: [UUID: BambuCameraStream] = [:]

    func refresh(widget: WidgetInstance, config: AppConfig) async -> (ok: Bool, detail: String) {
        let snap: IntegrationCardSnapshot
        switch widget.kind {
        case .airQuality:
            snap = await EnvironmentProvider.fetchAirQuality(widget: widget, config: config)
        case .taskIntegration:
            snap = await TaskIntegrationsProvider.fetch(widget: widget, config: config)
        case .inboxMonitor:
            snap = await CommunicationProvider.fetch(widget: widget, config: config)
        case .photoFrame:
            snap = await PhotoIntegrationsProvider.fetch(widget: widget, config: config)
        case .commuteDelivery:
            snap = await CommuteDeliveryProvider.fetch(widget: widget, config: config)
        case .homeAssistant:
            snap = await HomeAssistantProvider.fetch(widget: widget, config: config)
        case .smartLightControl:
            snap = await SmartDeviceProvider.fetch(widget: widget, config: config)
        case .genericCamera:
            snap = await GenericCameraProvider.fetchSnapshot(widget: widget, config: config)
        case .energyEV:
            snap = await EnergyEVProvider.fetch(widget: widget, config: config)
        case .mediaServer:
            snap = await MediaServerProvider.fetch(widget: widget, config: config)
        case .entertainmentTracker:
            snap = await EntertainmentProvider.fetch(widget: widget, config: config)
        case .gamingHub:
            snap = await GamingProvider.fetch(widget: widget, config: config)
        case .marketsTicker:
            snap = await MarketsProvider.fetchStocks(widget: widget, config: config)
        case .cryptoFX:
            snap = await MarketsProvider.fetchCryptoOrFX(widget: widget, config: config)
        case .personalFinance:
            snap = await PersonalFinanceProvider.fetch(widget: widget, config: config)
        case .redditFeed:
            snap = await RedditProvider.fetch(widget: widget)
        case .sportsLive:
            snap = await SportsProvider.fetch(widget: widget)
        case .fitnessStats:
            snap = await FitnessProvider.fetch(widget: widget, config: config)
        case .habitsTracker:
            snap = await HabitsProvider.fetch(widget: widget, config: config)
        case .aiCloudChat:
            snap = await AICloudProvider.fetchStatusAndBalance(widget: widget, config: config)
            if !snap.badge.isEmpty { aiCloudBalance[widget.id] = snap.badge }
        case .comfyUIQueue:
            snap = await ComfyUIProvider.fetch(widget: widget, config: config)
        case .printer3D:
            snap = await Printer3DProvider.fetch(widget: widget, config: config)
        case .creatorMetrics:
            snap = await CreatorMetricsProvider.fetch(widget: widget, config: config)
        case .devWorkflow:
            snap = await DevWorkflowProvider.fetch(widget: widget, config: config)
        case .dockerMonitor:
            snap = await DockerProvider.fetch()
        case .serverMonitor:
            snap = await ServerMonitorProvider.fetch(widget: widget, config: config)
        case .dnsAdblock:
            snap = await HomeNetworkServicesProvider.fetchDNS(widget: widget, config: config)
        case .arrDownloads:
            snap = await HomeNetworkServicesProvider.fetchArrOrTorrent(widget: widget, config: config)
        default:
            return (true, "Handled natively")
        }

        snapshotsByWidget[widget.id] = snap

        // Preload remote image if returned (e.g. Frigate snapshot, Unsplash/Immich photo, Steam avatar)
        if let imgURL = snap.imageURL, !imgURL.isEmpty, let url = URL(string: imgURL) {
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            if widget.kind == .photoFrame && widget.settings.photoSource == "immich" {
                let key = config.credential(for: "immich").apiKey
                if !key.isEmpty { req.setValue(key, forHTTPHeaderField: "x-api-key") }
            }
            if let (data, _) = try? await URLSession.shared.data(for: req),
               let img = NSImage(data: data) {
                remoteImagesByURL[imgURL] = img
                if widget.kind == .genericCamera {
                    cameraFramesByWidget[widget.id] = img
                }
            }
        }

        if let err = snap.errorMessage, !err.isEmpty {
            return (false, err)
        }
        return (true, snap.statusMessage ?? snap.headline)
    }

    func performAction(widget: WidgetInstance, payload: String, config: AppConfig) async {
        switch widget.kind {
        case .taskIntegration:
            await TaskIntegrationsProvider.performAction(widget: widget, payload: payload, config: config)
        case .homeAssistant:
            await HomeAssistantProvider.toggleEntity(entityID: payload, config: config)
        case .smartLightControl:
            await SmartDeviceProvider.performAction(widget: widget, payload: payload, config: config)
        case .dockerMonitor:
            await DockerProvider.toggleContainer(payload: payload)
        case .printer3D:
            await Printer3DProvider.performAction(widget: widget, payload: payload, config: config)
        default:
            break
        }
        _ = await refresh(widget: widget, config: config)
    }

    // MARK: - Generic Live RTSP/MJPEG Camera Stream (Reolink, Tapo, Frigate RTSP)

    func toggleGenericCameraStream(widget: WidgetInstance, urlString: String) {
        if activeCameraWidgets.contains(widget.id) {
            stopGenericCameraStream(widgetID: widget.id)
            return
        }
        let clean = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            cameraStatusByWidget[widget.id] = "Set RTSP / MJPEG URL in Inspector"
            return
        }
        activeCameraWidgets.insert(widget.id)
        let stream = BambuCameraStream()
        let wid = widget.id
        stream.onFrame = { [weak self] img in
            Task { @MainActor in self?.cameraFramesByWidget[wid] = img }
        }
        stream.onStatus = { [weak self] st in
            Task { @MainActor in self?.cameraStatusByWidget[wid] = st }
        }
        genericCameraStreams[wid]?.stop()
        genericCameraStreams[wid] = stream
        let fakeCfg = BambuPrinterConfig(
            serial: wid.uuidString,
            name: widget.effectiveTitle,
            cameraProtocol: .customURL,
            customCameraURL: clean
        )
        stream.start(printer: fakeCfg)
    }

    func stopGenericCameraStream(widgetID: UUID) {
        activeCameraWidgets.remove(widgetID)
        genericCameraStreams[widgetID]?.stop()
        genericCameraStreams.removeValue(forKey: widgetID)
    }

    func stopAllCameraStreams() {
        for s in genericCameraStreams.values { s.stop() }
        genericCameraStreams.removeAll()
        activeCameraWidgets.removeAll()
    }

    // MARK: - Cloud AI Chat Send

    func sendAICloudPrompt(widget: WidgetInstance, prompt: String, config: AppConfig) {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !aiCloudSending.contains(widget.id) else { return }

        aiCloudSending.insert(widget.id)
        aiCloudErrors[widget.id] = nil
        var history = aiCloudMessagesByWidget[widget.id] ?? []
        history.append(OllamaMessage(role: "user", content: trimmed))
        aiCloudMessagesByWidget[widget.id] = history

        Task {
            defer { aiCloudSending.remove(widget.id) }
            do {
                let reply = try await AICloudProvider.sendPrompt(
                    widget: widget,
                    messages: history,
                    config: config
                )
                aiCloudMessagesByWidget[widget.id, default: []].append(OllamaMessage(role: "assistant", content: reply))
            } catch {
                aiCloudErrors[widget.id] = error.localizedDescription
            }
        }
    }

    func clearAICloudChat(widgetID: UUID) {
        aiCloudMessagesByWidget[widgetID] = []
        aiCloudErrors[widgetID] = nil
    }

    // MARK: - Test Connection Helper for Settings Sidebar

    func testConnection(kind: WidgetKind, serviceProvider: String, config: AppConfig) async -> (ok: Bool, message: String) {
        var temp = WidgetInstance(kind: kind, x: 0, y: 0)
        temp.settings.serviceProvider = serviceProvider
        temp.settings.aiCloudProvider = serviceProvider
        temp.settings.printer3DProvider = serviceProvider
        temp.settings.weatherProviderID = serviceProvider
        if kind == .photoFrame { temp.settings.photoSource = serviceProvider }
        let res = await refresh(widget: temp, config: config)
        let snap = snapshotsByWidget.removeValue(forKey: temp.id)
        if let err = snap?.errorMessage, !err.isEmpty {
            return (false, err)
        }
        if let status = snap?.statusMessage, !status.isEmpty, snap?.headline.isEmpty == true, snap?.rows.isEmpty == true {
            return (false, status)
        }
        return (res.ok, res.detail.isEmpty ? "Connection succeeded!" : "Connected: \(res.detail)")
    }
}
