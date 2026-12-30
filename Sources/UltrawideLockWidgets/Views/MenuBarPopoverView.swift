import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var caffeine: CaffeineManager
    @ObservedObject var updater: AutoUpdater
    let onEnterStudio: () -> Void
    let onOpenSettings: () -> Void
    let onOpenSetupAssistant: () -> Void
    let onQuit: () -> Void

    @State private var newTodoText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Header & Live Layer Status
            HStack(spacing: 8) {
                if let url = Bundle.main.url(forResource: "Logo", withExtension: "png"),
                   let logo = NSImage(contentsOf: url) {
                    Image(nsImage: logo)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 24, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                } else {
                    Circle()
                        .fill(store.isTargetDisplayConnected ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Lock Widgets Studio")
                        .font(.system(size: 13, weight: .bold))
                    Text("\(store.connectedDisplaySummary) • \(store.activeLayerDescription)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }

            // Live Automatic Update Banner (appears when a newer GitHub Release is available!)
            switch updater.state {
            case .available(let rel):
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Update Available: v\(rel.version.description)")
                            .font(.system(size: 11.5, weight: .bold))
                        Text("Ready to install from GitHub Releases")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Update") {
                        Task { await updater.downloadAndInstall(rel) }
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }
                .padding(8)
                .background(Color.green.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.green.opacity(0.35), lineWidth: 1))

            case .downloading(let prog, let ver):
                VStack(alignment: .leading, spacing: 4) {
                    Text("Downloading v\(ver)… \(Int(prog * 100))%")
                        .font(.system(size: 11, weight: .semibold))
                    ProgressView(value: prog)
                }
                .padding(8)
                .background(Color.accentColor.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))

            case .verifying(let ver), .installing(let ver):
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Installing v\(ver)…").font(.system(size: 11, weight: .semibold))
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.accentColor.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))

            default:
                EmptyView()
            }

            // Primary Launch Button for Live 1:1 Visual Studio Mode
            Button(action: onEnterStudio) {
                HStack {
                    Image(systemName: "slider.horizontal.below.square.filled.and.square")
                        .font(.system(size: 13, weight: .semibold))
                    Text(store.isStudioModeActive ? "Exit Customize Studio" : "Customize Layout & Boxes")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text("⌥⌘E")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .opacity(0.75)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(Color.accentColor)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)

            // Active Profile Switcher
            HStack {
                Text("Profile:")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Picker("", selection: Binding(
                    get: { store.config.activeProfileID },
                    set: { store.switchProfile($0) }
                )) {
                    ForEach(store.config.profiles) { prof in
                        Text("\(prof.name) (\(prof.widgets.count))").tag(prof.id)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
            }

            Divider()

            // Quick Layer Toggles
            VStack(alignment: .leading, spacing: 7) {
                Toggle(isOn: $store.previewLockLayer) {
                    Label("Preview Lock Layer (SkyLight 400)", systemImage: "lock.desktopcomputer")
                        .font(.system(size: 12, weight: .medium))
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle(
                    isOn: Binding(
                        get: { store.config.showOnDesktopWhenUnlocked },
                        set: { v in
                            store.config.showOnDesktopWhenUnlocked = v
                            store.saveConfig(relayout: true)
                        }
                    )
                ) {
                    Label("Show on Desktop when Unlocked", systemImage: "macwindow.on.rectangle")
                        .font(.system(size: 12, weight: .medium))
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                HStack {
                    Label(
                        store.config.isPrivacyModeEnabled
                            ? "Privacy Mode ON (\(store.protectedPrivacyWidgetCount) blurred)"
                            : "Privacy Mode Off",
                        systemImage: store.config.isPrivacyModeEnabled ? "eye.slash.fill" : "eye"
                    )
                    .font(.system(size: 12, weight: store.config.isPrivacyModeEnabled ? .semibold : .medium))
                    .foregroundStyle(store.config.isPrivacyModeEnabled ? .orange : .primary)
                    Spacer()
                    Button(store.config.isPrivacyModeEnabled ? "Unlock…" : "Hide") {
                        store.togglePrivacyMode(fromLockScreen: false)
                    }
                    .controlSize(.mini)
                    .buttonStyle(.borderedProminent)
                    .tint(store.config.isPrivacyModeEnabled ? .orange : .secondary)
                }

                if caffeine.isActive {
                    HStack {
                        Label("Keep Awake: \(caffeine.remainingText(at: Date()))", systemImage: "cup.and.saucer.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Off") { caffeine.deactivate() }
                            .controlSize(.mini)
                    }
                }
            }

            Divider()

            // Quick To-Do Manager
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Quick To-Do")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if store.config.todos.contains(where: { $0.isCompleted }) {
                        Button("Clear Done") { store.clearCompletedTodos() }
                            .font(.system(size: 11))
                            .buttonStyle(.link)
                    }
                }

                HStack(spacing: 6) {
                    TextField("Add a task...", text: $newTodoText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .onSubmit(submitTodo)

                    Button(action: submitTodo) {
                        Image(systemName: "plus.circle.fill").font(.system(size: 15))
                    }
                    .buttonStyle(.plain)
                    .disabled(newTodoText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if !store.config.todos.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(store.config.todos) { item in
                                HStack(spacing: 6) {
                                    Button { store.toggleTodo(item.id) } label: {
                                        Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(item.isCompleted ? .green : .secondary)
                                    }.buttonStyle(.plain)
                                    Text(item.title)
                                        .font(.system(size: 11.5))
                                        .strikethrough(item.isCompleted)
                                        .foregroundStyle(item.isCompleted ? .secondary : .primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Button { store.removeTodo(item.id) } label: {
                                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 104)
                }
            }

            Divider()

            HStack {
                Button { store.refreshAll() } label: { Label("Refresh", systemImage: "arrow.clockwise") }.controlSize(.small)
                Button(action: onOpenSetupAssistant) { Label("Setup…", systemImage: "wand.and.stars") }.controlSize(.small)
                Button(action: onOpenSettings) { Label("Settings…", systemImage: "gearshape") }.controlSize(.small)
                Spacer()
                Button("Quit", role: .destructive, action: onQuit).controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 332)
    }

    private func submitTodo() {
        store.addTodo(newTodoText)
        newTodoText = ""
    }
}
