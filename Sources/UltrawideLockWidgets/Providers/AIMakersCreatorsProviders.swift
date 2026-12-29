import Foundation

// MARK: - Category 6: AI Cloud, Image Gen, 3D Printing & Creator Revenue

// 6A. AI Cloud Chat & Credit Balance (OpenRouter, OpenAI, Anthropic Claude, Google Gemini, LM Studio)

public enum AICloudProvider {
    public static func fetchStatusAndBalance(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.aiCloudProvider.isEmpty ? "openrouter" : widget.settings.aiCloudProvider
        let cred = config.credential(for: svc)

        switch svc {
        case "openrouter":
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "OpenRouter", symbol: "brain.head.profile", hint: "Add OpenRouter API Key in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "https://openrouter.ai/api/v1/credits",
                    headers: ["Authorization": "Bearer \(cred.apiKey)"]
                ) as? [String: Any]
                let data = obj?["data"] as? [String: Any]
                let total = data?["total_credits"] as? Double ?? 0
                let used = data?["total_usage"] as? Double ?? 0
                let remaining = max(0, total - used)
                return IntegrationCardSnapshot(serviceName: "OpenRouter", sfSymbol: "brain.head.profile", accentHex: "#A78BFA", headline: "Ready", badge: String(format: "$%.2f left", remaining))
            } catch {
                return IntegrationCardSnapshot(serviceName: "OpenRouter", sfSymbol: "brain.head.profile", accentHex: "#A78BFA", headline: "API Key Set", badge: "READY")
            }

        case "lmstudio":
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL.isEmpty ? "http://127.0.0.1:1234" : cred.baseURL)
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/v1/models") as? [String: Any]
                let models = (obj?["data"] as? [[String: Any]]) ?? []
                let firstModel = models.first?["id"] as? String ?? "Local Model"
                return IntegrationCardSnapshot(serviceName: "LM Studio", sfSymbol: "cpu.fill", accentHex: "#34D399", headline: firstModel, badge: "\(models.count) models")
            } catch {
                return .failed(service: "LM Studio", symbol: "cpu.fill", error: "LM Studio server offline at \(base)")
            }

        default:
            if cred.apiKey.isEmpty {
                return .needsSetup(service: svc.capitalized, symbol: "brain.head.profile", hint: "Add \(svc.capitalized) API Key in Settings")
            }
            return IntegrationCardSnapshot(serviceName: svc.capitalized, sfSymbol: "brain.head.profile", accentHex: "#38BDF8", headline: widget.settings.aiCloudModel, badge: "READY")
        }
    }

    public static func sendPrompt(
        widget: WidgetInstance,
        messages: [OllamaMessage],
        config: AppConfig
    ) async throws -> String {
        let svc = widget.settings.aiCloudProvider.isEmpty ? "openrouter" : widget.settings.aiCloudProvider
        let cred = config.credential(for: svc)
        let model = widget.settings.aiCloudModel.trimmingCharacters(in: .whitespacesAndNewlines)

        switch svc {
        case "anthropic":
            guard !cred.apiKey.isEmpty else { throw IntegrationHTTPError.httpStatus(401, "Missing Anthropic API key") }
            let payload: [String: Any] = [
                "model": model.isEmpty ? "claude-3-5-haiku-latest" : model,
                "max_tokens": 280,
                "system": widget.settings.ollamaSystemPrompt,
                "messages": messages.suffix(8).map { ["role": $0.role, "content": $0.content] }
            ]
            let obj = try await IntegrationHTTP.postJSON(
                url: "https://api.anthropic.com/v1/messages",
                headers: ["x-api-key": cred.apiKey, "anthropic-version": "2023-06-01"],
                jsonObject: payload,
                timeout: 25
            ) as? [String: Any]
            let content = (obj?["content"] as? [[String: Any]])?.first?["text"] as? String ?? ""
            return content.isEmpty ? "(empty response)" : content

        case "gemini":
            guard !cred.apiKey.isEmpty else { throw IntegrationHTTPError.httpStatus(401, "Missing Google Gemini API key") }
            let mdl = model.isEmpty ? "gemini-2.5-flash" : model
            let promptText = messages.last?.content ?? ""
            let payload: [String: Any] = [
                "contents": [["parts": [["text": promptText]]]]
            ]
            let obj = try await IntegrationHTTP.postJSON(
                url: "https://generativelanguage.googleapis.com/v1beta/models/\(mdl):generateContent?key=\(cred.apiKey)",
                jsonObject: payload,
                timeout: 25
            ) as? [String: Any]
            let cand = (obj?["candidates"] as? [[String: Any]])?.first
            let parts = ((cand?["content"] as? [String: Any])?["parts"] as? [[String: Any]])
            return (parts?.first?["text"] as? String) ?? "(empty response)"

        default:
            // OpenAI-compatible: OpenRouter, OpenAI, LM Studio
            let base: String
            let defaultModel: String
            var headers: [String: String] = [:]
            if svc == "lmstudio" {
                base = IntegrationHTTP.cleanBaseURL(cred.baseURL.isEmpty ? "http://127.0.0.1:1234" : cred.baseURL)
                defaultModel = "local-model"
            } else if svc == "openai" {
                guard !cred.apiKey.isEmpty else { throw IntegrationHTTPError.httpStatus(401, "Missing OpenAI API key") }
                base = "https://api.openai.com"
                defaultModel = "gpt-4o-mini"
                headers["Authorization"] = "Bearer \(cred.apiKey)"
            } else {
                guard !cred.apiKey.isEmpty else { throw IntegrationHTTPError.httpStatus(401, "Missing OpenRouter API key") }
                base = "https://openrouter.ai/api"
                defaultModel = "openai/gpt-4o-mini"
                headers["Authorization"] = "Bearer \(cred.apiKey)"
            }

            var chatMsgs: [[String: String]] = [["role": "system", "content": widget.settings.ollamaSystemPrompt]]
            for m in messages.suffix(8) { chatMsgs.append(["role": m.role, "content": m.content]) }

            let obj = try await IntegrationHTTP.postJSON(
                url: "\(base)/v1/chat/completions",
                headers: headers,
                jsonObject: ["model": model.isEmpty ? defaultModel : model, "messages": chatMsgs, "max_tokens": 300],
                timeout: 25
            ) as? [String: Any]
            let choices = obj?["choices"] as? [[String: Any]]
            let text = (choices?.first?["message"] as? [String: Any])?["content"] as? String ?? ""
            return text.isEmpty ? "(empty response)" : text
        }
    }
}

// 6B. ComfyUI & Automatic1111 Queue & VRAM Monitor

public enum ComfyUIProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "comfyui" : widget.settings.serviceProvider
        if svc == "a1111" {
            let base = IntegrationHTTP.cleanBaseURL(config.credential(for: "a1111").baseURL.isEmpty ? "http://127.0.0.1:7860" : config.credential(for: "a1111").baseURL)
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/sdapi/v1/progress?skip_current_image=true") as? [String: Any]
                let prog = obj?["progress"] as? Double ?? 0
                let eta = obj?["eta_relative"] as? Double ?? 0
                return IntegrationCardSnapshot(
                    serviceName: "Automatic1111",
                    sfSymbol: "wand.and.stars",
                    accentHex: "#EC4899",
                    headline: prog > 0 ? "\(Int(prog * 100))% Generating" : "Idle",
                    subheadline: prog > 0 ? String(format: "ETA %.0fs", eta) : base,
                    progress: prog > 0 ? prog : nil,
                    isActiveHighlight: prog > 0
                )
            } catch {
                return .failed(service: "Automatic1111", symbol: "wand.and.stars", error: error.localizedDescription)
            }
        }

        let base = IntegrationHTTP.cleanBaseURL(config.credential(for: "comfyui").baseURL.isEmpty ? "http://127.0.0.1:8188" : config.credential(for: "comfyui").baseURL)
        do {
            let qObj = try await IntegrationHTTP.getJSON(url: "\(base)/queue") as? [String: Any]
            let running = (qObj?["queue_running"] as? [Any])?.count ?? 0
            let pending = (qObj?["queue_pending"] as? [Any])?.count ?? 0
            var vramStr = "--"
            if let stats = try? await IntegrationHTTP.getJSON(url: "\(base)/system_stats") as? [String: Any],
               let devs = stats["devices"] as? [[String: Any]], let gpu = devs.first {
                let total = Double(gpu["vram_total"] as? Int64 ?? 0) / 1_073_741_824.0
                let free = Double(gpu["vram_free"] as? Int64 ?? 0) / 1_073_741_824.0
                if total > 0 { vramStr = String(format: "%.1f / %.1f GB", max(0, total - free), total) }
            }
            return IntegrationCardSnapshot(
                serviceName: "ComfyUI",
                sfSymbol: "wand.and.stars",
                accentHex: "#A855F7",
                headline: running > 0 ? "Generating (\(running) active)" : "Queue Idle",
                subheadline: "\(pending) pending • VRAM \(vramStr)",
                badge: running > 0 ? "LIVE" : "IDLE",
                isActiveHighlight: running > 0,
                metrics: [.init(label: "Running", value: "\(running)"), .init(label: "Pending", value: "\(pending)"), .init(label: "VRAM", value: vramStr)]
            )
        } catch {
            return .failed(service: "ComfyUI", symbol: "wand.and.stars", error: error.localizedDescription)
        }
    }
}

// 6C. 3D Printing & Electronics (Klipper Moonraker, OctoPrint, Prusa Connect, ESPHome)

public enum Printer3DProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.printer3DProvider.isEmpty ? "klipper" : widget.settings.printer3DProvider
        switch svc {
        case "klipper":
            let cred = config.credential(for: "klipper")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty else {
                return .needsSetup(service: "Klipper (Moonraker)", symbol: "printer.filled.and.paper", hint: "Set Moonraker URL (e.g. http://voron.local:7125) in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/printer/objects/query?print_stats&extruder&heater_bed&display_status") as? [String: Any]
                let st = ((obj?["result"] as? [String: Any])?["status"] as? [String: Any])
                let ps = st?["print_stats"] as? [String: Any]
                let state = (ps?["state"] as? String ?? "standby").uppercased()
                let file = ps?["filename"] as? String ?? ""
                let ext = (st?["extruder"] as? [String: Any])?["temperature"] as? Double ?? 0
                let bed = (st?["heater_bed"] as? [String: Any])?["temperature"] as? Double ?? 0
                let prog = (st?["display_status"] as? [String: Any])?["progress"] as? Double ?? 0
                let isPrinting = state == "PRINTING" || state == "PAUSED"
                return IntegrationCardSnapshot(
                    serviceName: "Klipper",
                    sfSymbol: "printer.filled.and.paper",
                    accentHex: isPrinting ? "#34D399" : "#60A5FA",
                    headline: file.isEmpty ? state : file,
                    subheadline: "\(Int(prog * 100))% • \(state)",
                    badge: state,
                    progress: isPrinting ? prog : nil,
                    isActiveHighlight: isPrinting,
                    metrics: [.init(label: "Nozzle", value: "\(Int(ext))°C"), .init(label: "Bed", value: "\(Int(bed))°C")],
                    rows: isPrinting ? [IntegrationRowItem(id: "klipper-ctl", title: state == "PAUSED" ? "Resume Print" : "Pause Print", badge: "ACTION", actionPayload: state == "PAUSED" ? "klipper:resume" : "klipper:pause")] : []
                )
            } catch {
                return .failed(service: "Klipper", symbol: "printer.filled.and.paper", error: error.localizedDescription)
            }

        case "octoprint":
            let cred = config.credential(for: "octoprint")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "OctoPrint", symbol: "printer.filled.and.paper", hint: "Set OctoPrint URL & API Key in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/api/job", headers: ["X-Api-Key": cred.apiKey]) as? [String: Any]
                let state = obj?["state"] as? String ?? "Operational"
                let prog = ((obj?["progress"] as? [String: Any])?["completion"] as? Double ?? 0) / 100.0
                let file = ((obj?["job"] as? [String: Any])?["file"] as? [String: Any])?["name"] as? String ?? ""
                return IntegrationCardSnapshot(
                    serviceName: "OctoPrint",
                    sfSymbol: "printer.filled.and.paper",
                    accentHex: "#22C55E",
                    headline: file.isEmpty ? state : file,
                    subheadline: "\(Int(prog * 100))% • \(state)",
                    badge: state.uppercased(),
                    progress: prog > 0 ? prog : nil,
                    isActiveHighlight: state.lowercased().contains("printing")
                )
            } catch {
                return .failed(service: "OctoPrint", symbol: "printer.filled.and.paper", error: error.localizedDescription)
            }

        case "prusaconnect":
            let cred = config.credential(for: "prusaconnect")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "PrusaLink / Connect", symbol: "printer.filled.and.paper", hint: "Set PrusaLink IP & API Key in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/api/v1/status", headers: ["X-Api-Key": cred.apiKey]) as? [String: Any]
                let pr = obj?["printer"] as? [String: Any]
                let state = pr?["state"] as? String ?? "IDLE"
                let noz = pr?["temp_nozzle"] as? Double ?? 0
                let bed = pr?["temp_bed"] as? Double ?? 0
                let prog = ((obj?["job"] as? [String: Any])?["progress"] as? Double ?? 0) / 100.0
                return IntegrationCardSnapshot(
                    serviceName: "Prusa",
                    sfSymbol: "printer.filled.and.paper",
                    accentHex: "#FA6831",
                    headline: state,
                    progress: prog > 0 ? prog : nil,
                    metrics: [.init(label: "Nozzle", value: "\(Int(noz))°C"), .init(label: "Bed", value: "\(Int(bed))°C")]
                )
            } catch {
                return .failed(service: "Prusa", symbol: "printer.filled.and.paper", error: error.localizedDescription)
            }

        case "esphome":
            let cred = config.credential(for: "esphome")
            let base = IntegrationHTTP.cleanBaseURL(widget.settings.serviceQuery.isEmpty ? cred.baseURL : widget.settings.serviceQuery)
            let sensor = cred.extra.isEmpty ? "sensor/temperature" : cred.extra
            guard !base.isEmpty else {
                return .needsSetup(service: "ESPHome", symbol: "cpu", hint: "Set ESPHome Device IP & Sensor Path in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/\(sensor)") as? [String: Any]
                let val = obj?["state"] as? String ?? "\(obj?["value"] ?? "—")"
                return IntegrationCardSnapshot(serviceName: "ESPHome", sfSymbol: "cpu", accentHex: "#38BDF8", headline: val, subheadline: sensor, badge: "LOCAL")
            } catch {
                return .failed(service: "ESPHome", symbol: "cpu", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "3D Printer", symbol: "printer.filled.and.paper", hint: "Select Klipper, OctoPrint, Prusa or ESPHome")
        }
    }

    public static func performAction(widget: WidgetInstance, payload: String, config: AppConfig) async {
        if payload == "klipper:pause" || payload == "klipper:resume" {
            let base = IntegrationHTTP.cleanBaseURL(config.credential(for: "klipper").baseURL)
            let ep = payload == "klipper:pause" ? "pause" : "resume"
            _ = try? await IntegrationHTTP.postJSON(url: "\(base)/printer/print/\(ep)", jsonObject: [:])
        }
    }
}

// 6D. Creator & Indie Maker Metrics (Stripe, YouTube Studio, Gumroad, Patreon, Shopify)

public enum CreatorMetricsProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "stripe" : widget.settings.serviceProvider
        switch svc {
        case "stripe":
            let cred = config.credential(for: "stripe")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Stripe", symbol: "dollarsign.circle.fill", hint: "Add Stripe Restricted Read-Only Key (rk_live_...) in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "https://api.stripe.com/v1/balance",
                    headers: ["Authorization": "Bearer \(cred.apiKey)"]
                ) as? [String: Any]
                let avail = (obj?["available"] as? [[String: Any]])?.first
                let pend = (obj?["pending"] as? [[String: Any]])?.first
                let aAmt = Double(avail?["amount"] as? Int ?? 0) / 100.0
                let pAmt = Double(pend?["amount"] as? Int ?? 0) / 100.0
                let cur = (avail?["currency"] as? String ?? "eur").uppercased()
                return IntegrationCardSnapshot(
                    serviceName: "Stripe Revenue",
                    sfSymbol: "dollarsign.circle.fill",
                    accentHex: "#635BFF",
                    headline: String(format: "%.2f %@", aAmt, cur),
                    subheadline: String(format: "Pending: %.2f %@", pAmt, cur),
                    badge: "LIVE",
                    metrics: [.init(label: "Available", value: String(format: "%.2f", aAmt), colorHex: "#34D399"), .init(label: "Pending", value: String(format: "%.2f", pAmt))]
                )
            } catch {
                return .failed(service: "Stripe", symbol: "dollarsign.circle.fill", error: error.localizedDescription)
            }

        case "youtube_studio":
            let cred = config.credential(for: "youtube")
            let cid = widget.settings.serviceQuery.isEmpty ? cred.extra : widget.settings.serviceQuery
            guard !cred.apiKey.isEmpty, !cid.isEmpty else {
                return .needsSetup(service: "YouTube", symbol: "play.rectangle.fill", hint: "Set YouTube Data API Key & Channel ID in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://www.googleapis.com/youtube/v3/channels?part=snippet,statistics&id=\(cid)&key=\(cred.apiKey)") as? [String: Any]
                let ch = (obj?["items"] as? [[String: Any]])?.first
                let title = (ch?["snippet"] as? [String: Any])?["title"] as? String ?? "Channel"
                let stats = ch?["statistics"] as? [String: Any]
                let subs = stats?["subscriberCount"] as? String ?? "0"
                let views = stats?["viewCount"] as? String ?? "0"
                return IntegrationCardSnapshot(
                    serviceName: title,
                    sfSymbol: "play.rectangle.fill",
                    accentHex: "#FF0000",
                    headline: "\(subs) Subscribers",
                    subheadline: "\(views) total views",
                    badge: "YT"
                )
            } catch {
                return .failed(service: "YouTube", symbol: "play.rectangle.fill", error: error.localizedDescription)
            }

        case "gumroad":
            let cred = config.credential(for: "gumroad")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Gumroad", symbol: "bag.fill", hint: "Add Gumroad Access Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://api.gumroad.com/v2/sales?access_token=\(cred.apiKey)") as? [String: Any]
                let sales = (obj?["sales"] as? [[String: Any]]) ?? []
                let sum = sales.reduce(0.0) { $0 + Double($1["price"] as? Int ?? 0) / 100.0 }
                return IntegrationCardSnapshot(serviceName: "Gumroad", sfSymbol: "bag.fill", accentHex: "#FF90E8", headline: String(format: "$%.2f", sum), subheadline: "\(sales.count) recent sales")
            } catch {
                return .failed(service: "Gumroad", symbol: "bag.fill", error: error.localizedDescription)
            }

        case "patreon":
            let cred = config.credential(for: "patreon")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Patreon", symbol: "heart.circle.fill", hint: "Add Patreon Creator Access Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "https://www.patreon.com/api/oauth2/v2/campaigns?fields[campaign]=patron_count,creation_name",
                    headers: ["Authorization": "Bearer \(cred.apiKey)"]
                ) as? [String: Any]
                let camp = (obj?["data"] as? [[String: Any]])?.first?["attributes"] as? [String: Any]
                let patrons = camp?["patron_count"] as? Int ?? 0
                return IntegrationCardSnapshot(serviceName: "Patreon", sfSymbol: "heart.circle.fill", accentHex: "#FF424D", headline: "\(patrons) Patrons", subheadline: camp?["creation_name"] as? String ?? "")
            } catch {
                return .failed(service: "Patreon", symbol: "heart.circle.fill", error: error.localizedDescription)
            }

        case "shopify":
            let cred = config.credential(for: "shopify")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL, defaultScheme: "https")
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Shopify", symbol: "cart.fill", hint: "Set Store URL & Admin Access Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "\(base)/admin/api/2024-10/orders.json?status=any&limit=10",
                    headers: ["X-Shopify-Access-Token": cred.apiKey]
                ) as? [String: Any]
                let orders = (obj?["orders"] as? [[String: Any]]) ?? []
                let sum = orders.reduce(0.0) { $0 + (Double($1["total_price"] as? String ?? "") ?? 0) }
                return IntegrationCardSnapshot(serviceName: "Shopify", sfSymbol: "cart.fill", accentHex: "#96BF48", headline: String(format: "$%.2f", sum), subheadline: "\(orders.count) recent orders")
            } catch {
                return .failed(service: "Shopify", symbol: "cart.fill", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Creator Metrics", symbol: "dollarsign.circle.fill", hint: "Configure Stripe, YouTube, Gumroad, Patreon or Shopify")
        }
    }
}
