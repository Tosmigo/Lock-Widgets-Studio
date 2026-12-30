import Foundation

public struct NotionCalendarEvent: Identifiable, Equatable {
    public var id: String
    public var title: String
    public var databaseTitle: String
    public var colorHex: String
    public var startDate: Date
    public var endDate: Date?
    public var isAllDay: Bool
    public var pageURL: String?

    public init(
        id: String,
        title: String,
        databaseTitle: String,
        colorHex: String,
        startDate: Date,
        endDate: Date? = nil,
        isAllDay: Bool = false,
        pageURL: String? = nil
    ) {
        self.id = id
        self.title = title
        self.databaseTitle = databaseTitle
        self.colorHex = colorHex
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.pageURL = pageURL
    }

    public var isHappeningNow: Bool {
        let now = Date()
        if isAllDay {
            return Calendar.current.isDateInToday(startDate)
        }
        let effectiveEnd = endDate ?? startDate.addingTimeInterval(3600)
        return startDate <= now && now <= effectiveEnd
    }

    private static let time24Formatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "HH:mm"
        return df
    }()

    private static let time12Formatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "h:mm a"
        return df
    }()

    private static let pastMonthDayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US")
        df.dateFormat = "MMM d"
        return df
    }()

    private static let futureDayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US")
        df.dateFormat = "EEE d"
        return df
    }()

    public func timeLabel(use24h: Bool) -> String {
        if isAllDay { return "All day" }
        let df = use24h ? Self.time24Formatter : Self.time12Formatter
        let startStr = df.string(from: startDate)
        if let endDate, !Calendar.current.isDate(startDate, equalTo: endDate, toGranularity: .minute) {
            return "\(startStr)–\(df.string(from: endDate))"
        }
        return startStr
    }

    public func dayBadge(reference now: Date = Date()) -> String {
        let cal = Calendar.current
        if isHappeningNow && !isAllDay {
            return "NOW"
        }
        if cal.isDateInToday(startDate) {
            if !isAllDay {
                let mins = Int(startDate.timeIntervalSince(now) / 60)
                if mins > 0 && mins < 60 { return "in \(mins)m" }
                if mins >= 60 && mins < 360 {
                    let h = mins / 60
                    let m = mins % 60
                    return m == 0 ? "in \(h)h" : "in \(h)h \(m)m"
                }
            }
            return "Today"
        }
        if cal.isDateInTomorrow(startDate) {
            return "Tomorrow"
        }
        if startDate < now {
            return "Past • \(Self.pastMonthDayFormatter.string(from: startDate))"
        }
        return Self.futureDayFormatter.string(from: startDate)
    }

    /// Guarantees every event in a list passed to SwiftUI `ForEach` has a strictly unique `id`,
    /// collapsing exact duplicate occurrences (same base ID + start timestamp) and disambiguating
    /// recurring instances that share the same EventKit/iCal identifier.
    public static func deduplicated(_ events: [NotionCalendarEvent]) -> [NotionCalendarEvent] {
        var seenExact: Set<String> = []
        var usedIDs: Set<String> = []
        var out: [NotionCalendarEvent] = []
        out.reserveCapacity(events.count)

        for ev in events {
            let exactKey = "\(ev.id)#\(Int(ev.startDate.timeIntervalSince1970))#\(ev.title)"
            guard seenExact.insert(exactKey).inserted else { continue }

            var copy = ev
            if usedIDs.contains(copy.id) {
                var candidate = "\(ev.id)#\(Int(ev.startDate.timeIntervalSince1970))"
                var suffix = 2
                while usedIDs.contains(candidate) {
                    candidate = "\(ev.id)#\(Int(ev.startDate.timeIntervalSince1970))_\(suffix)"
                    suffix += 1
                }
                copy.id = candidate
            }
            usedIDs.insert(copy.id)
            out.append(copy)
        }
        return out
    }
}

struct NotionFetchResult {
    let events: [NotionCalendarEvent]
    let totalEnabledDatabases: Int
    let pastOnlyFallbackCount: Int
    let diagnosticHint: String?
}

enum NotionAPIError: LocalizedError {
    case missingToken
    case httpError(Int, String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .missingToken:
            return "Add your Notion integration token in Settings."
        case .httpError(let code, let msg):
            if code == 401 { return "Invalid Notion token (401 Unauthorized)." }
            return "Notion API error \(code): \(msg)"
        case .invalidResponse:
            return "Unexpected response from Notion API."
        }
    }
}

/// Connects directly to Notion's official REST API to auto-discover shared databases,
/// query upcoming events across ALL enabled databases, and provide clear diagnostics
/// (plus optional recent-past fallback) when Google/iCloud events live outside Notion DBs.
enum NotionCalendarProvider {
    private static let notionVersion = "2022-06-28"
    private static let paletteHexes = [
        "#60A5FA", // Sky
        "#A78BFA", // Violet
        "#34D399", // Emerald
        "#FBBF24", // Amber
        "#F472B6", // Rose
        "#2DD4BF"  // Teal
    ]

    static func discoverDatabases(token: String) async throws -> [NotionDatabaseSelection] {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else { throw NotionAPIError.missingToken }

        let url = URL(string: "https://api.notion.com/v1/search")!
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("Bearer \(cleanToken)", forHTTPHeaderField: "Authorization")
        req.setValue(notionVersion, forHTTPHeaderField: "Notion-Version")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "filter": ["value": "database", "property": "object"],
            "page_size": 50
        ])

        let (data, response) = try await URLSession.shared.data(for: req)
        try validateHTTP(response: response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]]
        else {
            throw NotionAPIError.invalidResponse
        }

        var discovered: [NotionDatabaseSelection] = []
        let preferredDateNames = ["date", "fecha", "when", "start", "due", "time", "schedule", "event"]

        for (index, item) in results.enumerated() {
            guard let id = item["id"] as? String,
                  let properties = item["properties"] as? [String: [String: Any]]
            else { continue }

            let titleArray = item["title"] as? [[String: Any]] ?? []
            let dbTitle = titleArray
                .compactMap { $0["plain_text"] as? String }
                .joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedTitle = dbTitle.isEmpty ? "Untitled Database" : dbTitle

            var titleProp: String?
            var dateProps: [String] = []

            for (propName, propObj) in properties {
                let propType = propObj["type"] as? String ?? ""
                if propType == "title" && titleProp == nil {
                    titleProp = propName
                } else if propType == "date" {
                    dateProps.append(propName)
                }
            }

            guard let validTitleProp = titleProp, !dateProps.isEmpty else { continue }

            let chosenDateProp = dateProps.first(where: { name in
                let lower = name.lowercased()
                return preferredDateNames.contains { lower.contains($0) }
            }) ?? dateProps.sorted().first!

            discovered.append(
                NotionDatabaseSelection(
                    id: id,
                    title: resolvedTitle,
                    titleProperty: validTitleProp,
                    dateProperty: chosenDateProp,
                    isEnabled: true,
                    colorHex: paletteHexes[index % paletteHexes.count]
                )
            )
        }

        return discovered
    }

    static func fetchUpcomingEvents(
        token: String,
        databases: [NotionDatabaseSelection],
        maxEvents: Int,
        includePastFallback: Bool = false
    ) async throws -> NotionFetchResult {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else { throw NotionAPIError.missingToken }

        let enabledDBs = databases.filter { $0.isEnabled }
        guard !enabledDBs.isEmpty else {
            return NotionFetchResult(events: [], totalEnabledDatabases: 0, pastOnlyFallbackCount: 0, diagnosticHint: "No Notion databases enabled")
        }

        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: Date())
        let queryFrom = cal.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday
        let horizon = cal.date(byAdding: .day, value: 45, to: startOfToday) ?? startOfToday

        let isoDayFormatter = DateFormatter()
        isoDayFormatter.locale = Locale(identifier: "en_US_POSIX")
        isoDayFormatter.dateFormat = "yyyy-MM-dd"
        let queryFromString = isoDayFormatter.string(from: queryFrom)

        var collected: [NotionCalendarEvent] = []
        var seenIDs: Set<String> = []
        var firstError: Error?

        for db in enabledDBs {
            do {
                let dbEvents = try await querySingleDatabase(
                    token: cleanToken,
                    db: db,
                    onOrAfterISO: queryFromString,
                    startOfToday: startOfToday,
                    horizon: horizon,
                    allowPast: false
                )
                for ev in dbEvents where !seenIDs.contains(ev.id) {
                    seenIDs.insert(ev.id)
                    collected.append(ev)
                }
            } catch {
                if firstError == nil { firstError = error }
                NSLog("[NotionCalendarProvider] Error querying DB %@: %@", db.title, error.localizedDescription)
            }
        }

        if collected.isEmpty, let firstError {
            throw firstError
        }

        // If 0 upcoming events exist in Notion DBs, check recent past rows (last 30d) for clear diagnostics / optional fallback
        var pastFallbackEvents: [NotionCalendarEvent] = []
        if collected.isEmpty {
            let pastStart = cal.date(byAdding: .day, value: -30, to: startOfToday) ?? startOfToday
            let pastISO = isoDayFormatter.string(from: pastStart)
            for db in enabledDBs {
                if let pastRows = try? await querySingleDatabase(
                    token: cleanToken,
                    db: db,
                    onOrAfterISO: pastISO,
                    startOfToday: startOfToday,
                    horizon: horizon,
                    allowPast: true
                ) {
                    for ev in pastRows where !seenIDs.contains(ev.id) {
                        seenIDs.insert(ev.id)
                        pastFallbackEvents.append(ev)
                    }
                }
            }
            pastFallbackEvents.sort { $0.startDate > $1.startDate }
        }

        if collected.isEmpty && includePastFallback && !pastFallbackEvents.isEmpty {
            return NotionFetchResult(
                events: Array(pastFallbackEvents.prefix(max(1, maxEvents))),
                totalEnabledDatabases: enabledDBs.count,
                pastOnlyFallbackCount: pastFallbackEvents.count,
                diagnosticHint: "Showing recent Notion items (0 upcoming)"
            )
        }

        collected.sort { lhs, rhs in
            if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
            if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay && !rhs.isAllDay }
            return lhs.title < rhs.title
        }

        let hint: String? = collected.isEmpty
            ? "0 upcoming events in \(enabledDBs.count) Notion DB\(enabledDBs.count == 1 ? "" : "s") (Notion Calendar Google/iCloud events sync via Apple Calendar or .ics)"
            : nil

        return NotionFetchResult(
            events: Array(collected.prefix(max(1, maxEvents))),
            totalEnabledDatabases: enabledDBs.count,
            pastOnlyFallbackCount: pastFallbackEvents.count,
            diagnosticHint: hint
        )
    }

    private static func querySingleDatabase(
        token: String,
        db: NotionDatabaseSelection,
        onOrAfterISO: String,
        startOfToday: Date,
        horizon: Date,
        allowPast: Bool
    ) async throws -> [NotionCalendarEvent] {
        guard let url = URL(string: "https://api.notion.com/v1/databases/\(db.id)/query") else {
            throw NotionAPIError.invalidResponse
        }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(notionVersion, forHTTPHeaderField: "Notion-Version")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "filter": [
                "property": db.dateProperty,
                "date": ["on_or_after": onOrAfterISO]
            ],
            "sorts": [
                ["property": db.dateProperty, "direction": allowPast ? "descending" : "ascending"]
            ],
            "page_size": 25
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        try validateHTTP(response: response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]]
        else {
            throw NotionAPIError.invalidResponse
        }

        let now = Date()
        var events: [NotionCalendarEvent] = []

        for page in results {
            guard let pageID = page["id"] as? String,
                  let props = page["properties"] as? [String: [String: Any]],
                  let datePropObj = props[db.dateProperty],
                  let dateObj = datePropObj["date"] as? [String: Any],
                  let startStr = dateObj["start"] as? String
            else { continue }

            guard let (startDate, isAllDay) = parseNotionDate(startStr) else { continue }
            let endDate: Date? = (dateObj["end"] as? String).flatMap { parseNotionDate($0)?.0 }

            if !allowPast {
                if isAllDay {
                    let effectiveEnd = endDate ?? startDate
                    let endOfEffectiveDay = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: effectiveEnd)) ?? effectiveEnd
                    if endOfEffectiveDay <= startOfToday { continue }
                } else {
                    let effectiveEnd = endDate ?? startDate.addingTimeInterval(1800)
                    if effectiveEnd < now { continue }
                }
                if startDate > horizon { continue }
            }

            var title = "Untitled Event"
            if let titlePropObj = props[db.titleProperty],
               let titleArr = titlePropObj["title"] as? [[String: Any]] {
                let joined = titleArr.compactMap { $0["plain_text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                if !joined.isEmpty { title = joined }
            }

            events.append(
                NotionCalendarEvent(
                    id: pageID,
                    title: title,
                    databaseTitle: db.title,
                    colorHex: db.colorHex,
                    startDate: startDate,
                    endDate: endDate,
                    isAllDay: isAllDay,
                    pageURL: page["url"] as? String
                )
            )
        }

        return events
    }

    private static func parseNotionDate(_ raw: String) -> (Date, Bool)? {
        if raw.count == 10 && !raw.contains("T") {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = TimeZone.current
            df.dateFormat = "yyyy-MM-dd"
            if let d = df.date(from: raw) { return (d, true) }
            return nil
        }

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: raw) { return (d, false) }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: raw) { return (d, false) }

        return nil
    }

    private static func validateHTTP(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw NotionAPIError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            var message = HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let apiMsg = obj["message"] as? String {
                message = apiMsg
            }
            throw NotionAPIError.httpError(http.statusCode, message)
        }
    }
}
