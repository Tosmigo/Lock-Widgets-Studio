import AppKit
import Foundation

struct BambuAMSTray: Identifiable, Equatable {
    let id: String
    let type: String
    let colorHex: String
    let remainPercent: Int
}

struct BambuPrinterTelemetry: Equatable {
    var serial: String
    var name: String
    var model: String
    var isConnected: Bool = false
    var statusText: String = "Connecting..."
    var gcodeState: String = "IDLE" // RUNNING, PAUSE, FINISH, FAILED, IDLE, PREPARE
    var subtaskName: String = ""
    var progressPercent: Int = 0
    var remainingMinutes: Int = 0
    var currentLayer: Int = 0
    var totalLayers: Int = 0
    var nozzleTemp: Double = 0
    var nozzleTarget: Double = 0
    var bedTemp: Double = 0
    var bedTarget: Double = 0
    var chamberTemp: Double = 0
    var chamberLightOn: Bool = false
    var speedLevel: Int = 2 // 1=Silent, 2=Std, 3=Sport, 4=Ludicrous
    var amsTrays: [BambuAMSTray] = []
    var coverImageURL: String? = nil
    var lastUpdated: Date = Date()

    var isPrinting: Bool {
        let up = gcodeState.uppercased()
        return up == "RUNNING" || up == "PREPARE" || up == "PAUSE"
    }

    var remainingFormatted: String {
        guard remainingMinutes > 0 else { return "--" }
        let h = remainingMinutes / 60
        let m = remainingMinutes % 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}

/// Manages live Bambu Lab Cloud MQTT (or optional LAN MQTT) telemetry + controls + on-demand camera streaming
/// + automatic print cover thumbnail invalidation & refresh on every new print job or state transition.
@MainActor
final class BambuLabProvider: ObservableObject {
    @Published var telemetryBySerial: [String: BambuPrinterTelemetry] = [:]
    @Published var coverImagesBySerial: [String: NSImage] = [:]
    @Published var cameraFramesBySerial: [String: NSImage] = [:]
    @Published var cameraStatusBySerial: [String: String] = [:]
    @Published var activeCameraSerials: Set<String> = []

    private var mqttClients: [String: MiniMQTTClient] = [:]
    private var cameraStreams: [String: BambuCameraStream] = [:]
    private var reconnectTasks: [String: Task<Void, Never>] = [:]
    private var sequenceID: Int = 1

    // Cover thumbnail freshness tracking
    private var activeRegion: String = "global"
    private var activeCloudToken: String = ""
    private var lastCoverURLBySerial: [String: String] = [:]
    private var lastCoverFetchAt: Date? = nil
    private var isFetchingCovers: Bool = false

    /// Pure logic helper (unit-tested) deciding whether a print thumbnail must be invalidated & re-fetched.
    nonisolated public static func shouldInvalidateCover(
        oldSubtask: String,
        newSubtask: String,
        oldState: String,
        newState: String
    ) -> Bool {
        let oldSub = oldSubtask.trimmingCharacters(in: .whitespacesAndNewlines)
        let newSub = newSubtask.trimmingCharacters(in: .whitespacesAndNewlines)
        if !newSub.isEmpty && newSub != oldSub {
            return true
        }
        let o = oldState.uppercased()
        let n = newState.uppercased()
        if o != n && (n == "PREPARE" || n == "RUNNING" || n == "FINISH") {
            return true
        }
        return false
    }

    func syncConnections(
        region: String,
        cloudToken: String,
        cloudUID: String,
        printers: [BambuPrinterConfig],
        shouldConnect: Bool
    ) {
        activeRegion = region
        activeCloudToken = cloudToken

        guard shouldConnect, !printers.isEmpty else {
            disconnectAll()
            return
        }

        let desiredSerials = Set(printers.map(\.serial))
        for (serial, client) in mqttClients where !desiredSerials.contains(serial) {
            client.disconnect()
            mqttClients.removeValue(forKey: serial)
            reconnectTasks[serial]?.cancel()
            reconnectTasks.removeValue(forKey: serial)
        }

        // Always trigger fresh cloud cover thumbnail check on sync
        Task { await refreshCoverThumbnails(force: true) }

        for printer in printers {
            if telemetryBySerial[printer.serial] == nil {
                telemetryBySerial[printer.serial] = BambuPrinterTelemetry(
                    serial: printer.serial,
                    name: printer.name,
                    model: printer.model
                )
            } else {
                telemetryBySerial[printer.serial]?.name = printer.name
                telemetryBySerial[printer.serial]?.model = printer.model
            }

            if mqttClients[printer.serial] != nil { continue }

            let useLAN = printer.preferLANMQTT && !printer.lanIP.isEmpty && !printer.accessCode.isEmpty
            let host: String
            let user: String
            let pass: String
            let insecureTLS: Bool

            if useLAN {
                host = printer.lanIP.trimmingCharacters(in: .whitespacesAndNewlines)
                user = "bblp"
                pass = printer.accessCode.trimmingCharacters(in: .whitespacesAndNewlines)
                insecureTLS = true
            } else if !cloudToken.isEmpty && !cloudUID.isEmpty {
                host = BambuCloudAuth.mqttBroker(region: region)
                user = cloudUID.hasPrefix("u_") ? cloudUID : "u_\(cloudUID)"
                pass = cloudToken
                insecureTLS = false
            } else {
                telemetryBySerial[printer.serial]?.statusText = "Sign in to Bambu Cloud in Settings"
                continue
            }

            let client = MiniMQTTClient(
                host: host,
                port: 8883,
                username: user,
                password: pass,
                useTLS: true,
                allowInsecureTLS: insecureTLS
            )

            let serial = printer.serial
            client.onConnect = { [weak self] in
                client.subscribe(topic: "device/\(serial)/report")
                let pushAll = #"{"pushing":{"sequence_id":"0","command":"pushall"}}"#
                client.publish(topic: "device/\(serial)/request", payload: Data(pushAll.utf8))
                Task { @MainActor in
                    self?.telemetryBySerial[serial]?.isConnected = true
                    self?.telemetryBySerial[serial]?.statusText = useLAN ? "LAN Connected" : "Cloud Connected"
                    await self?.refreshCoverThumbnails(force: true)
                }
            }

            client.onMessage = { [weak self] msg in
                Task { @MainActor in
                    self?.applyMQTTReport(serial: serial, data: msg.payload)
                }
            }

            client.onDisconnect = { [weak self] reason in
                Task { @MainActor in
                    guard let self else { return }
                    self.telemetryBySerial[serial]?.isConnected = false
                    self.telemetryBySerial[serial]?.statusText = "Reconnecting..."
                    self.mqttClients.removeValue(forKey: serial)
                    NSLog("[BambuLab] %@ disconnected: %@", serial, reason)
                    self.scheduleReconnect(serial: serial, region: region, cloudToken: cloudToken, cloudUID: cloudUID, printers: printers)
                }
            }

            mqttClients[serial] = client
            client.connect()
        }
    }

    /// Re-fetches the latest Bambu Cloud print cover thumbnails bypassing all HTTP caches.
    /// Automatically invoked on job start, subtask name changes, periodic active-print ticks, and manual refresh.
    func refreshCoverThumbnails(force: Bool = false) async {
        guard !activeCloudToken.isEmpty, !isFetchingCovers else { return }
        if !force, let last = lastCoverFetchAt, Date().timeIntervalSince(last) < 60 {
            return
        }
        isFetchingCovers = true
        lastCoverFetchAt = Date()
        defer { isFetchingCovers = false }

        let covers = await BambuCloudAuth.fetchLatestCoverURLs(region: activeRegion, token: activeCloudToken)
        for (serial, urlStr) in covers {
            let needsDownload = force || (lastCoverURLBySerial[serial] != urlStr) || (coverImagesBySerial[serial] == nil)
            guard needsDownload, let url = URL(string: urlStr) else { continue }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let img = NSImage(data: data) {
                lastCoverURLBySerial[serial] = urlStr
                coverImagesBySerial[serial] = img
                telemetryBySerial[serial]?.coverImageURL = urlStr
            }
        }
    }

    private func scheduleReconnect(
        serial: String,
        region: String,
        cloudToken: String,
        cloudUID: String,
        printers: [BambuPrinterConfig]
    ) {
        reconnectTasks[serial]?.cancel()
        reconnectTasks[serial] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard !Task.isCancelled else { return }
            self?.syncConnections(
                region: region,
                cloudToken: cloudToken,
                cloudUID: cloudUID,
                printers: printers,
                shouldConnect: true
            )
        }
    }

    func disconnectAll() {
        for task in reconnectTasks.values { task.cancel() }
        reconnectTasks.removeAll()
        for client in mqttClients.values { client.disconnect() }
        mqttClients.removeAll()
        stopAllCameras()
    }

    // MARK: - Commands (Pause / Resume / Chamber Light)

    func toggleChamberLight(serial: String) {
        let currentlyOn = telemetryBySerial[serial]?.chamberLightOn ?? false
        let mode = currentlyOn ? "off" : "on"
        sequenceID += 1
        let payload = """
        {"system":{"sequence_id":"\(sequenceID)","command":"ledctrl","led_node":"chamber_light","led_mode":"\(mode)","led_on_time":500,"led_off_time":500,"loop_times":0,"interval_time":0}}
        """
        mqttClients[serial]?.publish(topic: "device/\(serial)/request", payload: Data(payload.utf8))
        telemetryBySerial[serial]?.chamberLightOn = !currentlyOn
    }

    func togglePauseResume(serial: String) {
        let state = (telemetryBySerial[serial]?.gcodeState ?? "").uppercased()
        let cmd = state == "PAUSE" ? "resume" : "pause"
        sequenceID += 1
        let payload = #"{"print":{"sequence_id":"\#(sequenceID)","command":"\#(cmd)","param":""}}"#
        mqttClients[serial]?.publish(topic: "device/\(serial)/request", payload: Data(payload.utf8))
    }

    // MARK: - On-Demand Camera Toggle

    func toggleCamera(for printer: BambuPrinterConfig) {
        if activeCameraSerials.contains(printer.serial) {
            stopCamera(serial: printer.serial)
        } else {
            startCamera(for: printer)
        }
    }

    func startCamera(for printer: BambuPrinterConfig) {
        let serial = printer.serial
        activeCameraSerials.insert(serial)
        let stream = BambuCameraStream()
        stream.onFrame = { [weak self] image in
            Task { @MainActor in
                self?.cameraFramesBySerial[serial] = image
            }
        }
        stream.onStatus = { [weak self] status in
            Task { @MainActor in
                self?.cameraStatusBySerial[serial] = status
            }
        }
        cameraStreams[serial]?.stop()
        cameraStreams[serial] = stream
        stream.start(printer: printer)
    }

    func stopCamera(serial: String) {
        activeCameraSerials.remove(serial)
        cameraStreams[serial]?.stop()
        cameraStreams.removeValue(forKey: serial)
    }

    func stopAllCameras() {
        for stream in cameraStreams.values { stream.stop() }
        cameraStreams.removeAll()
        activeCameraSerials.removeAll()
    }

    // MARK: - JSON Report Parsing

    private func applyMQTTReport(serial: String, data: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let printObj = root["print"] as? [String: Any]
        else { return }

        let prev = telemetryBySerial[serial]
        var t = prev ?? BambuPrinterTelemetry(serial: serial, name: serial, model: "Bambu")
        let previousSubtask = t.subtaskName
        let previousState = t.gcodeState

        t.isConnected = true

        if let s = printObj["gcode_state"] as? String { t.gcodeState = s }
        if let sub = printObj["subtask_name"] as? String, !sub.isEmpty { t.subtaskName = sub }
        if let pct = printObj["mc_percent"] as? Int { t.progressPercent = pct }
        if let rem = printObj["mc_remaining_time"] as? Int { t.remainingMinutes = rem }
        if let lay = printObj["layer_num"] as? Int { t.currentLayer = lay }
        if let tot = printObj["total_layer_num"] as? Int { t.totalLayers = tot }
        if let nt = printObj["nozzle_temper"] as? Double { t.nozzleTemp = nt }
        if let ntt = printObj["nozzle_target_temper"] as? Double { t.nozzleTarget = ntt }
        if let bt = printObj["bed_temper"] as? Double { t.bedTemp = bt }
        if let btt = printObj["bed_target_temper"] as? Double { t.bedTarget = btt }
        if let ct = printObj["chamber_temper"] as? Double { t.chamberTemp = ct }
        if let spd = printObj["spd_lvl"] as? Int { t.speedLevel = spd }

        if let lights = printObj["lights_report"] as? [[String: Any]] {
            if let chamber = lights.first(where: { ($0["node"] as? String) == "chamber_light" }),
               let mode = chamber["mode"] as? String {
                t.chamberLightOn = (mode.lowercased() == "on")
            }
        }

        if let ams = printObj["ams"] as? [String: Any],
           let units = ams["ams"] as? [[String: Any]] {
            var trays: [BambuAMSTray] = []
            for unit in units {
                let unitID = unit["id"] as? String ?? "0"
                if let unitTrays = unit["tray"] as? [[String: Any]] {
                    for tr in unitTrays {
                        let tid = tr["id"] as? String ?? "0"
                        let fType = tr["tray_type"] as? String ?? ""
                        guard !fType.isEmpty else { continue }
                        let rawCol = (tr["tray_color"] as? String) ?? "888888FF"
                        let hex6 = String(rawCol.prefix(6))
                        let remain = tr["remain"] as? Int ?? -1
                        trays.append(BambuAMSTray(id: "\(unitID)-\(tid)", type: fType, colorHex: "#\(hex6)", remainPercent: remain))
                    }
                }
            }
            if !trays.isEmpty { t.amsTrays = trays }
        }

        t.statusText = t.gcodeState.capitalized

        // Only trigger a SwiftUI redraw when a user-visible telemetry field actually changed
        // (eliminates continuous 1Hz redraws from tiny ±0.1°C idle sensor jitter!)
        let visiblyChanged: Bool
        if let prev {
            visiblyChanged = (
                prev.isConnected != t.isConnected ||
                prev.gcodeState != t.gcodeState ||
                prev.subtaskName != t.subtaskName ||
                prev.progressPercent != t.progressPercent ||
                prev.remainingMinutes != t.remainingMinutes ||
                prev.currentLayer != t.currentLayer ||
                prev.totalLayers != t.totalLayers ||
                Int(round(prev.nozzleTemp)) != Int(round(t.nozzleTemp)) ||
                Int(round(prev.nozzleTarget)) != Int(round(t.nozzleTarget)) ||
                Int(round(prev.bedTemp)) != Int(round(t.bedTemp)) ||
                Int(round(prev.bedTarget)) != Int(round(t.bedTarget)) ||
                Int(round(prev.chamberTemp)) != Int(round(t.chamberTemp)) ||
                prev.speedLevel != t.speedLevel ||
                prev.chamberLightOn != t.chamberLightOn ||
                prev.amsTrays != t.amsTrays
            )
        } else {
            visiblyChanged = true
        }
        if visiblyChanged {
            t.lastUpdated = Date()
            telemetryBySerial[serial] = t
        }

        // Automatically invalidate & refresh the print thumbnail when a new print starts or state changes!
        let invalidated = Self.shouldInvalidateCover(
            oldSubtask: previousSubtask,
            newSubtask: t.subtaskName,
            oldState: previousState,
            newState: t.gcodeState
        )
        if invalidated {
            if !t.subtaskName.isEmpty && t.subtaskName != previousSubtask {
                // Drop stale cover from previous print immediately so old model image isn't stuck on screen
                coverImagesBySerial.removeValue(forKey: serial)
                lastCoverURLBySerial.removeValue(forKey: serial)
            }
            Task {
                // Wait 2s for Bambu Cloud's task API to index a brand-new job, then fetch fresh cover!
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await self.refreshCoverThumbnails(force: true)
            }
        } else if t.isPrinting {
            // While printing, periodically verify thumbnail freshness (e.g., if cloud task indexed slightly late)
            if lastCoverFetchAt == nil || Date().timeIntervalSince(lastCoverFetchAt!) > 90 {
                Task { await self.refreshCoverThumbnails(force: false) }
            }
        }
    }
}
