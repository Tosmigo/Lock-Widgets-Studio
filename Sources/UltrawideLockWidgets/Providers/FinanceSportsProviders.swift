import Foundation

// MARK: - Category 4: Finance, News & Sports

// 4A. Markets, Crypto & FX (Yahoo Finance free, Finnhub, Alpha Vantage, CoinGecko free, Coinbase, Binance, Frankfurter FX free)

public enum MarketsProvider {
    public struct StockQuote: Equatable {
        public let symbol: String
        public let price: Double
        public let prevClose: Double
        public let currency: String
        public let sparkline: [Double]

        public var changePercent: Double {
            guard prevClose > 0 else { return 0 }
            return ((price - prevClose) / prevClose) * 100.0
        }
    }

    public static func parseYahooChartJSON(_ json: [String: Any], fallbackSymbol: String) -> StockQuote? {
        guard let chart = json["chart"] as? [String: Any],
              let results = chart["result"] as? [[String: Any]],
              let first = results.first,
              let meta = first["meta"] as? [String: Any]
        else { return nil }

        let sym = (meta["symbol"] as? String) ?? fallbackSymbol
        let price = (meta["regularMarketPrice"] as? Double) ?? 0
        let prev = (meta["chartPreviousClose"] as? Double) ?? (meta["previousClose"] as? Double) ?? price
        let currency = (meta["currency"] as? String) ?? "USD"

        var closes: [Double] = []
        if let indicators = first["indicators"] as? [String: Any],
           let quoteArr = indicators["quote"] as? [[String: Any]],
           let rawCloses = quoteArr.first?["close"] as? [Any] {
            closes = rawCloses.compactMap { $0 as? Double }
        }
        return StockQuote(symbol: sym, price: price, prevClose: prev, currency: currency, sparkline: closes)
    }

    public static func fetchStocks(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "yahoo" : widget.settings.serviceProvider
        let rawSymbols = widget.settings.serviceQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let symbols = (rawSymbols.isEmpty ? "AAPL,NVDA,MSFT,SPY" : rawSymbols)
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            .filter { !$0.isEmpty }

        if svc == "finnhub" {
            let key = config.credential(for: "finnhub").apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else {
                return .needsSetup(service: "Finnhub", symbol: "chart.line.uptrend.xyaxis", hint: "Add Finnhub API Key in Settings or switch to Yahoo Finance (Free)")
            }
            var rows: [IntegrationRowItem] = []
            for sym in symbols.prefix(5) {
                if let obj = try? await IntegrationHTTP.getJSON(url: "https://finnhub.io/api/v1/quote?symbol=\(sym)&token=\(key)") as? [String: Any],
                   let cur = obj["c"] as? Double, cur > 0 {
                    let dp = obj["dp"] as? Double ?? 0
                    let col = dp >= 0 ? "#34D399" : "#F87171"
                    rows.append(IntegrationRowItem(id: sym, title: sym, value: String(format: "$%.2f", cur), badge: String(format: "%+.2f%%", dp), colorHex: col))
                }
            }
            return IntegrationCardSnapshot(serviceName: "Finnhub Markets", sfSymbol: "chart.line.uptrend.xyaxis", accentHex: "#34D399", headline: rows.first?.value ?? "—", rows: rows)
        }

        if svc == "alphavantage" {
            let key = config.credential(for: "alphavantage").apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else {
                return .needsSetup(service: "Alpha Vantage", symbol: "chart.line.uptrend.xyaxis", hint: "Add Alpha Vantage Key in Settings or use Yahoo Finance (Free)")
            }
            let sym = symbols.first ?? "AAPL"
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://www.alphavantage.co/query?function=GLOBAL_QUOTE&symbol=\(sym)&apikey=\(key)") as? [String: Any]
                let q = obj?["Global Quote"] as? [String: Any]
                let price = q?["05. price"] as? String ?? "—"
                let pct = q?["10. change percent"] as? String ?? ""
                return IntegrationCardSnapshot(serviceName: "Alpha Vantage • \(sym)", sfSymbol: "chart.line.uptrend.xyaxis", headline: "$\(price)", badge: pct)
            } catch {
                return .failed(service: "Alpha Vantage", symbol: "chart.line.uptrend.xyaxis", error: error.localizedDescription)
            }
        }

        // Default: Yahoo Finance v8 Chart (Free, Zero API Key, with real intraday sparklines!)
        var rows: [IntegrationRowItem] = []
        var firstSpark: [Double] = []
        var firstQuote: StockQuote? = nil

        for sym in symbols.prefix(5) {
            let encoded = sym.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sym
            let url = "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?interval=30m&range=1d"
            if let raw = try? await IntegrationHTTP.getJSON(url: url, headers: ["User-Agent": "Mozilla/5.0"]) as? [String: Any],
               let q = parseYahooChartJSON(raw, fallbackSymbol: sym) {
                if firstQuote == nil {
                    firstQuote = q
                    firstSpark = q.sparkline
                }
                let col = q.changePercent >= 0 ? "#34D399" : "#F87171"
                let sign = q.currency == "EUR" ? "€" : "$"
                rows.append(IntegrationRowItem(
                    id: q.symbol,
                    title: q.symbol,
                    subtitle: q.currency,
                    value: String(format: "%@%.2f", sign, q.price),
                    badge: String(format: "%+.2f%%", q.changePercent),
                    colorHex: col
                ))
            }
        }

        guard !rows.isEmpty else {
            return .failed(service: "Markets", symbol: "chart.line.uptrend.xyaxis", error: "Could not load quotes from Yahoo Finance")
        }
        let accent = (firstQuote?.changePercent ?? 0) >= 0 ? "#34D399" : "#F87171"
        return IntegrationCardSnapshot(
            serviceName: "Markets",
            sfSymbol: "chart.line.uptrend.xyaxis",
            accentHex: accent,
            headline: firstQuote.map { "\($0.symbol) \(String(format: "%.2f", $0.price))" } ?? "",
            badge: firstQuote.map { String(format: "%+.2f%%", $0.changePercent) } ?? "",
            sparkline: firstSpark,
            rows: rows
        )
    }

    public static func fetchCryptoOrFX(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "coingecko" : widget.settings.serviceProvider
        let vs = widget.settings.serviceExtra.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().isEmpty
            ? "eur"
            : widget.settings.serviceExtra.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let symSign = vs == "eur" ? "€" : (vs == "gbp" ? "£" : "$")

        if svc == "fx" {
            let query = widget.settings.serviceQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = query.split(separator: ":", maxSplits: 1).map(String.init)
            let base = (parts.first?.isEmpty == false ? parts[0] : "EUR").uppercased()
            let targets = (parts.count > 1 && !parts[1].isEmpty ? parts[1] : "USD,GBP,JPY,CHF").uppercased()
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://api.frankfurter.app/latest?from=\(base)&to=\(targets)") as? [String: Any]
                let rates = (obj?["rates"] as? [String: Double]) ?? [:]
                let dateStr = obj?["date"] as? String ?? "ECB"
                let rows = rates.sorted { $0.key < $1.key }.map { (code, rate) in
                    IntegrationRowItem(id: code, title: "\(base) → \(code)", value: String(format: "%.4f", rate), colorHex: "#38BDF8")
                }
                return IntegrationCardSnapshot(serviceName: "Currency FX • \(base)", sfSymbol: "eurosign.circle.fill", accentHex: "#38BDF8", headline: rows.first.map { "\($0.title) \($0.value)" } ?? base, subheadline: "ECB Reference • \(dateStr)", badge: "LIVE", rows: rows)
            } catch {
                return .failed(service: "Currency FX", symbol: "eurosign.circle.fill", error: error.localizedDescription)
            }
        }

        if svc == "coinbase" {
            let pair = widget.settings.serviceQuery.isEmpty ? "BTC-EUR" : widget.settings.serviceQuery.uppercased()
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://api.coinbase.com/v2/prices/\(pair)/spot") as? [String: Any]
                let data = obj?["data"] as? [String: Any]
                let amt = data?["amount"] as? String ?? "—"
                let cur = data?["currency"] as? String ?? ""
                return IntegrationCardSnapshot(serviceName: "Coinbase Spot", sfSymbol: "bitcoinsign.circle.fill", accentHex: "#0052FF", headline: "\(amt) \(cur)", subheadline: pair, badge: "SPOT")
            } catch {
                return .failed(service: "Coinbase", symbol: "bitcoinsign.circle.fill", error: error.localizedDescription)
            }
        }

        if svc == "binance" {
            let pair = widget.settings.serviceQuery.isEmpty ? "BTCEUR" : widget.settings.serviceQuery.uppercased()
            do {
                let obj = try await IntegrationHTTP.getJSON(url: "https://api.binance.com/api/v3/ticker/24hr?symbol=\(pair)") as? [String: Any]
                let last = Double(obj?["lastPrice"] as? String ?? "") ?? 0
                let pct = Double(obj?["priceChangePercent"] as? String ?? "") ?? 0
                let col = pct >= 0 ? "#34D399" : "#F87171"
                return IntegrationCardSnapshot(serviceName: "Binance • \(pair)", sfSymbol: "bitcoinsign.circle.fill", accentHex: col, headline: String(format: "%.2f", last), badge: String(format: "%+.2f%%", pct))
            } catch {
                return .failed(service: "Binance", symbol: "bitcoinsign.circle.fill", error: error.localizedDescription)
            }
        }

        // Default: CoinGecko Public API (Free, Zero API Key!)
        let coins = widget.settings.serviceQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "bitcoin,ethereum,solana"
            : widget.settings.serviceQuery.lowercased().replacingOccurrences(of: " ", with: "")
        do {
            let obj = try await IntegrationHTTP.getJSON(url: "https://api.coingecko.com/api/v3/simple/price?ids=\(coins)&vs_currencies=\(vs)&include_24hr_change=true") as? [String: [String: Any]] ?? [:]
            let ordered = coins.split(separator: ",").map(String.init)
            let rows = ordered.compactMap { cid -> IntegrationRowItem? in
                guard let info = obj[cid], let price = info[vs] as? Double else { return nil }
                let chg = info["\(vs)_24h_change"] as? Double ?? 0
                let col = chg >= 0 ? "#34D399" : "#F87171"
                let formattedPrice = price >= 100 ? String(format: "%@%.0f", symSign, price) : String(format: "%@%.2f", symSign, price)
                return IntegrationRowItem(id: cid, title: cid.capitalized, value: formattedPrice, badge: String(format: "%+.1f%%", chg), colorHex: col)
            }
            return IntegrationCardSnapshot(
                serviceName: "Crypto (\(vs.uppercased()))",
                sfSymbol: "bitcoinsign.circle.fill",
                accentHex: "#F59E0B",
                headline: rows.first.map { "\($0.title) \($0.value)" } ?? "Crypto",
                badge: "24H",
                rows: rows
            )
        } catch {
            return .failed(service: "CoinGecko", symbol: "bitcoinsign.circle.fill", error: error.localizedDescription)
        }
    }
}

// 4B. Personal Finance (YNAB, Firefly III, Actual Budget)

public enum PersonalFinanceProvider {
    public static func fetch(widget: WidgetInstance, config: AppConfig) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "ynab" : widget.settings.serviceProvider
        switch svc {
        case "ynab":
            let cred = config.credential(for: "ynab")
            guard !cred.apiKey.isEmpty else {
                return .needsSetup(service: "YNAB", symbol: "creditcard.fill", hint: "Add YNAB Personal Access Token in Settings")
            }
            let budgetID = cred.extra.isEmpty ? "last-used" : cred.extra
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "https://api.ynab.com/v1/budgets/\(budgetID)/accounts",
                    headers: ["Authorization": "Bearer \(cred.apiKey)"]
                ) as? [String: Any]
                let accts = ((obj?["data"] as? [String: Any])?["accounts"] as? [[String: Any]]) ?? []
                let openAccts = accts.filter { ($0["closed"] as? Bool) != true }
                let rows = openAccts.prefix(5).map { a -> IntegrationRowItem in
                    let milli = a["balance"] as? Int ?? 0
                    let bal = Double(milli) / 1000.0
                    return IntegrationRowItem(title: a["name"] as? String ?? "Account", value: String(format: "%.2f", bal), colorHex: bal >= 0 ? "#34D399" : "#F87171")
                }
                let net = openAccts.reduce(0.0) { $0 + Double($1["balance"] as? Int ?? 0) / 1000.0 }
                return IntegrationCardSnapshot(serviceName: "YNAB", sfSymbol: "creditcard.fill", accentHex: "#34D399", headline: String(format: "%.2f", net), subheadline: "\(openAccts.count) open accounts", rows: rows)
            } catch {
                return .failed(service: "YNAB", symbol: "creditcard.fill", error: error.localizedDescription)
            }

        case "firefly":
            let cred = config.credential(for: "firefly")
            let base = IntegrationHTTP.cleanBaseURL(cred.baseURL)
            guard !base.isEmpty, !cred.apiKey.isEmpty else {
                return .needsSetup(service: "Firefly III", symbol: "banknote.fill", hint: "Set Firefly III URL & Personal Access Token in Settings")
            }
            do {
                let obj = try await IntegrationHTTP.getJSON(
                    url: "\(base)/api/v1/accounts?type=asset",
                    headers: ["Authorization": "Bearer \(cred.apiKey)", "Accept": "application/json"]
                ) as? [String: Any]
                let data = (obj?["data"] as? [[String: Any]]) ?? []
                let rows = data.prefix(5).map { item -> IntegrationRowItem in
                    let attrs = item["attributes"] as? [String: Any]
                    let name = attrs?["name"] as? String ?? "Asset"
                    let bal = attrs?["current_balance"] as? String ?? "0"
                    let sym = attrs?["currency_symbol"] as? String ?? "€"
                    return IntegrationRowItem(title: name, value: "\(sym)\(bal)", colorHex: "#34D399")
                }
                return IntegrationCardSnapshot(serviceName: "Firefly III", sfSymbol: "banknote.fill", accentHex: "#34D399", headline: "\(data.count) Accounts", rows: rows)
            } catch {
                return .failed(service: "Firefly III", symbol: "banknote.fill", error: error.localizedDescription)
            }

        default:
            return .needsSetup(service: "Personal Finance", symbol: "creditcard.fill", hint: "Configure YNAB or Firefly III in Settings")
        }
    }
}

// 4C. Reddit & Hacker News (Zero API Key!)

public enum RedditProvider {
    public static func fetch(widget: WidgetInstance) async -> IntegrationCardSnapshot {
        let sub = widget.settings.subreddit.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = sub.isEmpty ? "technology" : sub.replacingOccurrences(of: "r/", with: "")

        if target.lowercased() == "hackernews" || target.lowercased() == "hn" {
            do {
                let ids = (try await IntegrationHTTP.getJSON(url: "https://hacker-news.firebaseio.com/v0/topstories.json") as? [Int]) ?? []
                var rows: [IntegrationRowItem] = []
                for id in ids.prefix(max(3, min(6, widget.settings.rssMaxItems))) {
                    if let story = try? await IntegrationHTTP.getJSON(url: "https://hacker-news.firebaseio.com/v0/item/\(id).json") as? [String: Any] {
                        let title = story["title"] as? String ?? "Story"
                        let score = story["score"] as? Int ?? 0
                        let url = (story["url"] as? String) ?? "https://news.ycombinator.com/item?id=\(id)"
                        rows.append(IntegrationRowItem(id: "\(id)", title: title, badge: "▲\(score)", colorHex: "#FF6600", openURL: url))
                    }
                }
                return IntegrationCardSnapshot(serviceName: "Hacker News", sfSymbol: "flame.fill", accentHex: "#FF6600", headline: "Top Stories", rows: rows)
            } catch {
                return .failed(service: "Hacker News", symbol: "flame.fill", error: error.localizedDescription)
            }
        }

        do {
            let obj = try await IntegrationHTTP.getJSON(
                url: "https://www.reddit.com/r/\(target)/hot.json?limit=\(max(4, widget.settings.rssMaxItems))",
                headers: ["User-Agent": "macOS:LockWidgetsStudio:3.0"]
            ) as? [String: Any]
            let children = ((obj?["data"] as? [String: Any])?["children"] as? [[String: Any]]) ?? []
            let rows = children.compactMap { c -> IntegrationRowItem? in
                guard let d = c["data"] as? [String: Any], (d["stickied"] as? Bool) != true else { return nil }
                let title = d["title"] as? String ?? ""
                let score = d["ups"] as? Int ?? 0
                let perm = d["permalink"] as? String ?? ""
                return IntegrationRowItem(id: d["id"] as? String ?? UUID().uuidString, title: title, subtitle: "u/\(d["author"] as? String ?? "")", badge: "▲\(score)", colorHex: "#FF4500", openURL: "https://reddit.com\(perm)")
            }
            return IntegrationCardSnapshot(serviceName: "r/\(target)", sfSymbol: "bubble.left.and.bubble.right.fill", accentHex: "#FF4500", headline: "Hot Posts", rows: Array(rows.prefix(widget.settings.rssMaxItems)))
        } catch {
            return .failed(service: "r/\(target)", symbol: "bubble.left.and.bubble.right.fill", error: error.localizedDescription)
        }
    }
}

// 4D. Live Sports (ESPN Free Scoreboards + Formula 1 Jolpica/Ergast Free Standings & Next Race!)

public enum SportsProvider {
    public struct F1DriverStanding: Equatable {
        public let position: String
        public let code: String
        public let fullName: String
        public let team: String
        public let points: String
    }

    public static func parseF1StandingsJSON(_ json: [String: Any]) -> [F1DriverStanding] {
        guard let mr = json["MRData"] as? [String: Any],
              let table = mr["StandingsTable"] as? [String: Any],
              let lists = table["StandingsLists"] as? [[String: Any]],
              let drivers = lists.first?["DriverStandings"] as? [[String: Any]]
        else { return [] }

        return drivers.prefix(6).map { d in
            let pos = d["position"] as? String ?? ""
            let pts = d["points"] as? String ?? "0"
            let drv = d["Driver"] as? [String: Any]
            let code = drv?["code"] as? String ?? (drv?["familyName"] as? String ?? "DRV")
            let fullName = "\(drv?["givenName"] as? String ?? "") \(drv?["familyName"] as? String ?? "")".trimmingCharacters(in: .whitespaces)
            let constructors = (d["Constructors"] as? [[String: Any]]) ?? []
            let team = constructors.first?["name"] as? String ?? ""
            return F1DriverStanding(position: pos, code: code, fullName: fullName, team: team, points: pts)
        }
    }

    public static func fetch(widget: WidgetInstance) async -> IntegrationCardSnapshot {
        let svc = widget.settings.serviceProvider.isEmpty ? "f1" : widget.settings.serviceProvider

        if svc == "f1" {
            do {
                let standingsRaw = try await IntegrationHTTP.getJSON(url: "https://api.jolpi.ca/ergast/f1/current/driverStandings.json") as? [String: Any] ?? [:]
                let standings = parseF1StandingsJSON(standingsRaw)

                // Also fetch next scheduled Grand Prix
                var nextRaceLabel = "Formula 1 Championship"
                if let nextRaw = try? await IntegrationHTTP.getJSON(url: "https://api.jolpi.ca/ergast/f1/current/next.json") as? [String: Any],
                   let mr = nextRaw["MRData"] as? [String: Any],
                   let rt = mr["RaceTable"] as? [String: Any],
                   let races = rt["Races"] as? [[String: Any]],
                   let nextRace = races.first {
                    let rName = nextRace["raceName"] as? String ?? ""
                    let rDate = nextRace["date"] as? String ?? ""
                    nextRaceLabel = "Next: \(rName) (\(rDate))"
                }

                let rows = standings.map { d in
                    IntegrationRowItem(id: d.code + d.position, title: "P\(d.position)  \(d.fullName)", subtitle: d.team, value: "\(d.points) pts", badge: d.code, colorHex: d.position == "1" ? "#FBBF24" : "#EF4444")
                }
                return IntegrationCardSnapshot(
                    serviceName: "Formula 1",
                    sfSymbol: "flag.checkered",
                    accentHex: "#E10600",
                    headline: standings.first.map { "P1 \($0.fullName) • \($0.points) pts" } ?? "F1 Standings",
                    subheadline: nextRaceLabel,
                    badge: "F1",
                    rows: rows
                )
            } catch {
                return .failed(service: "Formula 1", symbol: "flag.checkered", error: error.localizedDescription)
            }
        }

        // ESPN Free Live Scoreboards (Soccer / NBA / NFL)
        let espnPath: String = {
            switch svc {
            case "espn_nba": return "basketball/nba"
            case "espn_nfl": return "football/nfl"
            default:
                let league = widget.settings.serviceQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                return "soccer/\(league.isEmpty ? "esp.1" : league)"
            }
        }()

        do {
            let obj = try await IntegrationHTTP.getJSON(url: "https://site.api.espn.com/apis/site/v2/sports/\(espnPath)/scoreboard") as? [String: Any]
            let leagueName = ((obj?["leagues"] as? [[String: Any]])?.first?["abbreviation"] as? String) ?? svc.uppercased()
            let events = (obj?["events"] as? [[String: Any]]) ?? []
            let rows = events.prefix(5).map { ev -> IntegrationRowItem in
                let shortName = ev["shortName"] as? String ?? ev["name"] as? String ?? "Match"
                let comp = (ev["competitions"] as? [[String: Any]])?.first
                let competitors = (comp?["competitors"] as? [[String: Any]]) ?? []
                let scoreText: String = {
                    if competitors.count >= 2 {
                        let s0 = competitors[0]["score"] as? String ?? "0"
                        let s1 = competitors[1]["score"] as? String ?? "0"
                        return "\(s0)–\(s1)"
                    }
                    return ""
                }()
                let status = ((ev["status"] as? [String: Any])?["type"] as? [String: Any])?["shortDetail"] as? String ?? ""
                let live = (((ev["status"] as? [String: Any])?["type"] as? [String: Any])?["state"] as? String) == "in"
                return IntegrationRowItem(id: ev["id"] as? String ?? UUID().uuidString, title: shortName, subtitle: status, value: scoreText, badge: live ? "LIVE" : "", colorHex: live ? "#34D399" : "#60A5FA")
            }
            return IntegrationCardSnapshot(
                serviceName: "ESPN • \(leagueName)",
                sfSymbol: "sportscourt.fill",
                accentHex: "#34D399",
                headline: "\(events.count) Fixtures",
                isActiveHighlight: rows.contains(where: { $0.badge == "LIVE" }),
                rows: rows
            )
        } catch {
            return .failed(service: "ESPN Sports", symbol: "sportscourt.fill", error: error.localizedDescription)
        }
    }
}
