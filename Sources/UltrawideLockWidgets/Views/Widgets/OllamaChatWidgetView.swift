import SwiftUI

/// Interactive Multi-Host Ollama AI Chat widget:
/// - Connects to `localhost:11434` AND any custom remote LAN/Tailscale Ollama host IPs
/// - Switch hosts & installed models on the fly, view VRAM-loaded dot
/// - Full streaming chat typing on Desktop; read-only history + clickable Quick-Prompt chips on Lock Screen (never steals password focus)
struct OllamaChatWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var ollama: OllamaProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette
    let isLockScreen: Bool

    @State private var inputText: String = ""

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    private var activeHost: OllamaHostConfig {
        if let hid = instance.settings.ollamaHostID,
           let matched = store.config.ollamaHosts.first(where: { $0.id == hid }) {
            return matched
        }
        return store.config.ollamaHosts.first ?? OllamaHostConfig(name: "Local Mac", baseURL: "http://127.0.0.1:11434")
    }

    private var hostState: OllamaHostState {
        ollama.hostStates[activeHost.id] ?? OllamaHostState()
    }

    private var activeModel: String {
        if !instance.settings.ollamaModel.isEmpty {
            return instance.settings.ollamaModel
        }
        return hostState.runningModels.first ?? hostState.availableModels.first ?? ""
    }

    private var messages: [OllamaMessage] {
        ollama.messagesByWidget[instance.id] ?? []
    }

    private var isStreaming: Bool {
        ollama.streamingWidgetIDs.contains(instance.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            // Header: Host picker, Model picker, Online dot, Clear
            HStack(spacing: 6) {
                Circle()
                    .fill(hostState.isOnline ? Color(red: 0.22, green: 0.88, blue: 0.48) : Color.orange)
                    .frame(width: 7, height: 7)

                Menu {
                    ForEach(store.config.ollamaHosts) { host in
                        Button(host.name + " (\(host.baseURL))") {
                            store.updateWidget(instance.id, relayout: false) {
                                $0.settings.ollamaHostID = host.id
                                $0.settings.ollamaModel = ""
                            }
                            Task { await store.ollamaProvider.refreshHost(host) }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(activeHost.name)
                            .font(.system(size: 10.5 * scale, weight: .bold, design: design))
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(palette.highlight)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                if !hostState.availableModels.isEmpty {
                    Menu {
                        ForEach(hostState.availableModels, id: \.self) { m in
                            Button(m) {
                                store.updateWidget(instance.id, relayout: false) {
                                    $0.settings.ollamaModel = m
                                }
                            }
                        }
                    } label: {
                        Text(activeModel.isEmpty ? "Pick Model" : activeModel)
                            .font(.system(size: 10 * scale, weight: .semibold, design: design))
                            .foregroundStyle(textColor.opacity(0.75))
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.10))
                            .clipShape(Capsule())
                    }
                    .menuStyle(.borderlessButton)
                } else {
                    Text(hostState.isOnline ? "No models" : "Offline")
                        .font(.system(size: 10 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor.opacity(0.55))
                }

                Spacer(minLength: 4)

                Button {
                    Task { await store.ollamaProvider.refreshHost(activeHost) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(textColor.opacity(0.65))
                }
                .buttonStyle(.plain)

                if !messages.isEmpty {
                    Button {
                        store.ollamaProvider.clearChat(widgetID: instance.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(textColor.opacity(0.65))
                    }
                    .buttonStyle(.plain)
                }
            }

            // Message Thread
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    if messages.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(hostState.isOnline ? "Ask \(activeModel.isEmpty ? "Ollama" : activeModel) anything" : "Ollama host unreachable")
                                .font(.system(size: 12 * scale, weight: .semibold, design: design))
                                .foregroundStyle(textColor.opacity(0.84))
                            Text(hostState.isOnline
                                 ? (isLockScreen ? "Tap a quick prompt below on the Lock Screen." : "Type below on Desktop or tap a quick prompt.")
                                 : "Start Ollama or add remote host IPs in Settings → Ollama.")
                                .font(.system(size: 10.5 * scale, weight: .medium, design: design))
                                .foregroundStyle(textColor.opacity(style.secondaryTextOpacity * 0.85))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(messages) { msg in
                                HStack {
                                    if msg.role == "user" { Spacer(minLength: 24) }
                                    Text(msg.content.isEmpty ? "…" : msg.content)
                                        .font(.system(size: 11.5 * scale, weight: msg.role == "user" ? .semibold : .regular, design: design))
                                        .foregroundStyle(msg.role == "user" ? .black : textColor.opacity(0.94))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 6)
                                        .background(
                                            msg.role == "user"
                                            ? palette.highlight.opacity(0.92)
                                            : Color.white.opacity(0.11)
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .textSelection(.enabled)
                                    if msg.role != "user" { Spacer(minLength: 16) }
                                }
                                .id(msg.id)
                            }
                        }
                    }
                }
                .onChange(of: messages.last?.content) { _ in
                    if let lastID = messages.last?.id {
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }

            // Bottom Interaction: Full Text Input on Desktop vs Safe Clickable Quick-Prompt Chips on Lock Screen
            if isLockScreen {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(instance.settings.ollamaQuickPrompts, id: \.self) { prompt in
                            Button {
                                send(prompt)
                            } label: {
                                Text(prompt)
                                    .font(.system(size: 10.5 * scale, weight: .semibold, design: design))
                                    .foregroundStyle(textColor.opacity(0.92))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(palette.primary.opacity(0.26))
                                    .clipShape(Capsule())
                                    .overlay(Capsule().strokeBorder(palette.highlight.opacity(0.35), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .disabled(isStreaming)
                        }
                    }
                }
            } else {
                HStack(spacing: 6) {
                    TextField("Message \(activeHost.name)...", text: $inputText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.11))
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                        .onSubmit {
                            send(inputText)
                            inputText = ""
                        }

                    Button {
                        if isStreaming {
                            store.ollamaProvider.stopGeneration(widgetID: instance.id)
                        } else {
                            send(inputText)
                            inputText = ""
                        }
                    } label: {
                        Image(systemName: isStreaming ? "stop.fill" : "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 26, height: 26)
                            .background(palette.highlight)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!isStreaming && inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func send(_ text: String) {
        store.ollamaProvider.sendMessage(
            widgetID: instance.id,
            host: activeHost,
            model: activeModel,
            systemPrompt: instance.settings.ollamaSystemPrompt,
            userText: text
        )
    }
}
