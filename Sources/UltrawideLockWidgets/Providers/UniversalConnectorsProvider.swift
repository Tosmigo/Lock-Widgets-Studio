import Foundation
import Network

// MARK: - 1. Universal Local Webhook Receiver Server (LAN + Tailscale reachable, NWListener)

public struct WebhookMetricItem: Identifiable, Equatable {
    public var id: String { key + value }
    public let key: String
    public let value: String
    public init(key: String, value: String) { self.key = key; self.value = value }
}

public struct WebhookPayload: Equatable {
    public var title: String
    public var value: String
    public var subtitle: String
    public var badge: String
    public var colorHex: String?
    public var progress: Double?
    public var metrics: [WebhookMetricItem]
    public var receivedAt: Date

    public init(
        title: String = "Webhook Ready",
        value: String = "",
        subtitle: String = "",
        badge: String = "",
        colorHex: String? = nil,
        progress: Double? = nil,
        metrics: [WebhookMetricItem] = [],
        receivedAt: Date = Date()
    ) {
        self.title = title
        self.value = value
        self.subtitle = subtitle
        self.badge = badge
        self.colorHex = colorHex
        self.progress = progress
        self.metrics = metrics
        self.receivedAt = receivedAt
    }
}

@MainActor
final class WebhookReceiverServer: ObservableObject {
    @Published var payloadsByWidget: [UUID: WebhookPayload] = [:]
    @Published var isRunning: Bool = false
    @Published var boundPort: Int = 43822
    @Published var lastError: String? = nil
    @Published var totalRequestsReceived: Int = 0

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.oscar.lockwidgetsstudio.webhook", qos: .utility)
    private var secretToken: String = ""
    private var requireAuth: Bool = false

    func start(port: Int, secretToken: String, requireAuth: Bool) {
        self.secretToken = secretToken
        self.requireAuth = requireAuth

        if isRunning && boundPort == port && listener != nil {
            return
        }
        stop()

        let clampedPort = UInt16(max(1025, min(65535, port)))
        guard let nwPort = NWEndpoint.Port(rawValue: clampedPort) else { return }

        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: nwPort)
            l.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    guard let strongSelf = self else { return }
                    switch state {
                    case .ready:
                        strongSelf.isRunning = true
                        strongSelf.boundPort = Int(clampedPort)
                        strongSelf.lastError = nil
                    case .failed(let err):
                        strongSelf.isRunning = false
                        strongSelf.lastError = err.localizedDescription
                    case .cancelled:
                        strongSelf.isRunning = false
                    default:
                        break
                    }
                }
            }
            let expectedToken = secretToken
            let authRequired = requireAuth
            l.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn, tokenExpected: expectedToken, authRequired: authRequired)
            }
            l.start(queue: queue)
            self.listener = l
        } catch {
            lastError = error.localizedDescription
            isRunning = false
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
    }

    func endpointURL(for widgetID: UUID, port: Int) -> String {
        let host = Self.localLANIP() ?? "127.0.0.1"
        return "http://\(host):\(port)/hook/\(widgetID.uuidString)"
    }

    func injectLocalTest(widgetID: UUID) {
        payloadsByWidget[widgetID] = WebhookPayload(
            title: "Webhook Connected",
            value: "200 OK",
            subtitle: "Test payload delivered cleanly",
            badge: "LIVE",
            colorHex: "#34D399",
            progress: 0.78,
            metrics: [
                WebhookMetricItem(key: "Source", value: "Local Test"),
                WebhookMetricItem(key: "Port", value: "\(boundPort)")
            ],
            receivedAt: Date()
        )
        totalRequestsReceived += 1
    }

    nonisolated private func handleConnection(_ conn: NWConnection, tokenExpected: String, authRequired: Bool) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self, let data, !data.isEmpty else {
                conn.cancel()
                return
            }
            let parsed = Self.parseHTTPRequest(data)

            if parsed.path == "/health" {
                let body = #"{"status":"ok","service":"Lock Widgets Studio Webhook"}"#
                self.sendHTTP(conn: conn, status: "200 OK", body: body)
                return
            }

            if authRequired && !tokenExpected.isEmpty {
                let authHeader = parsed.headers["authorization"] ?? ""
                let queryOK = parsed.path.contains("token=\(tokenExpected)")
                if authHeader != "Bearer \(tokenExpected)" && !queryOK {
                    self.sendHTTP(conn: conn, status: "401 Unauthorized", body: #"{"error":"Invalid Bearer token"}"#)
                    return
                }
            }

            // Route: /hook/<UUID>
            let cleanPath = parsed.path.split(separator: "?").first.map(String.init) ?? parsed.path
            let parts = cleanPath.split(separator: "/").map(String.init)
            guard parts.count >= 2, parts[0] == "hook", let widgetUUID = UUID(uuidString: parts[1]) else {
                self.sendHTTP(conn: conn, status: "404 Not Found", body: #"{"error":"Use POST /hook/<widget-uuid>"}"#)
                return
            }

            let payload = Self.parsePayload(data: parsed.body)
            DispatchQueue.main.async {
                self.payloadsByWidget[widgetUUID] = payload
                self.totalRequestsReceived += 1
            }
            self.sendHTTP(conn: conn, status: "200 OK", body: #"{"ok":true,"widget":"\#(widgetUUID.uuidString)"}"#)
        }
    }

    nonisolated private func sendHTTP(conn: NWConnection, status: String, body: String) {
        let bodyData = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        var response = Data(header.utf8)
        response.append(bodyData)
        conn.send(content: response, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    nonisolated public static func parseHTTPRequest(_ raw: Data) -> (method: String, path: String, headers: [String: String], body: Data) {
        let sep = Data("\r\n\r\n".utf8)
        let headerData: Data
        let bodyData: Data
        if let range = raw.range(of: sep) {
            headerData = raw.subdata(in: raw.startIndex..<range.lowerBound)
            bodyData = raw.subdata(in: range.upperBound..<raw.endIndex)
        } else {
            headerData = raw
            bodyData = Data()
        }
        let headerStr = String(data: headerData, encoding: .utf8) ?? ""
        let lines = headerStr.components(separatedBy: "\r\n")
        let reqParts = (lines.first ?? "").split(separator: " ").map(String.init)
        let method = reqParts.count > 0 ? reqParts[0] : "GET"
        let path = reqParts.count > 1 ? reqParts[1] : "/"

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            let kv = line.split(separator: ":", maxSplits: 1)
            if kv.count == 2 {
                headers[String(kv[0]).trimmingCharacters(in: .whitespaces).lowercased()] =
                    String(kv[1]).trimmingCharacters(in: .whitespaces)
            }
        }
        return (method, path, headers, bodyData)
    }

    /// Parses incoming JSON or plain-text webhook payloads into a clean `WebhookPayload`.
    nonisolated public static func parsePayload(data: Data) -> WebhookPayload {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let title = (obj["title"] as? String) ?? (obj["name"] as? String) ?? "Webhook Event"
            let val: String = {
                if let s = obj["value"] as? String { return s }
                if let n = obj["value"] as? NSNumber { return n.stringValue }
                if let msg = obj["message"] as? String { return msg }
                if let text = obj["text"] as? String { return text }
                return ""
            }()
            let subtitle = (obj["subtitle"] as? String) ?? (obj["description"] as? String) ?? ""
            let badge = (obj["badge"] as? String) ?? (obj["status"] as? String) ?? ""
            let color = obj["color"] as? String
            var progress: Double? = nil
            if let p = obj["progress"] as? Double {
                progress = max(0, min(1, p > 1 ? p / 100.0 : p))
            } else if let pi = obj["progress"] as? Int {
                progress = max(0, min(1, Double(pi) > 1 ? Double(pi) / 100.0 : Double(pi)))
            }
            var metrics: [WebhookMetricItem] = []
            if let dict = obj["metrics"] as? [String: Any] {
                for (k, v) in dict.sorted(by: { $0.key < $1.key }) {
                    metrics.append(WebhookMetricItem(key: k, value: "\(v)"))
                }
            }
            return WebhookPayload(
                title: title,
                value: val,
                subtitle: subtitle,
                badge: badge,
                colorHex: color,
                progress: progress,
                metrics: metrics,
                receivedAt: Date()
            )
        }

        let rawText = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return WebhookPayload(
            title: "Webhook",
            value: rawText.isEmpty ? "Ping Received" : rawText,
            subtitle: "",
            badge: "TEXT",
            receivedAt: Date()
        )
    }

    nonisolated private static func localLANIP() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var cur: UnsafeMutablePointer<ifaddrs>? = first
        while let ptr = cur {
            let flags = Int32(ptr.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0 && (flags & IFF_LOOPBACK) == 0
            if isUp, let sa = ptr.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if !ip.hasPrefix("169.254.") { return ip }
                }
            }
            cur = ptr.pointee.ifa_next
        }
        return nil
    }
}

// MARK: - 2. Generic MQTT Client Manager (TCP 1883 + TLS 8883 + JSON Path + One-Click Publish)

public struct MQTTWidgetState: Equatable {
    public var isConnected: Bool = false
    public var statusText: String = "Disconnected"
    public var lastTopic: String = ""
    public var lastValue: String = ""
    public var rawPayload: String = ""
    public var updatedAt: Date? = nil
}

@MainActor
final class GenericMQTTManager: ObservableObject {
    @Published var statesByWidget: [UUID: MQTTWidgetState] = [:]

    private var clients: [UUID: MiniMQTTClient] = [:]
    private var fingerprints: [UUID: String] = [:]

    func syncWidgets(_ widgets: [WidgetInstance]) {
        let mqttWidgets = widgets.filter { $0.kind == .mqttClient }
        let activeIDs = Set(mqttWidgets.map(\.id))

        for (id, client) in clients where !activeIDs.contains(id) {
            client.disconnect()
            clients.removeValue(forKey: id)
            fingerprints.removeValue(forKey: id)
            statesByWidget.removeValue(forKey: id)
        }

        for w in mqttWidgets {
            let s = w.settings
            let host = s.mqttBrokerHost.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty else {
                statesByWidget[w.id] = MQTTWidgetState(isConnected: false, statusText: "Set MQTT Broker Host")
                continue
            }
            let fp = "\(host):\(s.mqttBrokerPort):\(s.mqttUseTLS):\(s.mqttUsername):\(s.mqttTopic)"
            if fingerprints[w.id] == fp && clients[w.id] != nil { continue }

            clients[w.id]?.disconnect()
            fingerprints[w.id] = fp
            statesByWidget[w.id] = MQTTWidgetState(isConnected: false, statusText: "Connecting \(host)…")

            let client = MiniMQTTClient(
                host: host,
                port: UInt16(max(1, min(65535, s.mqttBrokerPort))),
                username: s.mqttUsername,
                password: s.mqttPassword,
                useTLS: s.mqttUseTLS,
                allowInsecureTLS: true
            )
            let wid = w.id
            let topic = s.mqttTopic.trimmingCharacters(in: .whitespacesAndNewlines)
            let jsonPath = s.mqttJSONPath.trimmingCharacters(in: .whitespacesAndNewlines)

            client.onConnect = { [weak self] in
                if !topic.isEmpty { client.subscribe(topic: topic) }
                Task { @MainActor in
                    var st = self?.statesByWidget[wid] ?? MQTTWidgetState()
                    st.isConnected = true
                    st.statusText = "Connected • \(topic)"
                    self?.statesByWidget[wid] = st
                }
            }
            client.onMessage = { [weak self] msg in
                let raw = String(data: msg.payload, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                var displayVal = raw
                if !jsonPath.isEmpty,
                   let obj = try? JSONSerialization.jsonObject(with: msg.payload),
                   let extracted = CustomWidgetProvider.extractJSONPath(jsonPath, from: obj) {
                    displayVal = extracted
                }
                Task { @MainActor in
                    var st = self?.statesByWidget[wid] ?? MQTTWidgetState()
                    st.isConnected = true
                    st.statusText = "Live"
                    st.lastTopic = msg.topic
                    st.rawPayload = raw
                    st.lastValue = displayVal
                    st.updatedAt = Date()
                    self?.statesByWidget[wid] = st
                }
            }
            client.onDisconnect = { [weak self] reason in
                Task { @MainActor in
                    var st = self?.statesByWidget[wid] ?? MQTTWidgetState()
                    st.isConnected = false
                    st.statusText = reason
                    self?.statesByWidget[wid] = st
                }
            }
            clients[wid] = client
            client.connect()
        }
    }

    func publish(widgetID: UUID, topic: String, payload: String) {
        let t = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        clients[widgetID]?.publish(topic: t, payload: Data(payload.utf8))
    }

    func disconnectAll() {
        for c in clients.values { c.disconnect() }
        clients.removeAll()
        fingerprints.removeAll()
    }
}

// MARK: - 3. Universal RFC 5545 iCal (.ics) Feed Parser & Provider

@MainActor
final class ICalFeedProvider: ObservableObject {
    @Published var eventsByURL: [String: [NotionCalendarEvent]] = [:]
    @Published var errorsByURL: [String: String] = [:]

    func refresh(urls: [String], maxEvents: Int = 15) async {
        let palette = ["#38BDF8", "#A78BFA", "#34D399", "#FBBF24", "#F472B6"]
        for (idx, rawURL) in urls.enumerated() {
            let clean = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, let url = URL(string: clean) else { continue }
            do {
                var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
                req.setValue("LockWidgetsStudio/3.0", forHTTPHeaderField: "User-Agent")
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    errorsByURL[clean] = "HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0)"
                    continue
                }
                let rawText = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
                let parsed = Self.parseICS(rawText, defaultColorHex: palette[idx % palette.count], referenceNow: Date())
                eventsByURL[clean] = Array(parsed.prefix(maxEvents))
                errorsByURL[clean] = nil
            } catch {
                errorsByURL[clean] = error.localizedDescription
            }
        }
    }

    /// Pure RFC 5545 `.ics` parser (handles line unfolding, UTC/TZID/floating/all-day dates, and upcoming filtering).
    nonisolated public static func parseICS(
        _ rawText: String,
        defaultColorHex: String = "#38BDF8",
        referenceNow: Date = Date(),
        horizonDays: Int = 45
    ) -> [NotionCalendarEvent] {
        // 1. Unfold folded lines (CRLF/LF followed by space or tab)
        let normalized = rawText
            .replacingOccurrences(of: "\r\n ", with: "")
            .replacingOccurrences(of: "\r\n\t", with: "")
            .replacingOccurrences(of: "\n ", with: "")
            .replacingOccurrences(of: "\n\t", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")

        let lines = normalized.components(separatedBy: "\n")
        var calName = "iCal"
        var inEvent = false
        var uid = ""
        var summary = ""
        var dtStartRaw = ""
        var dtStartParams = ""
        var dtEndRaw = ""
        var dtEndParams = ""
        var location = ""

        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: referenceNow)
        let horizon = cal.date(byAdding: .day, value: horizonDays, to: startOfToday) ?? referenceNow.addingTimeInterval(86400 * 45)
        var events: [NotionCalendarEvent] = []

        for line in lines {
            if !inEvent && line.hasPrefix("X-WR-CALNAME:") {
                calName = unescapeICS(String(line.dropFirst("X-WR-CALNAME:".count)))
            }
            if line == "BEGIN:VEVENT" {
                inEvent = true
                uid = ""; summary = ""; dtStartRaw = ""; dtStartParams = ""; dtEndRaw = ""; dtEndParams = ""; location = ""
                continue
            }
            if line == "END:VEVENT" {
                inEvent = false
                if let (startDate, isAllDay) = parseICSDate(dtStartRaw, params: dtStartParams) {
                    let endDate = dtEndRaw.isEmpty ? nil : parseICSDate(dtEndRaw, params: dtEndParams)?.0
                    let keep: Bool
                    if isAllDay {
                        let effEnd = endDate ?? startDate
                        let endOfDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: effEnd)) ?? effEnd
                        keep = endOfDay > startOfToday && startDate <= horizon
                    } else {
                        let effEnd = endDate ?? startDate.addingTimeInterval(1800)
                        keep = effEnd >= referenceNow && startDate <= horizon
                    }
                    if keep {
                        let titleText = summary.isEmpty ? "Calendar Event" : summary
                        let sourceLabel = location.isEmpty ? calName : "\(calName) • \(location)"
                        events.append(NotionCalendarEvent(
                            id: uid.isEmpty ? "\(titleText)-\(startDate.timeIntervalSince1970)" : uid,
                            title: titleText,
                            databaseTitle: sourceLabel,
                            colorHex: defaultColorHex,
                            startDate: startDate,
                            endDate: endDate,
                            isAllDay: isAllDay
                        ))
                    }
                }
                continue
            }

            guard inEvent, let colon = line.firstIndex(of: ":") else { continue }
            let left = String(line[..<colon])
            let val = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            let leftParts = left.split(separator: ";", maxSplits: 1)
            let propName = String(leftParts[0]).uppercased()
            let params = leftParts.count > 1 ? String(leftParts[1]) : ""

            switch propName {
            case "UID": uid = val
            case "SUMMARY": summary = unescapeICS(val)
            case "LOCATION": location = unescapeICS(val)
            case "DTSTART": dtStartRaw = val; dtStartParams = params
            case "DTEND": dtEndRaw = val; dtEndParams = params
            default: break
            }
        }

        events.sort { $0.startDate < $1.startDate }
        return NotionCalendarEvent.deduplicated(events)
    }

    nonisolated private static func unescapeICS(_ s: String) -> String {
        s.replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\n", with: " ")
            .replacingOccurrences(of: "\\\\", with: "\\")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func parseICSDate(_ value: String, params: String) -> (Date, Bool)? {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return nil }

        // All-day date: YYYYMMDD
        if v.count == 8 && !v.contains("T") {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = TimeZone.current
            df.dateFormat = "yyyyMMdd"
            if let d = df.date(from: v) { return (d, true) }
            return nil
        }

        // Date-time: YYYYMMDDTHHMMSS(Z)
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        if v.hasSuffix("Z") {
            df.timeZone = TimeZone(secondsFromGMT: 0)
            df.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        } else {
            // Check TZID=America/New_York etc.
            if let range = params.range(of: "TZID=") {
                let tzStr = String(params[range.upperBound...]).split(separator: ";").first.map(String.init) ?? ""
                df.timeZone = TimeZone(identifier: tzStr) ?? TimeZone.current
            } else {
                df.timeZone = TimeZone.current
            }
            df.dateFormat = "yyyyMMdd'T'HHmmss"
        }
        if let d = df.date(from: v) { return (d, false) }
        return nil
    }
}
