import AppKit
import EventKit
import Foundation

// MARK: - Category 1: Everyday Essentials & Productivity

// 1A. Native macOS EventKit Provider (Apple Calendar [iCloud/Google/Outlook] + Apple Reminders)

public struct AppleReminderItem: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let listName: String
    public let colorHex: String
    public let dueDate: Date?
    public let isCompleted: Bool
}

@MainActor
final class EventKitProvider: ObservableObject {
    @Published var calendarEvents: [NotionCalendarEvent] = []
    @Published var reminders: [AppleReminderItem] = []
    @Published var calendarAccessGranted: Bool = false
    @Published var remindersAccessGranted: Bool = false
    @Published var calendarStatusMessage: String? = nil
    @Published var remindersStatusMessage: String? = nil

    private let eventStore = EKEventStore()

    func refreshCalendar(maxEvents: Int = 12) async {
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .notDetermined {
            let granted: Bool = await withCheckedContinuation { cont in
                eventStore.requestAccess(to: .event) { ok, _ in cont.resume(returning: ok) }
            }
            calendarAccessGranted = granted
            if !granted {
                calendarStatusMessage = "Grant Calendar permission in System Settings → Privacy"
                return
            }
        } else if status == .denied || status == .restricted {
            calendarAccessGranted = false
            calendarStatusMessage = "Calendar access denied in System Settings"
            return
        } else {
            calendarAccessGranted = true
        }

        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 30, to: start) ?? now.addingTimeInterval(86400 * 30)
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: nil)
        let ekEvents = eventStore.events(matching: predicate)
            .filter { $0.endDate >= now || ($0.isAllDay && Calendar.current.isDateInToday($0.startDate)) }
            .sorted { $0.startDate < $1.startDate }

        let rawMapped: [NotionCalendarEvent] = ekEvents.prefix(max(1, maxEvents)).map { ev in
            let hex = Self.nsColorHex(ev.calendar.color) ?? "#60A5FA"
            // Recurring EKEvents share identical `eventIdentifier`; include startDate timestamp for strict uniqueness!
            let baseID = ev.eventIdentifier ?? ev.calendarItemIdentifier
            let uniqueID = "\(baseID)#\(Int(ev.startDate.timeIntervalSince1970))"
            return NotionCalendarEvent(
                id: uniqueID,
                title: ev.title ?? "Calendar Event",
                databaseTitle: ev.calendar.title,
                colorHex: hex,
                startDate: ev.startDate,
                endDate: ev.endDate,
                isAllDay: ev.isAllDay
            )
        }
        let mapped = NotionCalendarEvent.deduplicated(rawMapped)
        if calendarEvents != mapped {
            calendarEvents = mapped
        }
        let nextMsg = mapped.isEmpty ? "No upcoming macOS Calendar events" : nil
        if calendarStatusMessage != nextMsg {
            calendarStatusMessage = nextMsg
        }
    }

    func refreshReminders(maxItems: Int = 10) async {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if status == .notDetermined {
            let granted: Bool = await withCheckedContinuation { cont in
                eventStore.requestAccess(to: .reminder) { ok, _ in cont.resume(returning: ok) }
            }
            remindersAccessGranted = granted
            if !granted {
                remindersStatusMessage = "Grant Reminders permission in System Settings → Privacy"
                return
            }
        } else if status == .denied || status == .restricted {
            remindersAccessGranted = false
            remindersStatusMessage = "Reminders access denied in System Settings"
            return
        } else {
            remindersAccessGranted = true
        }

        let predicate = eventStore.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let fetched: [EKReminder] = await withCheckedContinuation { cont in
            eventStore.fetchReminders(matching: predicate) { list in
                cont.resume(returning: list ?? [])
            }
        }
        let sorted = fetched.sorted { lhs, rhs in
            let d1 = lhs.dueDateComponents?.date ?? .distantFuture
            let d2 = rhs.dueDateComponents?.date ?? .distantFuture
            return d1 < d2
        }
        reminders = sorted.prefix(maxItems).map { rem in
            AppleReminderItem(
                id: rem.calendarItemIdentifier,
                title: rem.title ?? "Reminder",
                listName: rem.calendar.title,
                colorHex: Self.nsColorHex(rem.calendar.color) ?? "#34D399",
                dueDate: rem.dueDateComponents?.date,
                isCompleted: rem.isCompleted
            )
        }
        remindersStatusMessage = reminders.isEmpty ? "All caught up!" : nil
    }

    func toggleReminder(identifier: String) {
        guard let rem = eventStore.calendarItem(withIdentifier: identifier) as? EKReminder else { return }
        rem.isCompleted.toggle()
        try? eventStore.save(rem, commit: true)
        Task { await refreshReminders() }
    }

    private static func nsColorHex(_ color: NSColor?) -> String? {
        guard let c = color?.usingColorSpace(.sRGB) else { return nil }
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}

// 1B. Environment & Air Quality Provider (Open-Meteo AQI/Pollen Free + IQAir API)

public enum EnvironmentProvider {
    public struct AQISummary: Equatable {
        public let europeanAQI: Int
        public let usAQI: Int
        public let pm25: Double
        public let pm10: Double
        public let uvIndex: Double
        public let grassPollen: Double
        public let rating: String
        public let colorHex: String
    }

    public static func parseOpenMeteoAQI(_ json: [String: Any]) -> AQISummary? {
        guard let cur = json["current"] as? [String: Any] else { return nil }
        let eu = cur["european_aqi"] as? Int ?? Int(cur["european_aqi"] as? Double ?? 0)
        let us = cur["us_aqi"] as? Int ?? Int(cur["us_aqi"] as? Double ?? 0)
        let pm25 = cur["pm2_5"] as? Double ?? 0
        let pm10 = cur["pm10"] as? Double ?? 0
        let uv = cur["uv_index"] as? Double ?? 0
        let pollen = cur["grass_pollen"] as? Double ?? 0
        let (rating, color): (String, String) = {
            if eu <= 20 { return ("Good", "#34D399") }
            if eu <= 40 { return ("Fair", "#A3E635") }
            if eu <= 60 { return ("Moderate", "#FBBF24") }
            if eu <= 80 { return ("Poor", "#FB923C") }
            return ("Very Poor", "#F87171")
        }()
        return AQISummary(europeanAQI: eu, usAQI: us, pm25: pm25, pm10: pm10, uvIndex: uv, grassPollen: pollen, rating: rating, colorHex: color)
    }

    public static func fetchAirQuality(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let provider = widget.settings.weatherProviderID
        let lat = widget.settings.weatherLatitude
        let lon = widget.settings.weatherLongitude
        let city = widget.settings.weatherCity

        if provider == "iqair" {
            let key = config.credential(for: "iqair").apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else {
                return .needsSetup(service: "IQAir", symbol: "aqi.medium", hint: "Add IQAir API Key in Settings → Integrations")
            }
            do {
                let url = "https://api.airvisual.com/v2/nearest_city?lat=\(lat)&lon=\(lon)&key=\(key)"
                let raw = try await IntegrationHTTP.getJSON(url: url)
                if let root = raw as? [String: Any],
                   let data = root["data"] as? [String: Any],
                   let cur = data["current"] as? [String: Any],
                   let pol = cur["pollution"] as? [String: Any] {
                    let aqius = pol["aqius"] as? Int ?? 0
                    let color = aqius <= 50 ? "#34D399" : (aqius <= 100 ? "#FBBF24" : "#F87171")
                    return IntegrationCardSnapshot(
                        serviceName: "IQAir • \(data["city"] as? String ?? city)",
                        sfSymbol: "aqi.medium",
                        accentHex: color,
                        headline: "AQI \(aqius)",
                        subheadline: aqius <= 50 ? "Good Air" : (aqius <= 100 ? "Moderate" : "Unhealthy"),
                        badge: "IQAir",
                        progress: min(1.0, Double(aqius) / 200.0),
                        metrics: [
                            .init(label: "Main Pollutant", value: (pol["mainus"] as? String ?? "p2").uppercased()),
                            .init(label: "US AQI", value: "\(aqius)", colorHex: color)
                        ]
                    )
                }
            } catch {
                return .failed(service: "IQAir", symbol: "aqi.medium", error: error.localizedDescription)
            }
        }

        // Default: Open-Meteo Air Quality & Pollen (100% Free, Zero API Key!)
        let url = "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=\(lat)&longitude=\(lon)&current=european_aqi,us_aqi,pm2_5,pm10,uv_index,grass_pollen"
        do {
            guard let root = try await IntegrationHTTP.getJSON(url: url) as? [String: Any],
                  let summary = parseOpenMeteoAQI(root) else {
                return .failed(service: "Air Quality", symbol: "aqi.medium", error: "No AQI data returned")
            }
            return IntegrationCardSnapshot(
                serviceName: "Air Quality • \(city)",
                sfSymbol: "aqi.medium",
                accentHex: summary.colorHex,
                headline: "AQI \(summary.europeanAQI) • \(summary.rating)",
                subheadline: String(format: "US AQI %d • UV %.1f", summary.usAQI, summary.uvIndex),
                badge: summary.rating.uppercased(),
                progress: min(1.0, Double(summary.europeanAQI) / 100.0),
                metrics: [
                    .init(label: "PM2.5", value: String(format: "%.1f µg", summary.pm25)),
                    .init(label: "PM10", value: String(format: "%.1f µg", summary.pm10)),
                    .init(label: "UV", value: String(format: "%.1f", summary.uvIndex)),
                    .init(label: "Pollen", value: String(format: "%.0f gr", summary.grassPollen))
                ]
            )
        } catch {
            return .failed(service: "Air Quality", symbol: "aqi.medium", error: error.localizedDescription)
        }
    }
}

// 1C. Tasks & Notes Integrations (Todoist, TickTick, Trello, Asana, Obsidian Local REST)

public enum TaskIntegrationsProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "todoist" : widget.settings.serviceProvider
        switch svc {
        case "todoist":
            let token = config.credential(for: "todoist").apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else {
                return .needsSetup(service: "Todoist", symbol: "checkmark.circle.fill", hint: "Add Todoist API Token in Settings → Integrations")
            }
            do {
                let raw = try await IntegrationHTTP.getJSON(
                    url: "https://api.todoist.com/rest/v2/tasks",
                    headers: ["Authorization": "Bearer \(token)"]
                )
                let arr = (raw as? [[String: Any]]) ?? []
                let rows = arr.prefix(6).compactMap { item -> IntegrationRowItem? in
                    guard let id = item["id"] as? String, let content = item["content"] as? String else { return nil }
                    let due = (item["due"] as? [String: Any])?["string"] as? String ?? ""
                    let prio = item["priority"] as? Int ?? 1
                    let col = prio >= 4 ? "#F87171" : (prio == 3 ? "#FBBF24" : "#60A5FA")
                    return IntegrationRowItem(id: id, title: content, subtitle: due, badge: prio >= 3 ? "P\(5 - prio)" : "", colorHex: col, isChecked: false, actionPayload: "todoist:close:\(id)")
                }
                return IntegrationCardSnapshot(serviceName: "Todoist", sfSymbol: "checkmark.circle.fill", accentHex: "#E44332", headline: "\(arr.count) Open Tasks", badge: "LIVE", rows: rows)
            } catch {
                return .failed(service: "Todoist", symbol: "checkmark.circle.fill", error: error.localizedDescription)
            }

        case "trello":
            let cred = config.credential(for: "trello")
            guard !cred.apiKey.isEmpty, !cred.extra.isEmpty else {
                return .needsSetup(service: "Trello", symbol: "rectangle.split.3x1.fill", hint: "Set Trello API Key + Token in Settings → Integrations")
            }
            let boardOrList = widget.settings.serviceQuery.isEmpty ? cred.baseURL : widget.settings.serviceQuery
            let url = boardOrList.isEmpty
                ? "https://api.trello.com/1/members/me/cards?key=\(cred.apiKey)&token=\(cred.extra)&limit=6"
                : "https://api.trello.com/1/boards/\(boardOrList)/cards?key=\(cred.apiKey)&token=\(cred.extra)&limit=6"
            do {
                let arr = (try await IntegrationHTTP.getJSON(url: url) as? [[String: Any]]) ?? []
                let rows = arr.prefix(6).map { c in
                    IntegrationRowItem(id: c["id"] as? String ?? UUID().uuidString, title: c["name"] as? String ?? "Card", subtitle: (c["due"] as? String)?.prefix(10).description ?? "", colorHex: "#38BDF8", openURL: c["shortUrl"] as? String)
                }
                return IntegrationCardSnapshot(serviceName: "Trello", sfSymbol: "rectangle.split.3x1.fill", accentHex: "#0079BF", headline: "\(arr.count) Cards", rows: rows)
            } catch {
                return .failed(service: "Trello", symbol: "rectangle.split.3x1.fill", error: error.localizedDescription)
            }

        case "asana":
            let cred = config.credential(for: "asana")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Asana", symbol: "circle.grid.2x2.fill", hint: "Add Asana Personal Access Token in Settings")
            }
            let proj = widget.settings.serviceQuery.isEmpty ? cred.extra : widget.settings.serviceQuery
            let url = proj.isEmpty
                ? "https://app.asana.com/api/1.0/tasks?assignee=me&completed_since=now&limit=6&opt_fields=name,due_on"
                : "https://app.asana.com/api/1.0/projects/\(proj)/tasks?completed_since=now&limit=6&opt_fields=name,due_on"
            do {
                let obj = try await IntegrationHTTP.getJSON(url: url, headers: ["Authorization": "Bearer \(cred.apiKey)"]) as? [String: Any]
                let arr = (obj?["data"] as? [[String: Any]]) ?? []
                let rows = arr.map { t in
                    IntegrationRowItem(id: t["gid"] as? String ?? UUID().uuidString, title: t["name"] as? String ?? "Task", subtitle: t["due_on"] as? String ?? "", colorHex: "#F06A6A")
                }
                return IntegrationCardSnapshot(serviceName: "Asana", sfSymbol: "circle.grid.2x2.fill", accentHex: "#F06A6A", headline: "\(arr.count) Tasks", rows: rows)
            } catch {
                return .failed(service: "Asana", symbol: "circle.grid.2x2.fill", error: error.localizedDescription)
            }

        case "ticktick":
            let cred = config.credential(for: "ticktick")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "TickTick", symbol: "checkmark.seal.fill", hint: "Add TickTick OAuth Bearer Token in Settings")
            }
            do {
                let projID = widget.settings.serviceQuery.isEmpty ? "inbox" : widget.settings.serviceQuery
                let obj = try await IntegrationHTTP.getJSON(url: "https://api.ticktick.com/open/v1/project/\(projID)/data", headers: ["Authorization": "Bearer \(cred.apiKey)"]) as? [String: Any]
                let tasks = (obj?["tasks"] as? [[String: Any]]) ?? []
                let rows = tasks.prefix(6).map { t in
                    IntegrationRowItem(id: t["id"] as? String ?? UUID().uuidString, title: t["title"] as? String ?? "Task", subtitle: (t["dueDate"] as? String)?.prefix(10).description ?? "", colorHex: "#4772FA")
                }
                return IntegrationCardSnapshot(serviceName: "TickTick", sfSymbol: "checkmark.seal.fill", accentHex: "#4772FA", headline: "\(tasks.count) Tasks", rows: rows)
            } catch {
                return .failed(service: "TickTick", symbol: "checkmark.seal.fill", error: error.localizedDescription)
            }

        case "obsidian":
            let cred = config.credential(for: "obsidian")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL.isEmpty ? "http://127.0.0.1:27123" : cred.baseURL)
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Obsidian REST", symbol: "book.closed.fill", hint: "Enable Obsidian Local REST API plugin & paste key in Settings")
            }
            do {
                let path = widget.settings.serviceQuery.isEmpty ? "/periodic/daily/" : "/vault/\(widget.settings.serviceQuery)"
                let (data, _) = try await IntegrationHTTP.requestData(
                    url: "\(base)\(path)",
                    headers: ["Authorization": "Bearer \(cred.apiKey)", "Accept": "text/markdown"]
                )
                let md = String(data: data, encoding: .utf8) ?? ""
                let lines = md.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                let rows = lines.prefix(6).map { line in
                    let isTask = line.hasPrefix("- [ ]") || line.hasPrefix("- [x]")
                    let checked: Bool? = isTask ? line.hasPrefix("- [x]") : nil
                    let clean = line.replacingOccurrences(of: "- [ ] ", with: "").replacingOccurrences(of: "- [x] ", with: "")
                    return IntegrationRowItem(title: clean, colorHex: "#A78BFA", isChecked: checked)
                }
                return IntegrationCardSnapshot(serviceName: "Obsidian", sfSymbol: "book.closed.fill", accentHex: "#A78BFA", headline: "Daily Note", rows: rows)
            } catch {
                return .failed(service: "Obsidian", symbol: "book.closed.fill", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Tasks", symbol: "checkmark.square.fill", hint: "Select a task service in Inspector")
        }
    }

    public static func performAction(widget: WidgetInstance, payload: String, config: AppConfig) async {
        if payload.hasPrefix("todoist:close:") {
            let taskID = String(payload.dropFirst("todoist:close:".count))
            let token = config.credential(for: "todoist").apiKey
            guard !token.isEmpty, !taskID.isEmpty else { return }
            _ = try? await IntegrationHTTP.requestData(
                url: "https://api.todoist.com/rest/v2/tasks/\(taskID)/close",
                method: "POST",
                headers: ["Authorization": "Bearer \(token)"]
            )
        }
    }
}

// 1D. Communication (Gmail, Outlook, Slack, Discord, Microsoft Teams)

public enum CommunicationProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "slack" : widget.settings.serviceProvider
        switch svc {
        case "gmail":
            let token = config.credential(for: "gmail").apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else {
                return .needsSetup(service: "Gmail", symbol: "envelope.badge.fill", hint: "Add Gmail OAuth Access Token in Settings → Integrations")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "https://gmail.googleapis.com/gmail/v1/users/me/labels/INBOX",
                    headers: ["Authorization": "Bearer \(token)"]
                ) as? [String: Any]
                let unread = obj?["messagesUnread"] as? Int ?? 0
                let total = obj?["messagesTotal"] as? Int ?? 0
                return IntegrationCardSnapshot(
                    serviceName: "Gmail",
                    sfSymbol: "envelope.badge.fill",
                    accentHex: "#EA4335",
                    headline: "\(unread) Unread",
                    subheadline: "\(total) messages in Inbox",
                    badge: unread > 0 ? "NEW" : "CLEAR",
                    isActiveHighlight: unread > 0,
                    metrics: [.init(label: "Unread", value: "\(unread)", colorHex: "#EA4335"), .init(label: "Total", value: "\(total)")]
                )
            } catch {
                return .failed(service: "Gmail", symbol: "envelope.badge.fill", error: error.localizedDescription)
            }

        case "outlook", "teams":
            let keyName = (svc == "teams") ? "teams" : "outlook"
            let token = config.credential(for: keyName).apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else {
                return .needsSetup(service: svc.capitalized, symbol: "envelope.open.fill", hint: "Add Microsoft Graph Bearer Token in Settings")
            }
            let endpoint = (svc == "teams")
                ? "https://graph.microsoft.com/v1.0/me/chats?$top=5"
                : "https://graph.microsoft.com/v1.0/me/mailFolders/inbox/messages?$filter=isRead eq false&$top=5&$select=subject,from"
            do {
                let obj = try await IntegrationHTTP.getJSON(url: endpoint, headers: ["Authorization": "Bearer \(token)"]) as? [String: Any]
                let items = (obj?["value"] as? [[String: Any]]) ?? []
                let rows = items.map { it -> IntegrationRowItem in
                    let title = (it["subject"] as? String) ?? (it["topic"] as? String) ?? "Message"
                    let from = ((it["from"] as? [String: Any])?["emailAddress"] as? [String: Any])?["name"] as? String ?? ""
                    return IntegrationRowItem(title: title, subtitle: from, colorHex: "#0078D4")
                }
                return IntegrationCardSnapshot(serviceName: svc == "teams" ? "Microsoft Teams" : "Outlook", sfSymbol: "envelope.badge.fill", accentHex: "#0078D4", headline: "\(items.count) Active", isActiveHighlight: !items.isEmpty, rows: rows)
            } catch {
                return .failed(service: svc.capitalized, symbol: "envelope.badge.fill", error: error.localizedDescription)
            }

        case "slack":
            let cred = config.credential(for: "slack")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Slack", symbol: "number.square.fill", hint: "Add Slack User/Bot Token (xoxp-/xoxb-) in Settings")
            }
            let channel = widget.settings.serviceQuery.isEmpty ? cred.extra : widget.settings.serviceQuery
            do {
                let url = channel.isEmpty
                    ? "https://slack.com/api/conversations.list?types=public_channel,private_channel&limit=6"
                    : "https://slack.com/api/conversations.history?channel=\(channel)&limit=5"
                let obj = try await IntegrationHTTP.getJSON(url: url, headers: ["Authorization": "Bearer \(cred.apiKey)"]) as? [String: Any]
                if (obj?["ok"] as? Bool) == false {
                    return .failed(service: "Slack", symbol: "number.square.fill", error: obj?["error"] as? String ?? "Slack API error")
                }
                if let msgs = obj?["messages"] as? [[String: Any]] {
                    let rows = msgs.map { m in IntegrationRowItem(title: m["text"] as? String ?? "", colorHex: "#E01E5A") }
                    return IntegrationCardSnapshot(serviceName: "Slack", sfSymbol: "number.square.fill", accentHex: "#E01E5A", headline: "\(msgs.count) Recent", rows: rows)
                } else if let chs = obj?["channels"] as? [[String: Any]] {
                    let rows = chs.map { c in IntegrationRowItem(title: "#\(c["name"] as? String ?? "")", subtitle: "\(c["num_members"] as? Int ?? 0) members", colorHex: "#36C5F0") }
                    return IntegrationCardSnapshot(serviceName: "Slack", sfSymbol: "number.square.fill", accentHex: "#36C5F0", headline: "\(chs.count) Channels", rows: rows)
                }
                return IntegrationCardSnapshot(serviceName: "Slack", sfSymbol: "number.square.fill", headline: "Connected")
            } catch {
                return .failed(service: "Slack", symbol: "number.square.fill", error: error.localizedDescription)
            }

        case "discord":
            let cred = config.credential(for: "discord")
            let guildOrChannel = widget.settings.serviceQuery.isEmpty ? cred.extra : widget.settings.serviceQuery
            // Supports both Discord Server Widget JSON (zero bot token!) and Discord Bot channel feed
            if cred.apiKey.isEmpty && !guildOrChannel.isEmpty {
                do {
                    let obj = try await IntegrationHTTP.getJSON(url: "https://discord.com/api/guilds/\(guildOrChannel)/widget.json") as? [String: Any]
                    let name = obj?["name"] as? String ?? "Discord"
                    let online = obj?["presence_count"] as? Int ?? 0
                    let members = (obj?["members"] as? [[String: Any]]) ?? []
                    let rows = members.prefix(5).map { m in
                        IntegrationRowItem(title: m["username"] as? String ?? "User", badge: (m["status"] as? String ?? "").uppercased(), colorHex: "#5865F2")
                    }
                    return IntegrationCardSnapshot(serviceName: name, sfSymbol: "bubble.left.and.bubble.right.fill", accentHex: "#5865F2", headline: "\(online) Online", badge: "LIVE", rows: rows)
                } catch {
                    return .failed(service: "Discord", symbol: "bubble.left.and.bubble.right.fill", error: error.localizedDescription)
                }
            }
            guard !cred.apiKey.isEmpty, !guildOrChannel.isEmpty else {
                return .needsSetup(service: "Discord", symbol: "bubble.left.and.bubble.right.fill", hint: "Add Discord Server ID (Widget) or Bot Token + Channel ID")
            }
            do {
                let arr = try await IntegrationHTTP.getJSON(
                    url: "https://discord.com/api/v10/channels/\(guildOrChannel)/messages?limit=5",
                    headers: ["Authorization": "Bot \(cred.apiKey)"]
                ) as? [[String: Any]] ?? []
                let rows = arr.map { m in
                    let author = (m["author"] as? [String: Any])?["username"] as? String ?? ""
                    return IntegrationRowItem(title: m["content"] as? String ?? "(attachment)", subtitle: author, colorHex: "#5865F2")
                }
                return IntegrationCardSnapshot(serviceName: "Discord", sfSymbol: "bubble.left.and.bubble.right.fill", accentHex: "#5865F2", headline: "\(arr.count) Messages", rows: rows)
            } catch {
                return .failed(service: "Discord", symbol: "bubble.left.and.bubble.right.fill", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Inbox", symbol: "envelope.badge.fill", hint: "Select a service in Inspector")
        }
    }
}

// 1E. Photos (Unsplash & Immich)

public enum PhotoIntegrationsProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        switch widget.settings.photoSource {
        case "unsplash":
            let key = config.credential(for: "unsplash").apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else {
                return .needsSetup(service: "Unsplash", symbol: "photo.fill", hint: "Add Unsplash Access Key in Settings → Integrations")
            }
            let q = widget.settings.photoQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "landscape"
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "https://api.unsplash.com/photos/random?orientation=landscape&query=\(q)",
                    headers: ["Authorization": "Client-ID \(key)"]
                ) as? [String: Any]
                let imgURL = (obj?["urls"] as? [String: Any])?["regular"] as? String
                let author = (obj?["user"] as? [String: Any])?["name"] as? String ?? "Unsplash"
                return IntegrationCardSnapshot(serviceName: "Unsplash", sfSymbol: "photo.fill", headline: author, imageURL: imgURL)
            } catch {
                return .failed(service: "Unsplash", symbol: "photo.fill", error: error.localizedDescription)
            }

        case "immich":
            let cred = config.credential(for: "immich")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Immich", symbol: "photo.stack.fill", hint: "Set Immich Server URL & API Key in Settings")
            }
            do {
                let arr = try await IntegrationHTTP.getJSON(
                    url: "\(base)/api/assets/random?count=1",
                    headers: ["x-api-key": cred.apiKey]
                ) as? [[String: Any]] ?? []
                if let assetID = arr.first?["id"] as? String {
                    let thumb = "\(base)/api/assets/\(assetID)/thumbnail?size=preview"
                    let title = arr.first?["originalFileName"] as? String ?? "Immich Memory"
                    return IntegrationCardSnapshot(serviceName: "Immich", sfSymbol: "photo.stack.fill", headline: title, imageURL: thumb)
                }
                return .needsSetup(service: "Immich", symbol: "photo.stack.fill", hint: "No photos returned from Immich")
            } catch {
                return .failed(service: "Immich", symbol: "photo.stack.fill", error: error.localizedDescription)
            }

        default:
            return IntegrationCardSnapshot(serviceName: "Local Photos", sfSymbol: "photo.on.rectangle.angled")
        }
    }
}

// 1F. Commute ETA & Package Delivery (Google Maps / OpenRouteService / 17TRACK / AfterShip)

public enum CommuteDeliveryProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "commute" : widget.settings.serviceProvider
        switch svc {
        case "commute":
            let cred = config.credential(for: "commute")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Commute ETA", symbol: "car.fill", hint: "Add Google Maps Directions API Key in Settings")
            }
            let route = widget.settings.serviceQuery.isEmpty ? cred.extra : widget.settings.serviceQuery
            let parts = route.split(separator: "|", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else {
                return .needsSetup(service: "Commute ETA", symbol: "car.fill", hint: "Set Origin|Destination in Inspector (e.g. Home|Office)")
            }
            let o = parts[0].addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let d = parts[1].addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://maps.googleapis.com/maps/api/directions/json?origin=\(o)&destination=\(d)&departure_time=now&key=\(cred.apiKey)") as? [String: Any]
                if let routes = obj?["routes"] as? [[String: Any]],
                   let leg = (routes.first?["legs"] as? [[String: Any]])?.first {
                    let traffic = (leg["duration_in_traffic"] as? [String: Any])?["text"] as? String
                    let normal = (leg["duration"] as? [String: Any])?["text"] as? String ?? "--"
                    let dist = (leg["distance"] as? [String: Any])?["text"] as? String ?? ""
                    return IntegrationCardSnapshot(
                        serviceName: "Commute ETA",
                        sfSymbol: "car.fill",
                        accentHex: "#38BDF8",
                        headline: traffic ?? normal,
                        subheadline: "\(parts[0]) → \(parts[1])",
                        badge: dist,
                        metrics: [.init(label: "Live Traffic", value: traffic ?? normal), .init(label: "Distance", value: dist)]
                    )
                }
                return .failed(service: "Commute ETA", symbol: "car.fill", error: obj?["status"] as? String ?? "No route found")
            } catch {
                return .failed(service: "Commute ETA", symbol: "car.fill", error: error.localizedDescription)
            }

        case "17track":
            let cred = config.credential(for: "17track")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "17TRACK", symbol: "shippingbox.fill", hint: "Add 17TRACK API Key in Settings → Integrations")
            }
            let num = widget.settings.serviceQuery.isEmpty ? cred.extra : widget.settings.serviceQuery
            guard !num.isEmpty else {
                return .needsSetup(service: "17TRACK", symbol: "shippingbox.fill", hint: "Enter tracking number in Widget Inspector")
            }
            do {
                let obj = try await IntegrationHTTP.postJSON(
                    url: "https://api.17track.net/track/v2.2/gettrackinfo",
                    headers: ["17token": cred.apiKey],
                    jsonObject: [["number": num]]
                ) as? [String: Any]
                let accepted = ((obj?["data"] as? [String: Any])?["accepted"] as? [[String: Any]]) ?? []
                if let pkg = accepted.first {
                    let info = pkg["track_info"] as? [String: Any]
                    let latest = (info?["latest_status"] as? [String: Any])?["status"] as? String ?? "In Transit"
                    let evDesc = (info?["latest_event"] as? [String: Any])?["description"] as? String ?? ""
                    return IntegrationCardSnapshot(serviceName: "17TRACK", sfSymbol: "shippingbox.fill", accentHex: "#F59E0B", headline: latest, subheadline: evDesc, badge: num)
                }
                return IntegrationCardSnapshot(serviceName: "17TRACK", sfSymbol: "shippingbox.fill", headline: "Tracking #\(num)", statusMessage: "Pending carrier update")
            } catch {
                return .failed(service: "17TRACK", symbol: "shippingbox.fill", error: error.localizedDescription)
            }

        case "aftership":
            let cred = config.credential(for: "aftership")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "AfterShip", symbol: "shippingbox.fill", hint: "Add AfterShip API Key in Settings → Integrations")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "https://api.aftership.com/v4/trackings?limit=5",
                    headers: ["aftership-api-key": cred.apiKey]
                ) as? [String: Any]
                let tracks = ((obj?["data"] as? [String: Any])?["trackings"] as? [[String: Any]]) ?? []
                let rows = tracks.map { t in
                    IntegrationRowItem(
                        title: (t["title"] as? String) ?? (t["tracking_number"] as? String) ?? "Package",
                        subtitle: t["slug"] as? String ?? "",
                        badge: t["tag"] as? String ?? "",
                        colorHex: "#F59E0B"
                    )
                }
                return IntegrationCardSnapshot(serviceName: "AfterShip", sfSymbol: "shippingbox.fill", accentHex: "#F59E0B", headline: "\(tracks.count) Packages", rows: rows)
            } catch {
                return .failed(service: "AfterShip", symbol: "shippingbox.fill", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Deliveries", symbol: "shippingbox.fill", hint: "Select Commute, 17TRACK or AfterShip")
        }
    }
}
