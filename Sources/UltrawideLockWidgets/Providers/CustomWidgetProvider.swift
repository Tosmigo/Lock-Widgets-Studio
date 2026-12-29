import Foundation

public struct CustomWidgetOutput: Equatable {
    public struct MetricRow: Identifiable, Equatable {
        public var id: String { key + value }
        public var key: String
        public var value: String
        public init(key: String, value: String) { self.key = key; self.value = value }
    }

    public var primaryText: String = "Running..."
    public var metrics: [MetricRow] = []
    public var progress: Double? = nil
    public var history: [Double] = []
    public var error: String? = nil
    public var updatedAt: Date = Date()

    public init(
        primaryText: String = "Running...",
        metrics: [MetricRow] = [],
        progress: Double? = nil,
        history: [Double] = [],
        error: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.primaryText = primaryText
        self.metrics = metrics
        self.progress = progress
        self.history = history
        self.error = error
        self.updatedAt = updatedAt
    }
}

/// Power-user Universal REST/JSON API (custom headers, multi-path dot extraction, sparkline history) & Shell Script engine.
@MainActor
final class CustomWidgetProvider: ObservableObject {
    @Published var outputs: [UUID: CustomWidgetOutput] = [:]

    private var lastRunTimes: [UUID: Date] = [:]
    private var historyByWidget: [UUID: [Double]] = [:]

    func tick(widgets: [WidgetInstance]) {
        let now = Date()
        for w in widgets where w.kind == .customCommand {
            let interval = Double(max(5, w.refreshIntervalOverrideSeconds ?? w.settings.customRefreshSeconds))
            if let last = lastRunTimes[w.id], now.timeIntervalSince(last) < interval {
                continue
            }
            lastRunTimes[w.id] = now
            Task { await refresh(widget: w) }
        }
    }

    func refresh(widget: WidgetInstance) async {
        lastRunTimes[widget.id] = Date()
        var result: CustomWidgetOutput
        switch widget.settings.customMode {
        case .shell:
            result = await Self.runShell(widget.settings.customShellCommand)
        case .httpJSON:
            result = await Self.fetchJSON(
                urlStr: widget.settings.customHTTPURL,
                headersRaw: widget.settings.customHTTPHeaders,
                jsonPath: widget.settings.customJSONPath,
                prefix: widget.settings.customValuePrefix,
                suffix: widget.settings.customValueSuffix
            )
        }

        // Maintain sparkline history if primary value is numeric
        let numericClean = result.primaryText
            .replacingOccurrences(of: widget.settings.customValuePrefix, with: "")
            .replacingOccurrences(of: widget.settings.customValueSuffix, with: "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let val = Double(numericClean) {
            var hist = historyByWidget[widget.id] ?? []
            hist.append(val)
            if hist.count > 24 { hist.removeFirst() }
            historyByWidget[widget.id] = hist
            result.history = hist
        } else if let existing = historyByWidget[widget.id] {
            result.history = existing
        }

        outputs[widget.id] = result
    }

    private static func runShell(_ command: String) async -> CustomWidgetOutput {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return CustomWidgetOutput(primaryText: "", error: "No shell command set")
        }

        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
                proc.arguments = ["-lc", trimmed]
                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe

                do {
                    try proc.run()
                    let deadline = Date().addingTimeInterval(6)
                    while proc.isRunning && Date() < deadline {
                        Thread.sleep(forTimeInterval: 0.05)
                    }
                    if proc.isRunning {
                        proc.terminate()
                        cont.resume(returning: CustomWidgetOutput(primaryText: "", error: "Command timed out (6s)"))
                        return
                    }

                    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                    let text = (String(data: outData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    cont.resume(returning: parseShellOutput(text))
                } catch {
                    cont.resume(returning: CustomWidgetOutput(primaryText: "", error: error.localizedDescription))
                }
            }
        }
    }

    nonisolated public static func parseShellOutput(_ text: String) -> CustomWidgetOutput {
        guard !text.isEmpty else {
            return CustomWidgetOutput(primaryText: "(no output)")
        }

        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var metrics: [CustomWidgetOutput.MetricRow] = []
        var plainLines: [String] = []
        var progress: Double? = nil

        for line in lines {
            if let eq = line.firstIndex(of: "="), eq != line.startIndex {
                let k = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
                let v = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                if k.uppercased() == "PROGRESS", let num = Double(v.replacingOccurrences(of: "%", with: "")) {
                    progress = max(0, min(1, num > 1 ? num / 100.0 : num))
                } else if k.count <= 24 {
                    metrics.append(.init(key: k, value: v))
                } else {
                    plainLines.append(line)
                }
            } else {
                plainLines.append(line)
            }
        }

        return CustomWidgetOutput(
            primaryText: plainLines.joined(separator: "\n"),
            metrics: metrics,
            progress: progress,
            error: nil,
            updatedAt: Date()
        )
    }

    private static func fetchJSON(
        urlStr: String,
        headersRaw: String,
        jsonPath: String,
        prefix: String,
        suffix: String
    ) async -> CustomWidgetOutput {
        guard let url = URL(string: urlStr.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return CustomWidgetOutput(primaryText: "", error: "Invalid URL")
        }

        do {
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            // Parse optional custom headers ("Header: Value" separated by newline or semicolon)
            let headerTokens = headersRaw
                .replacingOccurrences(of: ";", with: "\n")
                .components(separatedBy: .newlines)
            for line in headerTokens {
                let parts = line.split(separator: ":", maxSplits: 1)
                if parts.count == 2 {
                    let k = String(parts[0]).trimmingCharacters(in: .whitespaces)
                    let v = String(parts[1]).trimmingCharacters(in: .whitespaces)
                    if !k.isEmpty { req.setValue(v, forHTTPHeaderField: k) }
                }
            }

            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                return CustomWidgetOutput(primaryText: "", error: "HTTP \(code)")
            }

            let obj = try JSONSerialization.jsonObject(with: data)
            let pathLines = jsonPath
                .replacingOccurrences(of: ";", with: "\n")
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }

            // Multi-path mode: "Label=data.price"
            if pathLines.count > 1 || (pathLines.first?.contains("=") == true) {
                var rows: [CustomWidgetOutput.MetricRow] = []
                for spec in pathLines {
                    if let eq = spec.firstIndex(of: "=") {
                        let label = String(spec[..<eq]).trimmingCharacters(in: .whitespaces)
                        let p = String(spec[spec.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                        let val = extractJSONPath(p, from: obj) ?? "—"
                        rows.append(.init(key: label, value: "\(prefix)\(val)\(suffix)"))
                    } else if let val = extractJSONPath(spec, from: obj) {
                        rows.append(.init(key: spec, value: "\(prefix)\(val)\(suffix)"))
                    }
                }
                return CustomWidgetOutput(primaryText: rows.first?.value ?? "", metrics: rows, updatedAt: Date())
            }

            if let singlePath = pathLines.first, let val = extractJSONPath(singlePath, from: obj) {
                return CustomWidgetOutput(primaryText: "\(prefix)\(val)\(suffix)", updatedAt: Date())
            } else {
                return CustomWidgetOutput(primaryText: "", error: "Path '\(jsonPath)' not found")
            }
        } catch {
            return CustomWidgetOutput(primaryText: "", error: error.localizedDescription)
        }
    }

    nonisolated public static func extractJSONPath(_ path: String, from root: Any) -> String? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ".").map(String.init)
        var current: Any = root
        for part in parts {
            if let dict = current as? [String: Any], let next = dict[part] {
                current = next
            } else if let arr = current as? [Any], let idx = Int(part), idx >= 0, idx < arr.count {
                current = arr[idx]
            } else {
                return nil
            }
        }
        if let s = current as? String { return s }
        if let n = current as? NSNumber { return n.stringValue }
        return "\(current)"
    }
}
