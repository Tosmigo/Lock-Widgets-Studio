import Foundation

public struct OllamaMessage: Identifiable, Equatable {
    public let id: UUID
    public let role: String // "user" or "assistant"
    public var content: String
    public let timestamp: Date

    public init(id: UUID = UUID(), role: String, content: String, timestamp: Date = Date()) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
    }
}

struct OllamaHostState: Equatable {
    var isOnline: Bool = false
    var availableModels: [String] = []
    var runningModels: [String] = []
    var lastError: String? = nil
}

/// Multi-host Ollama API client supporting localhost (`127.0.0.1:11434`) AND arbitrary remote
/// LAN / Tailscale Ollama host IPs, with live model listing (`/api/tags`), VRAM status (`/api/ps`),
/// and token-by-token streaming chat (`/api/chat`).
@MainActor
final class OllamaProvider: ObservableObject {
    @Published var hostStates: [UUID: OllamaHostState] = [:]
    @Published var messagesByWidget: [UUID: [OllamaMessage]] = [:]
    @Published var streamingWidgetIDs: Set<UUID> = []

    private var activeTasks: [UUID: Task<Void, Never>] = [:]

    nonisolated static func normalizedBaseURL(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "http://127.0.0.1:11434" }
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") {
            s = "http://\(s)"
        }
        while s.hasSuffix("/") { s.removeLast() }
        // Default port 11434 if user entered bare IP like "192.168.1.50"
        if let url = URL(string: s), url.port == nil, !s.contains(":11434"), url.scheme == "http" {
            s += ":11434"
        }
        return s
    }

    func refreshAllHosts(_ hosts: [OllamaHostConfig]) async {
        for host in hosts {
            await refreshHost(host)
        }
    }

    func refreshHost(_ host: OllamaHostConfig) async {
        let base = Self.normalizedBaseURL(host.baseURL)
        var state = hostStates[host.id] ?? OllamaHostState()

        guard let tagsURL = URL(string: "\(base)/api/tags") else {
            state.isOnline = false
            state.lastError = "Invalid URL"
            hostStates[host.id] = state
            return
        }

        do {
            var req = URLRequest(url: tagsURL)
            req.timeoutInterval = 4
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }

            struct TagsResp: Decodable {
                struct Model: Decodable { let name: String }
                let models: [Model]?
            }
            let decoded = try JSONDecoder().decode(TagsResp.self, from: data)
            state.isOnline = true
            state.availableModels = (decoded.models ?? []).map(\.name)
            state.lastError = nil

            // Check loaded VRAM models (/api/ps)
            if let psURL = URL(string: "\(base)/api/ps") {
                var psReq = URLRequest(url: psURL)
                psReq.timeoutInterval = 3
                if let (psData, _) = try? await URLSession.shared.data(for: psReq),
                   let psParsed = try? JSONDecoder().decode(TagsResp.self, from: psData) {
                    state.runningModels = (psParsed.models ?? []).map(\.name)
                }
            }
        } catch {
            state.isOnline = false
            state.lastError = "Offline (\(base))"
        }

        hostStates[host.id] = state
    }

    func sendMessage(
        widgetID: UUID,
        host: OllamaHostConfig,
        model: String,
        systemPrompt: String,
        userText: String
    ) {
        let trimmed = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        stopGeneration(widgetID: widgetID)

        let chosenModel = model.isEmpty ? (hostStates[host.id]?.availableModels.first ?? "") : model
        guard !chosenModel.isEmpty else {
            var list = messagesByWidget[widgetID] ?? []
            list.append(OllamaMessage(role: "assistant", content: "No Ollama model found on \(host.name). Pull a model or check host IP."))
            messagesByWidget[widgetID] = list
            return
        }

        var history = messagesByWidget[widgetID] ?? []
        history.append(OllamaMessage(role: "user", content: trimmed))
        let assistantMsg = OllamaMessage(role: "assistant", content: "")
        let assistantID = assistantMsg.id
        history.append(assistantMsg)
        // Keep history compact
        if history.count > 16 { history.removeFirst(history.count - 16) }
        messagesByWidget[widgetID] = history
        streamingWidgetIDs.insert(widgetID)

        let base = Self.normalizedBaseURL(host.baseURL)
        guard let url = URL(string: "\(base)/api/chat") else {
            streamingWidgetIDs.remove(widgetID)
            return
        }

        var apiMessages: [[String: String]] = []
        if !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            apiMessages.append(["role": "system", "content": systemPrompt])
        }
        for msg in history where msg.id != assistantID && !msg.content.isEmpty {
            apiMessages.append(["role": msg.role, "content": msg.content])
        }

        let payload: [String: Any] = [
            "model": chosenModel,
            "messages": apiMessages,
            "stream": true
        ]

        activeTasks[widgetID] = Task { [weak self] in
            guard let self else { return }
            defer {
                self.streamingWidgetIDs.remove(widgetID)
                self.activeTasks.removeValue(forKey: widgetID)
            }

            do {
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.timeoutInterval = 120
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject: payload)

                let (bytes, response) = try await URLSession.shared.bytes(for: req)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }

                struct StreamChunk: Decodable {
                    struct Msg: Decodable { let content: String? }
                    let message: Msg?
                    let done: Bool?
                }

                var accumulated = ""
                for try await line in bytes.lines {
                    if Task.isCancelled { break }
                    guard let lineData = line.data(using: .utf8),
                          let chunk = try? JSONDecoder().decode(StreamChunk.self, from: lineData)
                    else { continue }

                    if let delta = chunk.message?.content, !delta.isEmpty {
                        accumulated += delta
                        if var list = self.messagesByWidget[widgetID],
                           let idx = list.firstIndex(where: { $0.id == assistantID }) {
                            list[idx].content = accumulated
                            self.messagesByWidget[widgetID] = list
                        }
                    }
                    if chunk.done == true { break }
                }
            } catch {
                if !Task.isCancelled,
                   var list = self.messagesByWidget[widgetID],
                   let idx = list.firstIndex(where: { $0.id == assistantID }) {
                    if list[idx].content.isEmpty {
                        list[idx].content = "Error reaching \(host.name): \(error.localizedDescription)"
                        self.messagesByWidget[widgetID] = list
                    }
                }
            }
        }
    }

    func stopGeneration(widgetID: UUID) {
        activeTasks[widgetID]?.cancel()
        activeTasks.removeValue(forKey: widgetID)
        streamingWidgetIDs.remove(widgetID)
    }

    func clearChat(widgetID: UUID) {
        stopGeneration(widgetID: widgetID)
        messagesByWidget[widgetID] = []
    }
}
