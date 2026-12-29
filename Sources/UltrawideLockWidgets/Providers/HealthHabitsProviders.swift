import Foundation

// MARK: - Category 5: Health, Fitness & Habits

// 5A. Activity & Wearables (Strava, Oura Ring, Fitbit)

public enum FitnessProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "strava" : widget.settings.serviceProvider
        switch svc {
        case "strava":
            let cred = config.credential(for: "strava")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Strava", symbol: "figure.run", hint: "Add Strava Access Token in Settings → Integrations")
            }
            do {
                let arr = try await IntegrationHTTP.getJSON(
                    url: "https://www.strava.com/api/v3/athlete/activities?per_page=5",
                    headers: ["Authorization": "Bearer \(cred.apiKey)"]
                ) as? [[String: Any]] ?? []
                let totalKm = arr.reduce(0.0) { $0 + (($1["distance"] as? Double ?? 0) / 1000.0) }
                let rows = arr.prefix(4).map { act -> IntegrationRowItem in
                    let name = act["name"] as? String ?? "Activity"
                    let km = (act["distance"] as? Double ?? 0) / 1000.0
                    let mins = (act["moving_time"] as? Int ?? 0) / 60
                    return IntegrationRowItem(title: name, subtitle: "\(mins)m", value: String(format: "%.1f km", km), colorHex: "#FC4C02")
                }
                return IntegrationCardSnapshot(serviceName: "Strava", sfSymbol: "figure.run", accentHex: "#FC4C02", headline: String(format: "%.1f km", totalKm), subheadline: "Last \(arr.count) activities", badge: "ACTIVE", rows: rows)
            } catch {
                return .failed(service: "Strava", symbol: "figure.run", error: error.localizedDescription)
            }

        case "oura":
            let cred = config.credential(for: "oura")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Oura Ring", symbol: "moon.zzz.fill", hint: "Add Oura Personal Access Token in Settings")
            }
            let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
            let startStr = df.string(from: Date().addingTimeInterval(-86400 * 3))
            do {
                let rObj = try await IntegrationHTTP.getJSON(url: "https://api.ouraring.com/v2/usercollection/daily_readiness?start_date=\(startStr)", headers: ["Authorization": "Bearer \(cred.apiKey)"]) as? [String: Any]
                let sObj = try? await IntegrationHTTP.getJSON(url: "https://api.ouraring.com/v2/usercollection/daily_sleep?start_date=\(startStr)", headers: ["Authorization": "Bearer \(cred.apiKey)"]) as? [String: Any]
                let rScore = ((rObj?["data"] as? [[String: Any]])?.last?["score"] as? Int) ?? 0
                let sScore = ((sObj?["data"] as? [[String: Any]])?.last?["score"] as? Int) ?? 0
                return IntegrationCardSnapshot(
                    serviceName: "Oura Ring",
                    sfSymbol: "moon.zzz.fill",
                    accentHex: "#38BDF8",
                    headline: "Readiness \(rScore)",
                    subheadline: "Sleep Score \(sScore)",
                    progress: Double(rScore) / 100.0,
                    metrics: [.init(label: "Readiness", value: "\(rScore)", colorHex: "#34D399"), .init(label: "Sleep", value: "\(sScore)", colorHex: "#38BDF8")]
                )
            } catch {
                return .failed(service: "Oura Ring", symbol: "moon.zzz.fill", error: error.localizedDescription)
            }

        case "fitbit":
            let cred = config.credential(for: "fitbit")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Fitbit", symbol: "heart.fill", hint: "Add Fitbit OAuth Access Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://api.fitbit.com/1/user/-/activities/date/today.json", headers: ["Authorization": "Bearer \(cred.apiKey)"]) as? [String: Any]
                let sum = obj?["summary"] as? [String: Any]
                let steps = sum?["steps"] as? Int ?? 0
                let cals = sum?["caloriesOut"] as? Int ?? 0
                return IntegrationCardSnapshot(
                    serviceName: "Fitbit",
                    sfSymbol: "heart.fill",
                    accentHex: "#00B0B9",
                    headline: "\(steps) steps",
                    subheadline: "\(cals) kcal burned today",
                    progress: min(1.0, Double(steps) / 10000.0),
                    metrics: [.init(label: "Steps", value: "\(steps)"), .init(label: "Calories", value: "\(cals)")]
                )
            } catch {
                return .failed(service: "Fitbit", symbol: "heart.fill", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Fitness", symbol: "figure.run", hint: "Configure Strava, Oura or Fitbit in Settings")
        }
    }
}

// 5B. Habits & Focus (Duolingo Free Streak, Habitica, WakaTime Coding Stats)

public enum HabitsProvider {
    public struct DuolingoProfile: Equatable {
        public let username: String
        public let streak: Int
        public let totalXP: Int
        public let learningLanguage: String
    }

    public static func parseDuolingoJSON(_ json: [String: Any]) -> DuolingoProfile? {
        guard let users = json["users"] as? [[String: Any]], let u = users.first else { return nil }
        let name = u["username"] as? String ?? "Learner"
        let streak = u["streak"] as? Int ?? 0
        let xp = u["totalXp"] as? Int ?? 0
        let lang = (u["learningLanguage"] as? String ?? "").uppercased()
        return DuolingoProfile(username: name, streak: streak, totalXP: xp, learningLanguage: lang)
    }

    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "duolingo" : widget.settings.serviceProvider
        switch svc {
        case "duolingo":
            let user = (widget.settings.serviceQuery.isEmpty ? config.credential(for: "duolingo").username : widget.settings.serviceQuery).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !user.isEmpty else {
                return .needsSetup(service: "Duolingo", symbol: "flame.fill", hint: "Enter your Duolingo username in Inspector or Settings (no API key needed!)")
            }
            let encoded = user.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? user
            do {
                let raw = try await IntegrationHTTP.getJSON(url: "https://www.duolingo.com/2017-06-30/users?username=\(encoded)") as? [String: Any] ?? [:]
                guard let prof = parseDuolingoJSON(raw) else {
                    return .failed(service: "Duolingo", symbol: "flame.fill", error: "User '\(user)' not found")
                }
                return IntegrationCardSnapshot(
                    serviceName: "Duolingo • @\(prof.username)",
                    sfSymbol: "flame.fill",
                    accentHex: "#58CC02",
                    headline: "🔥 \(prof.streak)-Day Streak",
                    subheadline: "\(prof.totalXP) Total XP • Learning \(prof.learningLanguage)",
                    badge: "\(prof.streak)d",
                    isActiveHighlight: prof.streak > 0,
                    metrics: [.init(label: "Streak", value: "\(prof.streak) days", colorHex: "#FF9600"), .init(label: "Total XP", value: "\(prof.totalXP)", colorHex: "#58CC02")]
                )
            } catch {
                return .failed(service: "Duolingo", symbol: "flame.fill", error: error.localizedDescription)
            }

        case "habitica":
            let cred = config.credential(for: "habitica")
            guard !cred.username.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Habitica", symbol: "shield.lefthalf.filled", hint: "Set Habitica User ID & API Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "https://habitica.com/api/v3/tasks/user?type=dailys",
                    headers: ["x-api-user": cred.username, "x-api-key": cred.apiKey, "x-client": "LockWidgetsStudio-3.0"]
                ) as? [String: Any]
                let tasks = (obj?["data"] as? [[String: Any]]) ?? []
                let due = tasks.filter { ($0["isDue"] as? Bool) == true }
                let done = due.filter { ($0["completed"] as? Bool) == true }.count
                let rows = due.prefix(5).map { t in
                    IntegrationRowItem(title: t["text"] as? String ?? "Daily", colorHex: "#6133B4", isChecked: t["completed"] as? Bool)
                }
                return IntegrationCardSnapshot(serviceName: "Habitica", sfSymbol: "shield.lefthalf.filled", accentHex: "#6133B4", headline: "\(done)/\(due.count) Dailies", progress: due.isEmpty ? nil : Double(done) / Double(due.count), rows: rows)
            } catch {
                return .failed(service: "Habitica", symbol: "shield.lefthalf.filled", error: error.localizedDescription)
            }

        case "wakatime":
            let cred = config.credential(for: "wakatime")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "WakaTime", symbol: "keyboard.fill", hint: "Add WakaTime API Key in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "https://wakatime.com/api/v1/users/current/status_bar/today",
                    headers: ["Authorization": IntegrationHTTP.basicAuthHeader(user: cred.apiKey, pass: "")]
                ) as? [String: Any]
                let data = obj?["data"] as? [String: Any]
                let grand = (data?["grand_total"] as? [String: Any])?["text"] as? String ?? "0 mins"
                let langs = (data?["languages"] as? [[String: Any]]) ?? []
                let rows = langs.prefix(4).map { l in
                    IntegrationRowItem(title: l["name"] as? String ?? "Code", value: l["text"] as? String ?? "", badge: "\(Int(l["percent"] as? Double ?? 0))%", colorHex: "#38BDF8")
                }
                return IntegrationCardSnapshot(serviceName: "WakaTime Today", sfSymbol: "keyboard.fill", accentHex: "#38BDF8", headline: grand, badge: "CODING", rows: rows)
            } catch {
                return .failed(service: "WakaTime", symbol: "keyboard.fill", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Habits & Focus", symbol: "flame.fill", hint: "Use Duolingo (zero key), Habitica or WakaTime")
        }
    }
}
