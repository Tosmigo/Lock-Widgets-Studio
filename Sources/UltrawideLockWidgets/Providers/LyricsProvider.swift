import Foundation

public struct LyricLine: Identifiable, Equatable {
    public let id: Int
    public let time: Double? // nil for unsynced plain lyrics
    public let text: String

    public init(id: Int, time: Double?, text: String) {
        self.id = id
        self.time = time
        self.text = text
    }
}

public struct TrackLyricsResult: Equatable {
    public enum Status: Equatable {
        case synced
        case plain
        case instrumental
        case notFound
    }

    public let trackID: String
    public let status: Status
    public let lines: [LyricLine]

    public func activeLineIndex(at seconds: Double) -> Int? {
        guard status == .synced, !lines.isEmpty else { return nil }
        var active: Int? = nil
        for (idx, line) in lines.enumerated() {
            if let t = line.time, t <= seconds + 0.25 {
                active = idx
            } else if let t = line.time, t > seconds + 0.25 {
                break
            }
        }
        return active
    }
}

/// Fetches free, zero-API-key synchronized LRC lyrics from LRCLIB (https://lrclib.net).
public actor LyricsProvider {
    private var cache: [String: TrackLyricsResult] = [:]

    private struct LRCLibResponse: Decodable {
        let instrumental: Bool?
        let syncedLyrics: String?
        let plainLyrics: String?
    }

    public init() {}

    public func fetchLyrics(
        trackID: String,
        trackName: String,
        artistName: String,
        albumName: String,
        durationSeconds: Double
    ) async -> TrackLyricsResult {
        if let cached = cache[trackID] {
            return cached
        }

        guard !trackName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return TrackLyricsResult(trackID: trackID, status: .notFound, lines: [])
        }

        // 1. Exact match via /api/get
        if let exact = await queryGet(track: trackName, artist: artistName, album: albumName, duration: durationSeconds) {
            let result = buildResult(trackID: trackID, from: exact)
            cache[trackID] = result
            return result
        }

        // 2. Fallback search via /api/search
        if let fallback = await querySearch(track: trackName, artist: artistName) {
            let result = buildResult(trackID: trackID, from: fallback)
            cache[trackID] = result
            return result
        }

        let empty = TrackLyricsResult(trackID: trackID, status: .notFound, lines: [])
        cache[trackID] = empty
        return empty
    }

    private func queryGet(track: String, artist: String, album: String, duration: Double) async -> LRCLibResponse? {
        var comps = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "track_name", value: track),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        if !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
        if duration > 10 { items.append(URLQueryItem(name: "duration", value: String(Int(round(duration))))) }
        comps.queryItems = items

        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("UltrawideLockWidgets/2.0 (macOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              http.statusCode == 200
        else { return nil }

        return try? JSONDecoder().decode(LRCLibResponse.self, from: data)
    }

    private func querySearch(track: String, artist: String) async -> LRCLibResponse? {
        var comps = URLComponents(string: "https://lrclib.net/api/search")!
        comps.queryItems = [
            URLQueryItem(name: "track_name", value: track),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("UltrawideLockWidgets/2.0 (macOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              http.statusCode == 200,
              let list = try? JSONDecoder().decode([LRCLibResponse].self, from: data)
        else { return nil }

        return list.first(where: { !($0.syncedLyrics ?? "").isEmpty }) ?? list.first
    }

    private func buildResult(trackID: String, from response: LRCLibResponse) -> TrackLyricsResult {
        if response.instrumental == true {
            return TrackLyricsResult(trackID: trackID, status: .instrumental, lines: [])
        }
        if let synced = response.syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = Self.parseLRC(synced)
            if !parsed.isEmpty {
                return TrackLyricsResult(trackID: trackID, status: .synced, lines: parsed)
            }
        }
        if let plain = response.plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = plain
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .enumerated()
                .map { LyricLine(id: $0.offset, time: nil, text: $0.element) }
            if !lines.isEmpty {
                return TrackLyricsResult(trackID: trackID, status: .plain, lines: lines)
            }
        }
        return TrackLyricsResult(trackID: trackID, status: .notFound, lines: [])
    }

    /// Parses standard `[MM:SS.xx]` / `[MM:SS.xxx]` LRC synced lyrics into chronological lines.
    public static func parseLRC(_ raw: String) -> [LyricLine] {
        var entries: [(Double, String)] = []
        let pattern = #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        for line in raw.components(separatedBy: .newlines) {
            let nsLine = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            guard !matches.isEmpty else { continue }

            let lastEnd = matches.last!.range.location + matches.last!.range.length
            let text = nsLine.substring(from: lastEnd).trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }

            for m in matches {
                let minStr = nsLine.substring(with: m.range(at: 1))
                let secStr = nsLine.substring(with: m.range(at: 2))
                var frac: Double = 0
                if m.range(at: 3).location != NSNotFound {
                    let fracStr = nsLine.substring(with: m.range(at: 3))
                    if let fVal = Double(fracStr) {
                        frac = fracStr.count == 3 ? fVal / 1000.0 : (fracStr.count == 2 ? fVal / 100.0 : fVal / 10.0)
                    }
                }
                if let mins = Double(minStr), let secs = Double(secStr) {
                    entries.append((mins * 60.0 + secs + frac, text))
                }
            }
        }

        entries.sort { $0.0 < $1.0 }
        return entries.enumerated().map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) }
    }
}
