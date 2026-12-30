import SwiftUI

// MARK: - 6. Deep Hardware & Bluetooth Batteries Widget

struct DeepHardwareWidgetView: View {
    @ObservedObject var hardwareStore: DeepHardwareStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let hw = hardwareStore.snapshot

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "cpu.fill")
                    .font(.system(size: 11 * scale, weight: .bold))
                    .foregroundStyle(palette.highlight)
                Text("HARDWARE & BLUETOOTH")
                    .font(.system(size: 10 * scale, weight: .bold, design: design))
                    .tracking(0.8)
                    .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                Spacer()
                Text("Up \(hw.uptimeText)")
                    .font(.system(size: 10 * scale, weight: .semibold, design: design))
                    .monospacedDigit()
                    .foregroundStyle(textColor.opacity(0.58))
            }

            // Disk Usage Bar
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Label("Macintosh HD", systemImage: "internaldrive.fill")
                        .font(.system(size: 11 * scale, weight: .semibold, design: design))
                        .foregroundStyle(textColor.opacity(0.88))
                    Spacer()
                    Text(String(format: "%.0f / %.0f GB (%.0f%%)", hw.diskUsedGB, hw.diskTotalGB, hw.diskPercent))
                        .font(.system(size: 10.5 * scale, weight: .semibold, design: design))
                        .monospacedDigit()
                        .foregroundStyle(textColor.opacity(0.72))
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14)).frame(height: 5)
                        Capsule()
                            .fill(LinearGradient(colors: [palette.primary, palette.highlight], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(5, geo.size.width * CGFloat(hw.diskPercent) / 100.0), height: 5)
                    }
                }
                .frame(height: 5)
            }

            // Thermal + SmartBattery Telemetry Row
            HStack(spacing: 6) {
                chip(icon: "thermometer.medium", label: "Thermal", value: hw.thermalLabel)
                if let bt = hw.batteryTempC {
                    chip(icon: "battery.100", label: "Batt °C", value: String(format: "%.1f°", bt))
                }
                if let watts = hw.batteryWatts {
                    chip(icon: "bolt.fill", label: "Power", value: String(format: "%+.1fW", watts))
                }
                if let health = hw.batteryHealthPercent {
                    chip(icon: "heart.fill", label: "Health", value: "\(health)%")
                }
            }

            // Connected Bluetooth Devices & Batteries
            if !hw.bluetoothDevices.isEmpty {
                Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(hw.bluetoothDevices.prefix(3)) { dev in
                        HStack(spacing: 6) {
                            Image(systemName: dev.sfSymbol)
                                .font(.system(size: 11 * scale, weight: .semibold))
                                .foregroundStyle(palette.highlight)
                                .frame(width: 16)
                            Text(dev.name)
                                .font(.system(size: 11 * scale, weight: .medium, design: design))
                                .foregroundStyle(textColor.opacity(0.88))
                                .lineLimit(1)
                            Spacer()
                            if let pct = dev.percent {
                                Text("\(pct)%")
                                    .font(.system(size: 11 * scale, weight: .bold, design: design))
                                    .monospacedDigit()
                                    .foregroundStyle(pct <= 20 ? .orange : palette.highlight)
                            } else {
                                Text("Connected")
                                    .font(.system(size: 10 * scale, weight: .medium, design: design))
                                    .foregroundStyle(textColor.opacity(0.55))
                            }
                        }
                    }
                }
            } else {
                Text("No Bluetooth peripherals connected")
                    .font(.system(size: 10.5 * scale, weight: .medium, design: design))
                    .foregroundStyle(textColor.opacity(0.52))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func chip(icon: String, label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 9)).foregroundStyle(palette.highlight)
                Text(label).font(.system(size: 8.5 * scale, weight: .semibold, design: design)).foregroundStyle(textColor.opacity(0.55))
            }
            Text(value)
                .font(.system(size: 11 * scale, weight: .bold, design: design))
                .monospacedDigit()
                .foregroundStyle(textColor)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - 7. Pomodoro & Stopwatch Widget

struct PomodoroWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var pomodoro: PomodoroProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let focusM = instance.settings.pomodoroFocusMinutes
        let breakM = instance.settings.pomodoroBreakMinutes
        let state = pomodoro.state(for: instance.id, focusMins: focusM)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                ForEach([PomodoroPhase.focus, .shortBreak, .stopwatch], id: \.rawValue) { ph in
                    Button {
                        store.pomodoroProvider.switchPhase(id: instance.id, to: ph, focusMins: focusM, breakMins: breakM)
                    } label: {
                        Text(ph.rawValue)
                            .font(.system(size: 9 * scale, weight: .bold, design: design))
                            .foregroundStyle(state.phase == ph ? .black : textColor.opacity(0.70))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(state.phase == ph ? palette.highlight : Color.white.opacity(0.10))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                if state.completedSessions > 0 {
                    Text("×\(state.completedSessions)")
                        .font(.system(size: 10 * scale, weight: .bold, design: design))
                        .foregroundStyle(palette.highlight)
                }
            }

            HStack(alignment: .center) {
                Text(state.formattedTime)
                    .font(.system(size: 36 * scale, weight: .bold, design: design))
                    .monospacedDigit()
                    .foregroundStyle(textColor)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)

                Spacer()

                HStack(spacing: 7) {
                    Button {
                        store.pomodoroProvider.reset(id: instance.id, focusMins: focusM, breakMins: breakM)
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(textColor.opacity(0.86))
                            .frame(width: 30, height: 30)
                            .background(Color.white.opacity(0.13))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.pomodoroProvider.toggleRun(id: instance.id, focusMins: focusM)
                    } label: {
                        Image(systemName: state.isRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 34, height: 34)
                            .background(palette.highlight)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15)).frame(height: 5)
                    Capsule()
                        .fill(LinearGradient(colors: [palette.primary, palette.highlight], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(5, geo.size.width * state.progress), height: 5)
                }
            }
            .frame(height: 5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

// MARK: - 8. Network, Tailscale, VPN & Live Ping Widget

struct NetworkMonitorWidgetView: View {
    @ObservedObject var netStore: NetworkMonitorStore
    @ObservedObject var statsStore: SystemStatsStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let net = netStore.snapshot
        let sys = statsStore.snapshot

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "network")
                    .font(.system(size: 11 * scale, weight: .bold))
                    .foregroundStyle(palette.highlight)
                Text("NETWORK & VPN")
                    .font(.system(size: 10 * scale, weight: .bold, design: design))
                    .tracking(0.8)
                    .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                Spacer()
                if let ms = net.pingMs {
                    Text(String(format: "%.0f ms", ms))
                        .font(.system(size: 11 * scale, weight: .bold, design: design))
                        .monospacedDigit()
                        .foregroundStyle(ms < 50 ? Color(red: 0.25, green: 0.88, blue: 0.48) : (ms < 120 ? .yellow : .orange))
                } else {
                    Text("No ping")
                        .font(.system(size: 10 * scale, weight: .medium))
                        .foregroundStyle(textColor.opacity(0.5))
                }
            }

            HStack(spacing: 6) {
                statusBadge(label: "LAN", value: net.localIP, active: net.localIP != "Offline")
                statusBadge(label: "Tailscale", value: net.tailscaleIP ?? "Off", active: net.tailscaleActive)
                statusBadge(label: "VPN", value: net.vpnActive ? "Active" : "Off", active: net.vpnActive)
            }

            HStack(spacing: 8) {
                Text("↓ \(sys.formattedRate(sys.downloadBytesPerSec))/s   ↑ \(sys.formattedRate(sys.uploadBytesPerSec))/s")
                    .font(.system(size: 10.5 * scale, weight: .semibold, design: design))
                    .monospacedDigit()
                    .foregroundStyle(textColor.opacity(0.78))

                Spacer()

                // Mini Ping Sparkline
                if net.pingHistory.count >= 2 {
                    let maxP = max(30, net.pingHistory.max() ?? 50)
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(Array(net.pingHistory.suffix(12).enumerated()), id: \.offset) { _, val in
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(palette.highlight.opacity(0.85))
                                .frame(width: 3, height: max(3, CGFloat(val / maxP) * 18))
                        }
                    }
                    .frame(height: 18)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func statusBadge(label: String, value: String, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Circle().fill(active ? Color(red: 0.25, green: 0.88, blue: 0.48) : Color.white.opacity(0.28)).frame(width: 5, height: 5)
                Text(label).font(.system(size: 9 * scale, weight: .bold, design: design)).foregroundStyle(textColor.opacity(0.58))
            }
            Text(value)
                .font(.system(size: 10.5 * scale, weight: .bold, design: design))
                .monospacedDigit()
                .foregroundStyle(textColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - 9. Custom Shell Command / HTTP JSON API Widget

struct CustomCommandWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var customCmd: CustomWidgetProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let out = customCmd.outputs[instance.id] ?? CustomWidgetOutput()

        VStack(alignment: .leading, spacing: 7) {
            if !style.hideHeader {
                HStack(spacing: 6) {
                    Image(systemName: instance.settings.customMode == .shell ? "terminal.fill" : "curlybraces")
                        .font(.system(size: 10.5 * scale, weight: .bold))
                        .foregroundStyle(palette.highlight)
                    Text(instance.effectiveTitle.uppercased())
                        .font(.system(size: 10 * scale, weight: .bold, design: design))
                        .tracking(0.8)
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                        .lineLimit(1)
                    Spacer()
                    if out.history.count >= 3 {
                        MiniSparklineView(values: out.history, color: palette.highlight)
                            .frame(width: 54, height: 16)
                    }
                    Button {
                        Task { await store.customCommandProvider.refresh(widget: instance) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(textColor.opacity(0.65))
                    }
                    .buttonStyle(.plain)
                }
            }

            if let err = out.error {
                Text(err)
                    .font(.system(size: 11 * scale, weight: .medium, design: .monospaced))
                    .foregroundStyle(.orange)
            } else {
                if !out.metrics.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(out.metrics.prefix(5)) { row in
                            HStack {
                                Text(row.key)
                                    .font(.system(size: 11 * scale, weight: .semibold, design: design))
                                    .foregroundStyle(textColor.opacity(0.68))
                                Spacer()
                                Text(row.value)
                                    .font(.system(size: 12 * scale, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.highlight)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                if !out.primaryText.isEmpty {
                    ScrollView(.vertical, showsIndicators: false) {
                        Text(out.primaryText)
                            .font(.system(size: (out.metrics.isEmpty && out.primaryText.count < 24 ? 22 : 11.5) * scale, weight: .semibold, design: .monospaced))
                            .foregroundStyle(textColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if let prog = out.progress {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.15)).frame(height: 5)
                            Capsule().fill(palette.highlight).frame(width: max(5, geo.size.width * prog), height: 5)
                        }
                    }
                    .frame(height: 5)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
