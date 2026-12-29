import SwiftUI

/// Bambu Lab 3D Printer monitoring widget:
/// - Observes `BambuLabProvider` directly so live MQTT telemetry & camera frames never trigger global redraws
/// - Compact Camera button (`video.fill`) swaps the card IN-PLACE to the REAL live chamber camera feed
struct BambuLabWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var bambu: BambuLabProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    @State private var showCamera: Bool = false
    @State private var cameraFillMode: Bool = true

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    private var printerConfig: BambuPrinterConfig? {
        let serial = instance.settings.bambuPrinterSerial
        if !serial.isEmpty, let matched = store.config.bambuPrinters.first(where: { $0.serial == serial }) {
            return matched
        }
        return store.config.bambuPrinters.first
    }

    var body: some View {
        if let printer = printerConfig {
            let telemetry = bambu.telemetryBySerial[printer.serial]
                ?? BambuPrinterTelemetry(serial: printer.serial, name: printer.name, model: printer.model)

            VStack(alignment: .leading, spacing: 8) {
                headerRow(printer: printer, telemetry: telemetry)

                if showCamera {
                    inlineCameraView(printer: printer, telemetry: telemetry)
                } else {
                    telemetryBodyView(printer: printer, telemetry: telemetry)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onDisappear {
                if showCamera {
                    bambu.stopCamera(serial: printer.serial)
                }
            }
        } else {
            unconfiguredView
        }
    }

    private func headerRow(printer: BambuPrinterConfig, telemetry: BambuPrinterTelemetry) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusDotColor(telemetry))
                .frame(width: 7, height: 7)

            Text(telemetry.name.uppercased())
                .font(.system(size: 10 * scale, weight: .bold, design: design))
                .tracking(0.8)
                .foregroundStyle(textColor.opacity(0.85))
                .lineLimit(1)

            Text("• \(telemetry.gcodeState.uppercased())")
                .font(.system(size: 9.5 * scale, weight: .bold, design: design))
                .foregroundStyle(statusDotColor(telemetry))

            Spacer(minLength: 4)

            smallButton(
                symbol: telemetry.chamberLightOn ? "lightbulb.fill" : "lightbulb",
                tint: telemetry.chamberLightOn ? .yellow : textColor.opacity(0.68),
                highlighted: telemetry.chamberLightOn,
                help: "Toggle Chamber Light"
            ) {
                bambu.toggleChamberLight(serial: printer.serial)
            }

            if telemetry.isPrinting {
                smallButton(
                    symbol: telemetry.gcodeState.uppercased() == "PAUSE" ? "play.fill" : "pause.fill",
                    tint: textColor.opacity(0.88),
                    highlighted: false,
                    help: telemetry.gcodeState.uppercased() == "PAUSE" ? "Resume Print" : "Pause Print"
                ) {
                    bambu.togglePauseResume(serial: printer.serial)
                }
            }

            smallButton(
                symbol: showCamera ? "gauge.medium" : "video.fill",
                tint: showCamera ? palette.highlight : textColor.opacity(0.86),
                highlighted: showCamera,
                help: showCamera ? "Back to Printer Stats" : "Open Live Chamber Camera"
            ) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showCamera.toggle()
                }
                if showCamera {
                    bambu.cameraFramesBySerial.removeValue(forKey: printer.serial)
                    bambu.startCamera(for: printer)
                } else {
                    bambu.stopCamera(serial: printer.serial)
                }
            }
        }
    }

    private func telemetryBodyView(printer: BambuPrinterConfig, telemetry: BambuPrinterTelemetry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                if let cover = bambu.coverImagesBySerial[printer.serial] {
                    Image(nsImage: cover)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(telemetry.subtaskName.isEmpty ? (telemetry.isConnected ? "Ready • \(printer.model)" : telemetry.statusText) : telemetry.subtaskName)
                        .font(.system(size: 12.5 * scale, weight: .semibold, design: design))
                        .foregroundStyle(textColor)
                        .lineLimit(1)

                    HStack(spacing: 8) {
                        Text("\(telemetry.progressPercent)%")
                            .font(.system(size: 15 * scale, weight: .bold, design: design))
                            .monospacedDigit()
                            .foregroundStyle(palette.highlight)

                        if telemetry.totalLayers > 0 {
                            Text("L\(telemetry.currentLayer)/\(telemetry.totalLayers)")
                                .font(.system(size: 10.5 * scale, weight: .semibold, design: design))
                                .monospacedDigit()
                                .foregroundStyle(textColor.opacity(0.70))
                        }

                        Spacer()

                        Label(telemetry.remainingFormatted, systemImage: "clock")
                            .font(.system(size: 10.5 * scale, weight: .semibold, design: design))
                            .monospacedDigit()
                            .foregroundStyle(textColor.opacity(0.76))
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.15)).frame(height: 5)
                            Capsule()
                                .fill(LinearGradient(colors: [palette.primary, palette.highlight], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(5, geo.size.width * CGFloat(telemetry.progressPercent) / 100.0), height: 5)
                        }
                    }
                    .frame(height: 5)
                }
            }

            HStack(spacing: 6) {
                tempPill(icon: "flame.fill", label: "Nozzle", current: telemetry.nozzleTemp, target: telemetry.nozzleTarget, color: .orange)
                tempPill(icon: "square.grid.2x2.fill", label: "Bed", current: telemetry.bedTemp, target: telemetry.bedTarget, color: .red)
                if telemetry.chamberTemp > 1 {
                    tempPill(icon: "thermometer.medium", label: "Chmb", current: telemetry.chamberTemp, target: 0, color: .cyan)
                }
            }

            if !telemetry.amsTrays.isEmpty {
                HStack(spacing: 5) {
                    Text("AMS")
                        .font(.system(size: 9 * scale, weight: .bold, design: design))
                        .foregroundStyle(textColor.opacity(0.55))
                    ForEach(telemetry.amsTrays.prefix(4)) { tray in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(hex: tray.colorHex))
                                .frame(width: 8, height: 8)
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8))
                            Text(tray.type)
                                .font(.system(size: 9.5 * scale, weight: .semibold, design: design))
                                .foregroundStyle(textColor.opacity(0.84))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Color.white.opacity(0.09))
                        .clipShape(Capsule())
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: - In-Place Hard-Cropped Live Chamber Camera View

    private func inlineCameraView(printer: BambuPrinterConfig, telemetry: BambuPrinterTelemetry) -> some View {
        let liveFrame = bambu.cameraFramesBySerial[printer.serial]
        let camStatus = bambu.cameraStatusBySerial[printer.serial] ?? "Connecting live camera..."

        return GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.45)

                if let img = liveFrame {
                    if cameraFillMode {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                    } else {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(width: geo.size.width, height: geo.size.height)
                    }
                } else {
                    VStack(spacing: 7) {
                        if camStatus.lowercased().contains("connect") {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "video.slash")
                                .font(.system(size: 18))
                                .foregroundStyle(textColor.opacity(0.65))
                        }
                        Text(camStatus)
                            .font(.system(size: 10.5 * scale, weight: .medium, design: design))
                            .foregroundStyle(textColor.opacity(0.78))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .lineLimit(2)

                        if !camStatus.lowercased().contains("connect") {
                            Button("Retry") {
                                bambu.startCamera(for: printer)
                            }
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(palette.primary.opacity(0.32))
                            .clipShape(Capsule())
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }

                // Overlay controls & live telemetry HUD strictly inside the cropped frame
                VStack {
                    HStack {
                        Spacer()
                        if liveFrame != nil {
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    cameraFillMode.toggle()
                                }
                            } label: {
                                Image(systemName: cameraFillMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 22, height: 22)
                                    .background(Color.black.opacity(0.58))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(cameraFillMode ? "Switch to Fit (Full Frame)" : "Switch to Fill (Crop to Box)")
                        }
                    }
                    Spacer()
                    HStack {
                        HStack(spacing: 7) {
                            HStack(spacing: 4) {
                                Circle().fill(liveFrame != nil ? Color.red : Color.orange).frame(width: 6, height: 6)
                                Text(liveFrame != nil ? "LIVE" : "CAM")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                            }
                            Text("\(telemetry.progressPercent)% • \(Int(round(telemetry.nozzleTemp)))°/\(Int(round(telemetry.bedTemp)))° • \(telemetry.remainingFormatted)")
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Color.black.opacity(0.64))
                        .clipShape(Capsule())
                        Spacer()
                    }
                }
                .padding(7)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tempPill(icon: String, label: String, current: Double, target: Double, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10 * scale, weight: .bold))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 0) {
                Text(label)
                    .font(.system(size: 8.5 * scale, weight: .semibold, design: design))
                    .foregroundStyle(textColor.opacity(0.54))
                Text(target > 0 ? "\(Int(round(current)))°/\(Int(round(target)))°" : "\(Int(round(current)))°")
                    .font(.system(size: 11 * scale, weight: .bold, design: design))
                    .monospacedDigit()
                    .foregroundStyle(textColor)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func smallButton(symbol: String, tint: Color, highlighted: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5 * scale, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(highlighted ? palette.primary.opacity(0.32) : Color.white.opacity(0.11))
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(highlighted ? palette.highlight.opacity(0.45) : Color.white.opacity(0.14), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func statusDotColor(_ t: BambuPrinterTelemetry) -> Color {
        if !t.isConnected { return .orange }
        switch t.gcodeState.uppercased() {
        case "RUNNING", "PREPARE": return Color(red: 0.22, green: 0.88, blue: 0.48)
        case "PAUSE": return .yellow
        case "FAILED": return .red
        default: return palette.highlight
        }
    }

    private var unconfiguredView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "cube.transparent.fill")
                    .foregroundStyle(palette.highlight)
                Text("BAMBU LAB 3D PRINTER")
                    .font(.system(size: 10.5 * scale, weight: .bold, design: design))
                    .tracking(0.8)
                    .foregroundStyle(textColor.opacity(0.75))
            }
            Text("Sign in to Bambu Cloud in Settings")
                .font(.system(size: 13 * scale, weight: .semibold, design: design))
                .foregroundStyle(textColor)
            Text("Menu bar → Settings → Bambu Lab to sign in with Email + 2FA and add your printer LAN IP for live camera streaming.")
                .font(.system(size: 11 * scale, weight: .medium, design: design))
                .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
            Spacer()
        }
    }
}
