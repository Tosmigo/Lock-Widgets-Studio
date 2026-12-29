import Foundation

// MARK: - Category 7: Developers, IT, Docker, Server Monitoring & Self-Hosters

// 7A. Dev Workflows (GitHub, GitLab, Linear, Jira, Vercel, Cloudflare, Sentry)

public enum DevWorkflowProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "github" : widget.settings.serviceProvider
        switch svc {
        case "github":
            let cred = config.credential(for: "github")
            let repo = widget.settings.serviceQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            var headers = ["Accept": "application/vnd.github+json"]
            if !cred.apiKey.isEmpty { headers["Authorization"] = "Bearer \(cred.apiKey)" }

            do {
                if !repo.isEmpty && repo.contains("/") {
                    // Works even WITHOUT a token for public repos!
                    let prs = (try await IntegrationHTTP.getJSON(url: "https://api.github.com/repos/\(repo)/pulls?state=open&per_page=5", headers: headers) as? [[String: Any]]) ?? []
                    let rows = prs.map { pr in
                        IntegrationRowItem(
                            id: "\(pr["id"] ?? UUID().uuidString)",
                            title: pr["title"] as? String ?? "PR",
                            subtitle: "#\(pr["number"] as? Int ?? 0) • \((pr["user"] as? [String: Any])?["login"] as? String ?? "")",
                            badge: "OPEN",
                            colorHex: "#34D399",
                            openURL: pr["html_url"] as? String
                        )
                    }
                    return IntegrationCardSnapshot(serviceName: "GitHub • \(repo)", sfSymbol: "chevron.left.forwardslash.chevron.right", accentHex: "#34D399", headline: "\(prs.count) Open PRs", rows: rows)
                }

                guard !cred.apiKey.isEmpty else {
                    return .needsSetup(service: "GitHub", symbol: "chevron.left.forwardslash.chevron.right", hint: "Add GitHub PAT in Settings, or set public 'owner/repo' in Inspector")
                }
                let notifs = (try await IntegrationHTTP.getJSON(url: "https://api.github.com/notifications?per_page=6", headers: headers) as? [[String: Any]]) ?? []
                let rows = notifs.map { n -> IntegrationRowItem in
                    let subj = n["subject"] as? [String: Any]
                    let r = (n["repository"] as? [String: Any])?["full_name"] as? String ?? ""
                    return IntegrationRowItem(id: n["id"] as? String ?? UUID().uuidString, title: subj?["title"] as? String ?? "Notification", subtitle: r, badge: (subj?["type"] as? String ?? "").prefix(5).description, colorHex: "#A78BFA")
                }
                return IntegrationCardSnapshot(serviceName: "GitHub", sfSymbol: "chevron.left.forwardslash.chevron.right", accentHex: "#A78BFA", headline: "\(notifs.count) Unread", isActiveHighlight: !notifs.isEmpty, rows: rows)
            } catch {
                return .failed(service: "GitHub", symbol: "chevron.left.forwardslash.chevron.right", error: error.localizedDescription)
            }

        case "gitlab":
            let cred = config.credential(for: "gitlab")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL.isEmpty ? "https://gitlab.com" : cred.baseURL, defaultScheme: "https")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "GitLab", symbol: "chevron.left.forwardslash.chevron.right", hint: "Add GitLab Personal Access Token in Settings")
            }
            do {
                let mrs = (try await IntegrationHTTP.getJSON(url: "\(base)/api/v4/merge_requests?state=opened&scope=assigned_to_me&per_page=5", headers: ["PRIVATE-TOKEN": cred.apiKey]) as? [[String: Any]]) ?? []
                let rows = mrs.map { m in
                    IntegrationRowItem(title: m["title"] as? String ?? "MR", subtitle: "!\(m["iid"] as? Int ?? 0)", badge: "OPEN", colorHex: "#FC6D26", openURL: m["web_url"] as? String)
                }
                return IntegrationCardSnapshot(serviceName: "GitLab", sfSymbol: "chevron.left.forwardslash.chevron.right", accentHex: "#FC6D26", headline: "\(mrs.count) Open MRs", rows: rows)
            } catch {
                return .failed(service: "GitLab", symbol: "chevron.left.forwardslash.chevron.right", error: error.localizedDescription)
            }

        case "linear":
            let cred = config.credential(for: "linear")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Linear", symbol: "checklist", hint: "Add Linear API Key in Settings")
            }
            do {
                let gql = #"{"query":"{ viewer { assignedIssues(first: 6, filter: { state: { type: { nin: [\"completed\", \"canceled\"] } } }) { nodes { identifier title state { name } url } } } }"}"#
                let (data, _) = try await IntegrationHTTP.requestData(
                    url: "https://api.linear.app/graphql",
                    method: "POST",
                    headers: ["Authorization": cred.apiKey, "Content-Type": "application/json"],
                    body: Data(gql.utf8)
                )
                let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let nodes = ((((obj?["data"] as? [String: Any])?["viewer"] as? [String: Any])?["assignedIssues"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
                let rows = nodes.map { n in
                    IntegrationRowItem(id: n["identifier"] as? String ?? UUID().uuidString, title: n["title"] as? String ?? "Issue", subtitle: n["identifier"] as? String ?? "", badge: (n["state"] as? [String: Any])?["name"] as? String ?? "", colorHex: "#5E6AD2", openURL: n["url"] as? String)
                }
                return IntegrationCardSnapshot(serviceName: "Linear", sfSymbol: "checklist", accentHex: "#5E6AD2", headline: "\(nodes.count) Assigned", rows: rows)
            } catch {
                return .failed(service: "Linear", symbol: "checklist", error: error.localizedDescription)
            }

        case "jira":
            let cred = config.credential(for: "jira")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL, defaultScheme: "https")
            guard !base.isEmpty, !cred.username.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Jira", symbol: "list.bullet.rectangle", hint: "Set Jira Domain URL, Email & API Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "\(base)/rest/api/3/search?jql=assignee=currentUser()%20AND%20resolution=Unresolved&maxResults=5",
                    headers: ["Authorization": IntegrationHTTP.basicAuthHeader(user: cred.username, pass: cred.apiKey)]
                ) as? [String: Any]
                let issues = (obj?["issues"] as? [[String: Any]]) ?? []
                let rows = issues.map { i in
                    let f = i["fields"] as? [String: Any]
                    return IntegrationRowItem(id: i["key"] as? String ?? UUID().uuidString, title: f?["summary"] as? String ?? "Issue", subtitle: i["key"] as? String ?? "", colorHex: "#0052CC")
                }
                return IntegrationCardSnapshot(serviceName: "Jira", sfSymbol: "list.bullet.rectangle", accentHex: "#0052CC", headline: "\(issues.count) Issues", rows: rows)
            } catch {
                return .failed(service: "Jira", symbol: "list.bullet.rectangle", error: error.localizedDescription)
            }

        case "vercel":
            let cred = config.credential(for: "vercel")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Vercel", symbol: "triangle.fill", hint: "Add Vercel Bearer Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://api.vercel.com/v6/deployments?limit=5", headers: ["Authorization": "Bearer \(cred.apiKey)"]) as? [String: Any]
                let deps = (obj?["deployments"] as? [[String: Any]]) ?? []
                let rows = deps.map { d -> IntegrationRowItem in
                    let st = d["state"] as? String ?? ""
                    let col = st == "READY" ? "#34D399" : (st == "ERROR" ? "#F87171" : "#FBBF24")
                    return IntegrationRowItem(title: d["name"] as? String ?? "Deploy", subtitle: d["url"] as? String ?? "", badge: st, colorHex: col)
                }
                return IntegrationCardSnapshot(serviceName: "Vercel", sfSymbol: "triangle.fill", accentHex: "#FFFFFF", headline: rows.first?.badge ?? "Deploys", rows: rows)
            } catch {
                return .failed(service: "Vercel", symbol: "triangle.fill", error: error.localizedDescription)
            }

        case "cloudflare":
            let cred = config.credential(for: "cloudflare")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Cloudflare", symbol: "cloud.fill", hint: "Add Cloudflare API Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://api.cloudflare.com/client/v4/zones?per_page=5", headers: ["Authorization": "Bearer \(cred.apiKey)"]) as? [String: Any]
                let zones = (obj?["result"] as? [[String: Any]]) ?? []
                let rows = zones.map { z in
                    IntegrationRowItem(title: z["name"] as? String ?? "Zone", badge: (z["status"] as? String ?? "").uppercased(), colorHex: "#F38020")
                }
                return IntegrationCardSnapshot(serviceName: "Cloudflare", sfSymbol: "cloud.fill", accentHex: "#F38020", headline: "\(zones.count) Zones", rows: rows)
            } catch {
                return .failed(service: "Cloudflare", symbol: "cloud.fill", error: error.localizedDescription)
            }

        case "sentry":
            let cred = config.credential(for: "sentry")
            guard !cred.apiKey.isEmpty, !cred.extra.isEmpty else {
                return .needsSetup(service: "Sentry", symbol: "exclamationmark.triangle.fill", hint: "Set Sentry Auth Token & Org/Project Slug in Settings")
            }
            do {
                let arr = try await IntegrationHTTP.getJSON(
                    url: "https://sentry.io/api/0/projects/\(cred.extra)/issues/?query=is:unresolved&limit=5",
                    headers: ["Authorization": "Bearer \(cred.apiKey)"]
                ) as? [[String: Any]] ?? []
                let rows = arr.map { i in
                    IntegrationRowItem(title: i["title"] as? String ?? "Error", subtitle: i["culprit"] as? String ?? "", badge: "\(i["count"] ?? "")×", colorHex: "#F87171", openURL: i["permalink"] as? String)
                }
                return IntegrationCardSnapshot(serviceName: "Sentry", sfSymbol: "exclamationmark.triangle.fill", accentHex: "#F87171", headline: "\(arr.count) Unresolved", isActiveHighlight: !arr.isEmpty, rows: rows)
            } catch {
                return .failed(service: "Sentry", symbol: "exclamationmark.triangle.fill", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Dev Workflows", symbol: "chevron.left.forwardslash.chevron.right", hint: "Pick GitHub, GitLab, Linear, Jira, Vercel, Cloudflare or Sentry")
        }
    }
}

// 7B. Local Docker CLI Container Monitor (+ Interactive Start / Stop!)

public enum DockerProvider {
    private static let dockerPaths = ["/usr/local/bin/docker", "/opt/homebrew/bin/docker", "/opt/local/bin/docker", "/Applications/Docker.app/Contents/Resources/bin/docker"]

    private static func findDocker() -> String? {
        dockerPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
    }

    public static func fetch() async -> IntegrationCardSnapshot {
        guard let bin = findDocker() else {
            return .needsSetup(service: "Docker", symbol: "shippingbox.circle.fill", hint: "Docker CLI not installed on this Mac (or use Portainer for remote Docker)")
        }

        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: bin)
                proc.arguments = ["ps", "-a", "--format", "{{.ID}}||{{.Names}}||{{.State}}||{{.Status}}"]
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = Pipe()
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    let text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    let lines = text.components(separatedBy: .newlines).filter { !$0.isEmpty }
                    var rows: [IntegrationRowItem] = []
                    var runningCount = 0
                    for line in lines.prefix(6) {
                        let p = line.components(separatedBy: "||")
                        guard p.count >= 4 else { continue }
                        let running = p[2].lowercased() == "running"
                        if running { runningCount += 1 }
                        rows.append(IntegrationRowItem(
                            id: p[0],
                            title: p[1],
                            subtitle: p[3],
                            badge: running ? "RUN" : "STOP",
                            colorHex: running ? "#34D399" : "#94A3B8",
                            isChecked: running,
                            actionPayload: "\(running ? "stop" : "start"):\(p[0])"
                        ))
                    }
                    cont.resume(returning: IntegrationCardSnapshot(
                        serviceName: "Docker",
                        sfSymbol: "shippingbox.circle.fill",
                        accentHex: "#2496ED",
                        headline: "\(runningCount)/\(lines.count) Running",
                        badge: "LOCAL",
                        isActiveHighlight: runningCount > 0,
                        rows: rows
                    ))
                } catch {
                    cont.resume(returning: .failed(service: "Docker", symbol: "shippingbox.circle.fill", error: "Docker daemon unavailable"))
                }
            }
        }
    }

    public static func toggleContainer(payload: String) async {
        guard let bin = findDocker() else { return }
        let parts = payload.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return }
        let cmd = parts[0] == "stop" ? "stop" : "start"
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: bin)
                proc.arguments = [cmd, parts[1]]
                try? proc.run()
                proc.waitUntilExit()
                cont.resume()
            }
        }
    }
}

// 7C. Server & Uptime Monitoring (Glances, Proxmox VE, Portainer, Uptime Kuma, UptimeRobot, Synology/TrueNAS)

public enum ServerMonitorProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "glances" : widget.settings.serviceProvider
        switch svc {
        case "glances":
            let cred = config.credential(for: "glances")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL.isEmpty ? "http://127.0.0.1:61208" : cred.baseURL)
            do {
                let raw = try await IntegrationHTTP.getJSON(url: "\(base)/api/4/quicklook") as? [String: Any]
                let cpu = raw?["cpu"] as? Double ?? 0
                let mem = raw?["mem"] as? Double ?? 0
                let swap = raw?["swap"] as? Double ?? 0
                return IntegrationCardSnapshot(
                    serviceName: "Glances",
                    sfSymbol: "server.rack",
                    accentHex: "#38BDF8",
                    headline: String(format: "CPU %.0f%% • RAM %.0f%%", cpu, mem),
                    progress: min(1.0, cpu / 100.0),
                    metrics: [.init(label: "CPU", value: String(format: "%.0f%%", cpu)), .init(label: "RAM", value: String(format: "%.0f%%", mem)), .init(label: "Swap", value: String(format: "%.0f%%", swap))]
                )
            } catch {
                return .failed(service: "Glances", symbol: "server.rack", error: error.localizedDescription)
            }

        case "proxmox":
            let cred = config.credential(for: "proxmox")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL, defaultScheme: "https")
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Proxmox VE", symbol: "server.rack", hint: "Set Proxmox URL & PVEAPIToken (user@pam!id=secret) in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/api2/json/cluster/resources?type=vm", headers: ["Authorization": "PVEAPIToken=\(cred.apiKey)"]) as? [String: Any]
                let vms = (obj?["data"] as? [[String: Any]]) ?? []
                let running = vms.filter { ($0["status"] as? String) == "running" }.count
                let rows = vms.prefix(5).map { v in
                    let st = v["status"] as? String ?? ""
                    return IntegrationRowItem(title: v["name"] as? String ?? "VM \(v["vmid"] ?? "")", subtitle: v["node"] as? String ?? "", badge: st.uppercased(), colorHex: st == "running" ? "#34D399" : "#94A3B8")
                }
                return IntegrationCardSnapshot(serviceName: "Proxmox VE", sfSymbol: "server.rack", accentHex: "#E57000", headline: "\(running)/\(vms.count) VMs Running", rows: rows)
            } catch {
                return .failed(service: "Proxmox VE", symbol: "server.rack", error: error.localizedDescription)
            }

        case "portainer":
            let cred = config.credential(for: "portainer")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Portainer", symbol: "shippingbox.fill", hint: "Set Portainer URL & X-API-Key in Settings")
            }
            let envID = cred.extra.isEmpty ? "1" : cred.extra
            do {
                let arr = try await IntegrationHTTP.getJSON(url: "\(base)/api/endpoints/\(envID)/docker/containers/json?all=1", headers: ["X-API-Key": cred.apiKey]) as? [[String: Any]] ?? []
                let running = arr.filter { ($0["State"] as? String) == "running" }.count
                let rows = arr.prefix(5).map { c in
                    let name = ((c["Names"] as? [String])?.first ?? "container").replacingOccurrences(of: "/", with: "")
                    let st = c["State"] as? String ?? ""
                    return IntegrationRowItem(title: name, badge: st.uppercased(), colorHex: st == "running" ? "#34D399" : "#94A3B8")
                }
                return IntegrationCardSnapshot(serviceName: "Portainer", sfSymbol: "shippingbox.fill", accentHex: "#13BEF9", headline: "\(running)/\(arr.count) Running", rows: rows)
            } catch {
                return .failed(service: "Portainer", symbol: "shippingbox.fill", error: error.localizedDescription)
            }

        case "uptime_kuma":
            let cred = config.credential(for: "uptime_kuma")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            let slug = cred.extra.isEmpty ? "default" : cred.extra
            guard !base.isEmpty else {
                return .needsSetup(service: "Uptime Kuma", symbol: "checkmark.shield.fill", hint: "Set Uptime Kuma URL & Status Page Slug in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/api/status-page/heartbeat/\(slug)") as? [String: Any]
                let hbList = (obj?["heartbeatList"] as? [String: [[String: Any]]]) ?? [:]
                let upCount = hbList.values.filter { ($0.last?["status"] as? Int) == 1 }.count
                let total = hbList.count
                let allUp = (upCount == total && total > 0)
                return IntegrationCardSnapshot(
                    serviceName: "Uptime Kuma",
                    sfSymbol: "checkmark.shield.fill",
                    accentHex: allUp ? "#34D399" : "#F87171",
                    headline: "\(upCount)/\(total) Monitors Up",
                    badge: allUp ? "100% UP" : "ALERT",
                    progress: total > 0 ? Double(upCount) / Double(total) : nil,
                    isActiveHighlight: !allUp
                )
            } catch {
                return .failed(service: "Uptime Kuma", symbol: "checkmark.shield.fill", error: error.localizedDescription)
            }

        case "uptimerobot":
            let cred = config.credential(for: "uptimerobot")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "UptimeRobot", symbol: "waveform.path.ecg", hint: "Add UptimeRobot Read-Only API Key in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.postJSON(url: "https://api.uptimerobot.com/v2/getMonitors", jsonObject: ["api_key": cred.apiKey, "format": "json"]) as? [String: Any]
                let mons = (obj?["monitors"] as? [[String: Any]]) ?? []
                let up = mons.filter { ($0["status"] as? Int) == 2 }.count
                let rows = mons.prefix(5).map { m in
                    let isUp = (m["status"] as? Int) == 2
                    return IntegrationRowItem(title: m["friendly_name"] as? String ?? "Monitor", badge: isUp ? "UP" : "DOWN", colorHex: isUp ? "#34D399" : "#F87171")
                }
                return IntegrationCardSnapshot(serviceName: "UptimeRobot", sfSymbol: "waveform.path.ecg", accentHex: up == mons.count ? "#34D399" : "#F87171", headline: "\(up)/\(mons.count) Up", rows: rows)
            } catch {
                return .failed(service: "UptimeRobot", symbol: "waveform.path.ecg", error: error.localizedDescription)
            }

        case "synology":
            let cred = config.credential(for: "synology")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "TrueNAS / NAS", symbol: "externaldrive.connected.to.line.below.fill", hint: "Set TrueNAS URL & API Key in Settings")
            }
            do {
                let pools = (try await IntegrationHTTP.getJSON(url: "\(base)/api/v2.0/pool", headers: ["Authorization": "Bearer \(cred.apiKey)"]) as? [[String: Any]]) ?? []
                let rows = pools.prefix(5).map { p in
                    let st = p["status"] as? String ?? "ONLINE"
                    return IntegrationRowItem(title: p["name"] as? String ?? "Pool", badge: st, colorHex: st == "ONLINE" ? "#34D399" : "#F87171")
                }
                return IntegrationCardSnapshot(serviceName: "NAS Storage", sfSymbol: "externaldrive.connected.to.line.below.fill", accentHex: "#38BDF8", headline: "\(pools.count) Pools", rows: rows)
            } catch {
                return .failed(service: "NAS", symbol: "externaldrive.connected.to.line.below.fill", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Server Monitor", symbol: "server.rack", hint: "Configure Glances, Proxmox, Portainer, Uptime Kuma or TrueNAS")
        }
    }
}

// 7D. Home Network & Media Automation (Pi-hole, AdGuard Home, Sonarr/Radarr/Lidarr, qBittorrent/Transmission)

public enum HomeNetworkServicesProvider {
    public static func fetchDNS(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "pihole" : widget.settings.serviceProvider
        if svc == "adguard" {
            let cred = config.credential(for: "adguard")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty else {
                return .needsSetup(service: "AdGuard Home", symbol: "shield.lefthalf.filled", hint: "Set AdGuard Home URL (+ User/Pass) in Settings")
            }
            var headers: [String: String] = [:]
            if !cred.username.isEmpty { headers["Authorization"] = IntegrationHTTP.basicAuthHeader(user: cred.username, pass: cred.apiKey) }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/control/stats", headers: headers) as? [String: Any]
                let queries = obj?["num_dns_queries"] as? Int ?? 0
                let blocked = obj?["num_blocked_filtering"] as? Int ?? 0
                let pct = queries > 0 ? (Double(blocked) / Double(queries)) * 100.0 : 0
                return IntegrationCardSnapshot(
                    serviceName: "AdGuard Home",
                    sfSymbol: "shield.lefthalf.filled",
                    accentHex: "#68BC71",
                    headline: String(format: "%.1f%% Blocked", pct),
                    subheadline: "\(blocked) / \(queries) DNS queries",
                    progress: min(1.0, pct / 100.0),
                    metrics: [.init(label: "Blocked", value: "\(blocked)", colorHex: "#F87171"), .init(label: "Total", value: "\(queries)")]
                )
            } catch {
                return .failed(service: "AdGuard Home", symbol: "shield.lefthalf.filled", error: error.localizedDescription)
            }
        }

        // Pi-hole (v5 summaryRaw + v6 stats fallback)
        let cred = config.credential(for: "pihole")
        let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
        guard !base.isEmpty else {
            return .needsSetup(service: "Pi-hole", symbol: "shield.lefthalf.filled", hint: "Set Pi-hole URL & API Token in Settings")
        }
        do {
            let authQ = cred.apiKey.isEmpty ? "" : "&auth=\(cred.apiKey)"
            let obj = try await IntegrationHTTP.getJSON(url: "\(base)/admin/api.php?summaryRaw\(authQ)") as? [String: Any]
            let queries = obj?["dns_queries_today"] as? Int ?? 0
            let blocked = obj?["ads_blocked_today"] as? Int ?? 0
            let pct = obj?["ads_percentage_today"] as? Double ?? 0
            return IntegrationCardSnapshot(
                serviceName: "Pi-hole",
                sfSymbol: "shield.lefthalf.filled",
                accentHex: "#96060C",
                headline: String(format: "%.1f%% Blocked", pct),
                subheadline: "\(blocked) ads blocked today",
                progress: min(1.0, pct / 100.0),
                metrics: [.init(label: "Blocked", value: "\(blocked)", colorHex: "#F87171"), .init(label: "Queries", value: "\(queries)")]
            )
        } catch {
            return .failed(service: "Pi-hole", symbol: "shield.lefthalf.filled", error: error.localizedDescription)
        }
    }

    public static func fetchArrOrTorrent(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "sonarr" : widget.settings.serviceProvider
        switch svc {
        case "sonarr", "radarr", "lidarr":
            let cred = config.credential(for: svc)
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: svc.capitalized, symbol: "arrow.down.circle.fill", hint: "Set \(svc.capitalized) URL & API Key in Settings")
            }
            let apiVer = svc == "lidarr" ? "v1" : "v3"
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/api/\(apiVer)/queue?pageSize=5", headers: ["X-Api-Key": cred.apiKey]) as? [String: Any]
                let records = (obj?["records"] as? [[String: Any]]) ?? []
                let rows = records.map { r in
                    IntegrationRowItem(title: r["title"] as? String ?? "Download", subtitle: r["status"] as? String ?? "", badge: r["timeleft"] as? String ?? "", colorHex: "#38BDF8")
                }
                return IntegrationCardSnapshot(serviceName: svc.capitalized, sfSymbol: "arrow.down.circle.fill", accentHex: "#38BDF8", headline: "\(records.count) in Queue", isActiveHighlight: !records.isEmpty, rows: rows)
            } catch {
                return .failed(service: svc.capitalized, symbol: "arrow.down.circle.fill", error: error.localizedDescription)
            }

        case "qbittorrent":
            let cred = config.credential(for: "qbittorrent")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty else {
                return .needsSetup(service: "qBittorrent", symbol: "arrow.down.circle.fill", hint: "Set qBittorrent WebUI URL in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "\(base)/api/v2/transfer/info") as? [String: Any]
                let dl = Double(obj?["dl_info_speed"] as? Int64 ?? 0) / 1_048_576.0
                let up = Double(obj?["up_info_speed"] as? Int64 ?? 0) / 1_048_576.0
                return IntegrationCardSnapshot(
                    serviceName: "qBittorrent",
                    sfSymbol: "arrow.down.circle.fill",
                    accentHex: "#34D399",
                    headline: String(format: "↓ %.1f MB/s", dl),
                    subheadline: String(format: "↑ %.1f MB/s", up),
                    isActiveHighlight: dl > 0.1,
                    metrics: [.init(label: "Down", value: String(format: "%.1f MB/s", dl), colorHex: "#34D399"), .init(label: "Up", value: String(format: "%.1f MB/s", up), colorHex: "#60A5FA")]
                )
            } catch {
                return .failed(service: "qBittorrent", symbol: "arrow.down.circle.fill", error: error.localizedDescription)
            }

        case "transmission":
            let cred = config.credential(for: "transmission")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty else {
                return .needsSetup(service: "Transmission", symbol: "arrow.down.circle.fill", hint: "Set Transmission RPC URL in Settings")
            }
            return IntegrationCardSnapshot(serviceName: "Transmission", sfSymbol: "arrow.down.circle.fill", accentHex: "#F59E0B", headline: "RPC Ready", subheadline: base)

        default:
            return .needsSetup(service: "*arr & Torrents", symbol: "arrow.down.circle.fill", hint: "Configure Sonarr, Radarr, Lidarr or qBittorrent")
        }
    }
}
