import Foundation

// MARK: - Category 2: Smart Home, IoT, Cameras & Energy

// 2A. Home Assistant REST Provider (Live Sensors + Interactive Toggle Controls)

public enum HomeAssistantProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let cred = config.credential(for: "homeAssistant")
        let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
        let token = cred.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !token.isEmpty else {
            return .needsSetup(service: "Home Assistant", symbol: "house.fill", hint: "Set Home Assistant URL & Long-Lived Access Token in Settings")
        }

        let headers = ["Authorization": "Bearer \(token)"]
        let rawIDs = (widget.settings.serviceQuery.isEmpty ? cred.extra : widget.settings.serviceQuery)
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        do {
            var states: [[String: Any]] = []
            if rawIDs.isEmpty {
                let all = (try await IntegrationHTTP.getJSON(url: "\(base)/api/states", headers: headers) as? [[String: Any]]) ?? []
                states = Array(all.filter {
                    let eid = ($0["entity_id"] as? String) ?? ""
                    return eid.hasPrefix("light.") || eid.hasPrefix("switch.") || eid.hasPrefix("sensor.") || eid.hasPrefix("climate.")
                }.prefix(6))
            } else {
                for eid in rawIDs.prefix(8) {
                    if let obj = try? await IntegrationHTTP.getJSON(url: "\(base)/api/states/\(eid)", headers: headers) as? [String: Any] {
                        states.append(obj)
                    }
                }
            }

            let rows = states.compactMap { st -> IntegrationRowItem? in
                guard let eid = st["entity_id"] as? String else { return nil }
                let attrs = st["attributes"] as? [String: Any]
                let name = (attrs?["friendly_name"] as? String) ?? eid
                let val = (st["state"] as? String) ?? "—"
                let unit = (attrs?["unit_of_measurement"] as? String) ?? ""
                let toggleable = eid.hasPrefix("light.") || eid.hasPrefix("switch.") || eid.hasPrefix("fan.") || eid.hasPrefix("input_boolean.")
                let isOn = val.lowercased() == "on"
                return IntegrationRowItem(
                    id: eid,
                    title: name,
                    subtitle: eid,
                    value: unit.isEmpty ? val.capitalized : "\(val) \(unit)",
                    badge: toggleable ? (isOn ? "ON" : "OFF") : "",
                    colorHex: isOn ? "#34D399" : "#60A5FA",
                    isChecked: toggleable ? isOn : nil,
                    actionPayload: toggleable ? eid : nil
                )
            }
            let activeCount = rows.filter { $0.isChecked == true }.count
            return IntegrationCardSnapshot(
                serviceName: "Home Assistant",
                sfSymbol: "house.fill",
                accentHex: "#18BCF2",
                headline: "\(rows.count) Entities",
                subheadline: activeCount > 0 ? "\(activeCount) active" : "Connected",
                badge: "LIVE",
                isActiveHighlight: activeCount > 0,
                rows: rows
            )
        } catch {
            return .failed(service: "Home Assistant", symbol: "house.fill", error: error.localizedDescription)
        }
    }

    public static func toggleEntity(entityID: String, config: AppConfig) async {
        let cred = config.credential(for: "homeAssistant")
        let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
        guard !base.isEmpty, !cred.apiKey.isEmpty else { return }
        let domain = entityID.split(separator: ".").first.map(String.init) ?? "homeassistant"
        _ = try? await IntegrationHTTP.postJSON(
            url: "\(base)/api/services/\(domain)/toggle",
            headers: ["Authorization": "Bearer \(cred.apiKey)"],
            jsonObject: ["entity_id": entityID]
        )
    }
}

// 2B. Smart Lights, Plugs & Climate (Philips Hue, Shelly, WLED, Govee, Nanoleaf, SwitchBot, SmartThings)

public enum SmartDeviceProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "hue" : widget.settings.serviceProvider
        switch svc {
        case "hue":
            let cred = config.credential(for: "hue")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Philips Hue", symbol: "lightbulb.led.fill", hint: "Set Hue Bridge IP & API Username in Settings")
            }
            do {
                let dict = (try await IntegrationHTTP.getJSON(url: "\(base)/api/\(cred.apiKey)/lights") as? [String: [String: Any]]) ?? [:]
                let rows = dict.sorted { $0.key < $1.key }.prefix(6).map { (id, info) -> IntegrationRowItem in
                    let name = info["name"] as? String ?? "Light \(id)"
                    let state = info["state"] as? [String: Any]
                    let isOn = state?["on"] as? Bool ?? false
                    let bri = Int(round(Double(state?["bri"] as? Int ?? 0) / 254.0 * 100.0))
                    return IntegrationRowItem(id: id, title: name, value: isOn ? "\(bri)%" : "Off", badge: isOn ? "ON" : "OFF", colorHex: isOn ? "#FBBF24" : "#94A3B8", isChecked: isOn, actionPayload: "hue:\(id):\(isOn ? "0" : "1")")
                }
                let onCount = rows.filter { $0.isChecked == true }.count
                return IntegrationCardSnapshot(serviceName: "Philips Hue", sfSymbol: "lightbulb.led.fill", accentHex: "#FBBF24", headline: "\(onCount)/\(rows.count) Lights On", isActiveHighlight: onCount > 0, rows: rows)
            } catch {
                return .failed(service: "Philips Hue", symbol: "lightbulb.led.fill", error: error.localizedDescription)
            }

        case "shelly":
            let cred = config.credential(for: "shelly")
            let base = IntegrationHTTP.cleanBaseURL(widget.settings.serviceQuery.isEmpty ? cred.baseURL : widget.settings.serviceQuery)
            guard !base.isEmpty else {
                return .needsSetup(service: "Shelly", symbol: "powerplug.fill", hint: "Set Shelly local IP (e.g. 192.168.1.50) in Settings")
            }
            do {
                // Try Shelly Gen2 RPC first, fallback to Gen1 /status
                if let rpc = try? await IntegrationHTTP.getJSON(url: "\(base)/rpc/Switch.GetStatus?id=0") as? [String: Any] {
                    let isOn = rpc["output"] as? Bool ?? false
                    let watts = rpc["apower"] as? Double ?? 0
                    let volts = rpc["voltage"] as? Double ?? 0
                    return IntegrationCardSnapshot(
                        serviceName: "Shelly Relay",
                        sfSymbol: "powerplug.fill",
                        accentHex: isOn ? "#34D399" : "#94A3B8",
                        headline: String(format: "%.1f W", watts),
                        subheadline: String(format: "%.0f V • %@", volts, isOn ? "Power ON" : "Power OFF"),
                        badge: isOn ? "ON" : "OFF",
                        isActiveHighlight: isOn,
                        rows: [IntegrationRowItem(id: "shelly0", title: "Toggle Outlet", value: isOn ? "ON" : "OFF", colorHex: isOn ? "#34D399" : "#94A3B8", isChecked: isOn, actionPayload: "shelly:gen2:\(base)")]
                    )
                }
                let gen1 = try await IntegrationHTTP.getJSON(url: "\(base)/status") as? [String: Any]
                let relays = (gen1?["relays"] as? [[String: Any]]) ?? []
                let meters = (gen1?["meters"] as? [[String: Any]]) ?? []
                let isOn = relays.first?["ison"] as? Bool ?? false
                let watts = meters.first?["power"] as? Double ?? 0
                return IntegrationCardSnapshot(
                    serviceName: "Shelly",
                    sfSymbol: "powerplug.fill",
                    accentHex: isOn ? "#34D399" : "#94A3B8",
                    headline: String(format: "%.1f W", watts),
                    badge: isOn ? "ON" : "OFF",
                    isActiveHighlight: isOn,
                    rows: [IntegrationRowItem(id: "shelly1", title: "Relay 0", value: isOn ? "ON" : "OFF", colorHex: isOn ? "#34D399" : "#94A3B8", isChecked: isOn, actionPayload: "shelly:gen1:\(base)")]
                )
            } catch {
                return .failed(service: "Shelly", symbol: "powerplug.fill", error: error.localizedDescription)
            }

        case "wled":
            let cred = config.credential(for: "wled")
            let base = IntegrationHTTP.cleanBaseURL(widget.settings.serviceQuery.isEmpty ? cred.baseURL : widget.settings.serviceQuery)
            guard !base.isEmpty else {
                return .needsSetup(service: "WLED", symbol: "sparkles", hint: "Set WLED local IP in Settings → Integrations")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/json/state") as? [String: Any]
                let isOn = obj?["on"] as? Bool ?? false
                let bri = Int(round(Double(obj?["bri"] as? Int ?? 0) / 255.0 * 100.0))
                return IntegrationCardSnapshot(
                    serviceName: "WLED",
                    sfSymbol: "sparkles",
                    accentHex: "#EC4899",
                    headline: isOn ? "ON • \(bri)%" : "OFF",
                    badge: isOn ? "ACTIVE" : "OFF",
                    progress: Double(bri) / 100.0,
                    isActiveHighlight: isOn,
                    rows: [IntegrationRowItem(id: "wled", title: "Toggle WLED Strip", value: isOn ? "ON" : "OFF", colorHex: "#EC4899", isChecked: isOn, actionPayload: "wled:\(base):\(isOn ? "0" : "1")")]
                )
            } catch {
                return .failed(service: "WLED", symbol: "sparkles", error: error.localizedDescription)
            }

        case "govee":
            let cred = config.credential(for: "govee")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Govee", symbol: "light.strip.2.fill", hint: "Add Govee API Key in Settings → Integrations")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "https://developer-api.govee.com/v1/devices",
                    headers: ["Govee-API-Key": cred.apiKey]
                ) as? [String: Any]
                let devs = ((obj?["data"] as? [String: Any])?["devices"] as? [[String: Any]]) ?? []
                let rows = devs.prefix(5).map { d in
                    IntegrationRowItem(title: d["deviceName"] as? String ?? "Govee", subtitle: d["model"] as? String ?? "", colorHex: "#38BDF8")
                }
                return IntegrationCardSnapshot(serviceName: "Govee", sfSymbol: "light.strip.2.fill", accentHex: "#38BDF8", headline: "\(devs.count) Devices", rows: rows)
            } catch {
                return .failed(service: "Govee", symbol: "light.strip.2.fill", error: error.localizedDescription)
            }

        case "nanoleaf":
            let cred = config.credential(for: "nanoleaf")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Nanoleaf", symbol: "hexagon.fill", hint: "Set Nanoleaf IP:16021 & Auth Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/api/v1/\(cred.apiKey)") as? [String: Any]
                let state = obj?["state"] as? [String: Any]
                let isOn = (state?["on"] as? [String: Any])?["value"] as? Bool ?? false
                let bri = (state?["brightness"] as? [String: Any])?["value"] as? Int ?? 0
                let effect = (obj?["effects"] as? [String: Any])?["select"] as? String ?? ""
                return IntegrationCardSnapshot(
                    serviceName: "Nanoleaf",
                    sfSymbol: "hexagon.fill",
                    accentHex: "#A78BFA",
                    headline: isOn ? "\(effect) (\(bri)%)" : "OFF",
                    badge: isOn ? "ON" : "OFF",
                    isActiveHighlight: isOn,
                    rows: [IntegrationRowItem(id: "nano", title: "Toggle Panels", value: isOn ? "ON" : "OFF", colorHex: "#A78BFA", isChecked: isOn, actionPayload: "nanoleaf:\(isOn ? "0" : "1")")]
                )
            } catch {
                return .failed(service: "Nanoleaf", symbol: "hexagon.fill", error: error.localizedDescription)
            }

        case "switchbot":
            let cred = config.credential(for: "switchbot")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "SwitchBot", symbol: "switch.2", hint: "Add SwitchBot Open Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://api.switch-bot.com/v1.0/devices", headers: ["Authorization": cred.apiKey]) as? [String: Any]
                let devs = ((obj?["body"] as? [String: Any])?["deviceList"] as? [[String: Any]]) ?? []
                let rows = devs.prefix(5).map { d in
                    IntegrationRowItem(title: d["deviceName"] as? String ?? "SwitchBot", subtitle: d["deviceType"] as? String ?? "", colorHex: "#EF4444")
                }
                return IntegrationCardSnapshot(serviceName: "SwitchBot", sfSymbol: "switch.2", accentHex: "#EF4444", headline: "\(devs.count) Devices", rows: rows)
            } catch {
                return .failed(service: "SwitchBot", symbol: "switch.2", error: error.localizedDescription)
            }

        case "smartthings":
            let cred = config.credential(for: "smartthings")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "SmartThings", symbol: "homekit", hint: "Add SmartThings Personal Access Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://api.smartthings.com/v1/devices", headers: ["Authorization": "Bearer \(cred.apiKey)"]) as? [String: Any]
                let devs = (obj?["items"] as? [[String: Any]]) ?? []
                let rows = devs.prefix(5).map { d in
                    IntegrationRowItem(title: d["label"] as? String ?? d["name"] as? String ?? "Device", subtitle: d["type"] as? String ?? "", colorHex: "#15BFFF")
                }
                return IntegrationCardSnapshot(serviceName: "SmartThings", sfSymbol: "homekit", accentHex: "#15BFFF", headline: "\(devs.count) Devices", rows: rows)
            } catch {
                return .failed(service: "SmartThings", symbol: "homekit", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Smart Lights", symbol: "lightbulb.led.fill", hint: "Select Hue, Shelly, WLED, Govee, Nanoleaf, SwitchBot or SmartThings")
        }
    }

    public static func performAction(widget: WidgetInstance, payload: String, config: AppConfig) async {
        let parts = payload.split(separator: ":").map(String.init)
        if parts.first == "hue", parts.count == 3 {
            let cred = config.credential(for: "hue")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            _ = try? await IntegrationHTTP.putJSON(url: "\(base)/api/\(cred.apiKey)/lights/\(parts[1])/state", jsonObject: ["on": parts[2] == "1"])
        } else if payload.hasPrefix("shelly:gen2:") {
            let base = String(payload.dropFirst("shelly:gen2:".count))
            _ = try? await IntegrationHTTP.getJSON(url: "\(base)/rpc/Switch.Toggle?id=0")
        } else if payload.hasPrefix("shelly:gen1:") {
            let base = String(payload.dropFirst("shelly:gen1:".count))
            _ = try? await IntegrationHTTP.getJSON(url: "\(base)/relay/0?turn=toggle")
        } else if payload.hasPrefix("wled:") {
            let rest = String(payload.dropFirst("wled:".count))
            if let lastColon = rest.lastIndex(of: ":") {
                let base = String(rest[..<lastColon])
                let nextOn = String(rest[rest.index(after: lastColon)...]) == "1"
                _ = try? await IntegrationHTTP.postJSON(url: "\(base)/json/state", jsonObject: ["on": nextOn])
            }
        } else if parts.first == "nanoleaf", parts.count == 2 {
            let cred = config.credential(for: "nanoleaf")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            _ = try? await IntegrationHTTP.putJSON(url: "\(base)/api/v1/\(cred.apiKey)/state", jsonObject: ["on": ["value": parts[1] == "1"]])
        }
    }
}

// 2C. Frigate NVR & Generic Cameras

public enum GenericCameraProvider {
    public static func fetchSnapshot(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "frigate" : widget.settings.serviceProvider
        if svc == "frigate" {
            let cred = config.credential(for: "frigate")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            let cam = widget.settings.serviceQuery.isEmpty ? cred.extra : widget.settings.serviceQuery
            guard !base.isEmpty, !cam.isEmpty else {
                return .needsSetup(service: "Frigate NVR", symbol: "video.fill", hint: "Set Frigate URL in Settings & Camera Name in Inspector")
            }
            let snapURL = "\(base)/api/\(cam)/latest.jpg?h=360&t=\(Int(Date().timeIntervalSince1970))"
            return IntegrationCardSnapshot(
                serviceName: "Frigate • \(cam)",
                sfSymbol: "video.fill",
                accentHex: "#38BDF8",
                headline: cam,
                badge: "SNAPSHOT",
                imageURL: snapURL
            )
        }
        let rtsp = widget.settings.serviceQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return IntegrationCardSnapshot(
            serviceName: "Live Camera",
            sfSymbol: "video.fill",
            accentHex: "#34D399",
            headline: rtsp.isEmpty ? "Set RTSP / MJPEG URL" : "Stream Ready",
            subheadline: rtsp.isEmpty ? "Configure URL in Inspector" : "Click Live button to stream",
            badge: "RTSP"
        )
    }
}

// 2D. Energy, Solar & EVs (Enphase, SolarEdge, Octopus Energy, Tesla, Emporia)

public enum EnergyEVProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "enphase" : widget.settings.serviceProvider
        switch svc {
        case "enphase":
            let cred = config.credential(for: "enphase")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty else {
                return .needsSetup(service: "Enphase Solar", symbol: "sun.max.fill", hint: "Set Enphase Envoy local URL (+ JWT token if v7) in Settings")
            }
            var headers: [String: String] = [:]
            if !cred.apiKey.isEmpty { headers["Authorization"] = "Bearer \(cred.apiKey)" }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/api/v1/production", headers: headers) as? [String: Any]
                let watts = obj?["wattsNow"] as? Double ?? Double(obj?["wattsNow"] as? Int ?? 0)
                let whToday = obj?["wattHoursToday"] as? Double ?? Double(obj?["wattHoursToday"] as? Int ?? 0)
                return IntegrationCardSnapshot(
                    serviceName: "Enphase Solar",
                    sfSymbol: "sun.max.fill",
                    accentHex: "#FBBF24",
                    headline: String(format: "%.2f kW", watts / 1000.0),
                    subheadline: String(format: "%.1f kWh generated today", whToday / 1000.0),
                    badge: "SOLAR",
                    metrics: [.init(label: "Now", value: "\(Int(watts)) W", colorHex: "#FBBF24"), .init(label: "Today", value: String(format: "%.1f kWh", whToday / 1000.0))]
                )
            } catch {
                return .failed(service: "Enphase", symbol: "sun.max.fill", error: error.localizedDescription)
            }

        case "solaredge":
            let cred = config.credential(for: "solaredge")
            guard !cred.apiKey.isEmpty, !cred.extra.isEmpty else {
                return .needsSetup(service: "SolarEdge", symbol: "sun.max.fill", hint: "Set SolarEdge API Key & Site ID in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://monitoringapi.solaredge.com/site/\(cred.extra)/overview?api_key=\(cred.apiKey)") as? [String: Any]
                let ov = obj?["overview"] as? [String: Any]
                let watts = (ov?["currentPower"] as? [String: Any])?["power"] as? Double ?? 0
                let dayWh = (ov?["lastDayData"] as? [String: Any])?["energy"] as? Double ?? 0
                return IntegrationCardSnapshot(serviceName: "SolarEdge", sfSymbol: "sun.max.fill", accentHex: "#F59E0B", headline: String(format: "%.2f kW", watts / 1000.0), subheadline: String(format: "%.1f kWh today", dayWh / 1000.0))
            } catch {
                return .failed(service: "SolarEdge", symbol: "sun.max.fill", error: error.localizedDescription)
            }

        case "octopus":
            let cred = config.credential(for: "octopus")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Octopus Energy", symbol: "bolt.fill", hint: "Add Octopus API Key & Tariff URL in Settings")
            }
            let url = cred.baseURL.isEmpty
                ? "https://api.octopus.energy/v1/products/AGILE-FLEX-22-11-25/electricity-tariffs/E-1R-AGILE-FLEX-22-11-25-C/standard-unit-rates/?page_size=4"
                : cred.baseURL
            do {
                let obj = try await IntegrationHTTP.getJSON(url: url, headers: ["Authorization": IntegrationHTTP.basicAuthHeader(user: cred.apiKey, pass: "")]) as? [String: Any]
                let results = (obj?["results"] as? [[String: Any]]) ?? []
                let rate = results.first?["value_inc_vat"] as? Double ?? 0
                return IntegrationCardSnapshot(serviceName: "Octopus Energy", sfSymbol: "bolt.fill", accentHex: "#EC4899", headline: String(format: "%.1f p/kWh", rate), subheadline: "Current live unit tariff", badge: "LIVE")
            } catch {
                return .failed(service: "Octopus Energy", symbol: "bolt.fill", error: error.localizedDescription)
            }

        case "tesla":
            let cred = config.credential(for: "tesla")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Tesla", symbol: "bolt.car.fill", hint: "Add Tesla Fleet/Owner Bearer Token & Vehicle ID in Settings")
            }
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL.isEmpty ? "https://fleet-api.prd.na.vn.cloud.tesla.com" : cred.baseURL, defaultScheme: "https")
            let vid = cred.extra
            do {
                let url = vid.isEmpty ? "\(base)/api/1/vehicles" : "\(base)/api/1/vehicles/\(vid)/vehicle_data"
                let obj = try await IntegrationHTTP.getJSON(url: url, headers: ["Authorization": "Bearer \(cred.apiKey)"]) as? [String: Any]
                if let resp = obj?["response"] as? [String: Any],
                   let charge = resp["charge_state"] as? [String: Any] {
                    let level = charge["battery_level"] as? Int ?? 0
                    let range = charge["battery_range"] as? Double ?? 0
                    let state = charge["charging_state"] as? String ?? "Parked"
                    return IntegrationCardSnapshot(
                        serviceName: resp["display_name"] as? String ?? "Tesla",
                        sfSymbol: "bolt.car.fill",
                        accentHex: "#34D399",
                        headline: "\(level)% Battery",
                        subheadline: String(format: "%.0f mi range • %@", range, state),
                        badge: state.uppercased(),
                        progress: Double(level) / 100.0,
                        isActiveHighlight: state.lowercased() == "charging"
                    )
                }
                return IntegrationCardSnapshot(serviceName: "Tesla", sfSymbol: "bolt.car.fill", headline: "Connected", subheadline: "Set Vehicle ID in Settings for live SoC")
            } catch {
                return .failed(service: "Tesla", symbol: "bolt.car.fill", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Energy & EV", symbol: "bolt.car.fill", hint: "Configure Enphase, SolarEdge, Octopus or Tesla in Settings")
        }
    }
}
