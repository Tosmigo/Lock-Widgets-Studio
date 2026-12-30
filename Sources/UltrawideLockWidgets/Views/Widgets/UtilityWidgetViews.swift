import AppKit
import SwiftUI

// MARK: - 10. Volume & Audio Output Switcher Widget

struct AudioControlWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var audio: AudioControlProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.wave.3.fill")
                    .font(.system(size: 11 * scale, weight: .bold))
                    .foregroundStyle(audio.isMuted ? .orange : palette.highlight)
                Text("AUDIO OUTPUT")
                    .font(.system(size: 10 * scale, weight: .bold, design: design))
                    .tracking(0.8)
                    .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                Spacer()
                Text(audio.isMuted ? "Muted" : "\(Int(round(audio.volume * 100)))%")
                    .font(.system(size: 11 * scale, weight: .bold, design: design))
                    .monospacedDigit()
                    .foregroundStyle(palette.highlight)
            }

            // Interactive Volume Slider + Mute Toggle
            HStack(spacing: 9) {
                Button {
                    audio.toggleMute()
                } label: {
                    Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(audio.isMuted ? .orange : textColor)
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                GeometryReader { geo in
                    let width = max(1, geo.size.width)
                    let frac = CGFloat(audio.isMuted ? 0 : audio.volume)
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18)).frame(height: 6)
                        Capsule()
                            .fill(LinearGradient(colors: [palette.primary, palette.highlight], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, width * frac), height: 6)
                        Circle().fill(.white).frame(width: 12, height: 12)
                            .offset(x: max(0, min(width - 12, width * frac - 6)))
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0).onChanged { val in
                            let ratio = Float(max(0, min(1, val.location.x / width)))
                            if audio.isMuted { audio.toggleMute() }
                            audio.setVolume(ratio)
                        }
                    )
                }
                .frame(height: 18)
            }

            // Output Device Switcher Chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(audio.outputDevices) { dev in
                        Button {
                            audio.selectOutputDevice(dev.id)
                        } label: {
                            Text(dev.name)
                                .font(.system(size: 10 * scale, weight: .semibold, design: design))
                                .foregroundStyle(dev.isDefault ? .black : textColor.opacity(0.84))
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(dev.isDefault ? palette.highlight : Color.white.opacity(0.10))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

// MARK: - 11. Caffeine Keep-Awake Widget

struct CaffeineWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var caffeine: CaffeineManager
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: caffeine.isActive ? 1.0 : 30.0)) { context in
            let caf = caffeine

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        caf.toggle(minutes: nil)
                    } label: {
                        Image(systemName: caf.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                            .font(.system(size: 18 * scale, weight: .bold))
                            .foregroundStyle(caf.isActive ? .black : textColor.opacity(0.82))
                            .frame(width: 36, height: 36)
                            .background(caf.isActive ? palette.highlight : Color.white.opacity(0.12))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Keep Awake")
                            .font(.system(size: 13 * scale, weight: .semibold, design: design))
                            .foregroundStyle(textColor)
                        Text(caf.remainingText(at: context.date))
                            .font(.system(size: 11 * scale, weight: .bold, design: design))
                            .monospacedDigit()
                            .foregroundStyle(caf.isActive ? palette.highlight : textColor.opacity(0.58))
                    }
                    Spacer()
                }

                HStack(spacing: 5) {
                    presetChip("30m", minutes: 30)
                    presetChip("1h", minutes: 60)
                    presetChip("2h", minutes: 120)
                    presetChip("∞", minutes: nil)
                    if caf.isActive {
                        Button("Off") { caf.deactivate() }
                            .font(.system(size: 10 * scale, weight: .bold, design: design))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(Color.orange.opacity(0.16))
                            .clipShape(Capsule())
                            .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private func presetChip(_ label: String, minutes: Int?) -> some View {
        Button {
            store.caffeineManager.activate(minutes: minutes)
        } label: {
            Text(label)
                .font(.system(size: 10 * scale, weight: .bold, design: design))
                .foregroundStyle(textColor.opacity(0.9))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.white.opacity(0.11))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 12. World Clocks Widget

struct WorldClocksWidgetView: View {
    @ObservedObject var store: WidgetStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15.0)) { context in
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "globe.americas.fill")
                        .font(.system(size: 11 * scale, weight: .bold))
                        .foregroundStyle(palette.highlight)
                    Text("WORLD CLOCKS")
                        .font(.system(size: 10 * scale, weight: .bold, design: design))
                        .tracking(0.8)
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                    Spacer()
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(instance.settings.worldClocks) { entry in
                            let tz = TimeZone(identifier: entry.timeZoneIdentifier) ?? .current
                            let (timeStr, isDay, offsetStr) = formatClock(tz: tz, now: context.date)

                            HStack(spacing: 8) {
                                Image(systemName: isDay ? "sun.max.fill" : "moon.stars.fill")
                                    .symbolRenderingMode(.multicolor)
                                    .font(.system(size: 12 * scale))
                                    .frame(width: 16)

                                VStack(alignment: .leading, spacing: 0.5) {
                                    Text(entry.label)
                                        .font(.system(size: 12 * scale, weight: .semibold, design: design))
                                        .foregroundStyle(textColor)
                                    Text(offsetStr)
                                        .font(.system(size: 9.5 * scale, weight: .medium, design: design))
                                        .foregroundStyle(textColor.opacity(0.54))
                                }

                                Spacer()

                                Text(timeStr)
                                    .font(.system(size: 15 * scale, weight: .bold, design: design))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.highlight)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private static let world24Formatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "HH:mm"
        return df
    }()

    private static let world12Formatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "h:mm a"
        return df
    }()

    private func formatClock(tz: TimeZone, now: Date) -> (String, Bool, String) {
        let df = instance.settings.use24HourClock ? Self.world24Formatter : Self.world12Formatter
        df.timeZone = tz

        var cal = Calendar.current
        cal.timeZone = tz
        let hour = cal.component(.hour, from: now)
        let isDay = hour >= 7 && hour < 20

        let diffHrs = (tz.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)) / 3600
        let offsetStr = diffHrs == 0 ? "Local" : String(format: "%+dh", diffHrs)
        return (df.string(from: now), isDay, offsetStr)
    }
}

// MARK: - 13. RSS & News Feed Widget

struct RSSFeedWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var rss: RSSFeedProvider
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette
    let isLockScreen: Bool

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let url = instance.settings.rssFeedURL
        let items = Array((rss.headlinesByURL[url] ?? []).prefix(max(1, instance.settings.rssMaxItems)))

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "newspaper.fill")
                    .font(.system(size: 11 * scale, weight: .bold))
                    .foregroundStyle(palette.highlight)
                Text(instance.settings.rssFeedTitle.uppercased())
                    .font(.system(size: 10 * scale, weight: .bold, design: design))
                    .tracking(0.8)
                    .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                    .lineLimit(1)
                Spacer()
                Button {
                    Task { await store.rssProvider.refresh(urlString: url, maxItems: instance.settings.rssMaxItems) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(textColor.opacity(0.65))
                }
                .buttonStyle(.plain)
            }

            if items.isEmpty {
                Text(rss.errorsByURL[url] ?? "Loading headlines...")
                    .font(.system(size: 11.5 * scale, weight: .medium, design: design))
                    .foregroundStyle(textColor.opacity(0.62))
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(items) { item in
                            Button {
                                if !isLockScreen, let u = URL(string: item.link) {
                                    NSWorkspace.shared.open(u)
                                }
                            } label: {
                                HStack(alignment: .top, spacing: 7) {
                                    Circle()
                                        .fill(palette.highlight)
                                        .frame(width: 5, height: 5)
                                        .padding(.top, 5)
                                    Text(item.title)
                                        .font(.system(size: 11.5 * scale, weight: .medium, design: design))
                                        .foregroundStyle(textColor.opacity(0.92))
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - 14. Quick App & Action Launcher Widget

struct QuickLauncherWidgetView: View {
    @ObservedObject var store: WidgetStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let cols = [GridItem(.adaptive(minimum: 68), spacing: 7)]

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 10.5 * scale, weight: .bold))
                    .foregroundStyle(palette.highlight)
                Text(instance.customTitle.isEmpty ? "QUICK LAUNCH" : instance.customTitle.uppercased())
                    .font(.system(size: 10 * scale, weight: .bold, design: design))
                    .tracking(0.8)
                    .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                Spacer()
            }

            LazyVGrid(columns: cols, spacing: 7) {
                ForEach(instance.settings.launcherItems) { item in
                    Button {
                        launch(item.target)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: item.sfSymbol)
                                .font(.system(size: 16 * scale, weight: .semibold))
                                .foregroundStyle(Color(hex: item.colorHex))
                            Text(item.label)
                                .font(.system(size: 9.5 * scale, weight: .semibold, design: design))
                                .foregroundStyle(textColor.opacity(0.88))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.09))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func launch(_ target: String) {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "action:lock" {
            // Triggers standard macOS lock screen via pmset displaysleepnow / CGSession suspend
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/System/Library/CoreServices/Menu Extras/User.menu/Contents/Resources/CGSession")
            proc.arguments = ["-suspend"]
            try? proc.run()
        } else if trimmed == "action:studio" {
            store.onEnterStudioMode?(nil)
        } else if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"), let url = URL(string: trimmed) {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: trimmed))
        }
    }
}

// MARK: - 15. Interactive Privacy Mode Toggle Widget (Desktop & SkyLight Lock Screen + Touch ID / Mac Password Unlock)

struct PrivacyModeWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var privacy: PrivacyModeManager
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette
    let isLockScreen: Bool

    @State private var passwordInput: String = ""

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }
    private var isEnabled: Bool { store.config.isPrivacyModeEnabled }
    private var protectedCount: Int { store.protectedPrivacyWidgetCount }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !style.hideHeader {
                HStack(spacing: 6) {
                    Image(systemName: isEnabled ? "eye.slash.fill" : "eye.fill")
                        .font(.system(size: 11 * scale, weight: .bold))
                        .foregroundStyle(isEnabled ? Color.orange : palette.highlight)
                    Text(instance.customTitle.isEmpty ? "PRIVACY MODE" : instance.customTitle.uppercased())
                        .font(.system(size: 10 * scale, weight: .bold, design: design))
                        .tracking(0.8)
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                        .lineLimit(1)
                    Spacer()
                    Text(isEnabled ? "\(protectedCount) HIDDEN" : "\(protectedCount) MARKED")
                        .font(.system(size: 8.8 * scale, weight: .bold, design: design))
                        .foregroundStyle(isEnabled ? .black : textColor.opacity(0.75))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(isEnabled ? Color.orange : Color.white.opacity(0.12))
                        .clipShape(Capsule())
                }
            }

            if isEnabled && privacy.showLockScreenPasswordPrompt {
                // Inline Mac User Password Unlock (used on Lock Screen when Touch ID / system modal isn't interactive)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        SecureField("Mac user password…", text: $passwordInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5 * scale, design: design))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.45))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.orange.opacity(0.55), lineWidth: 1))
                            .onSubmit { submitPassword() }

                        Button {
                            submitPassword()
                        } label: {
                            Image(systemName: "lock.open.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(width: 26, height: 26)
                                .background(Color.orange)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                        .disabled(privacy.isAuthenticating || passwordInput.isEmpty)

                        Button {
                            passwordInput = ""
                            privacy.cancelInlinePasswordPrompt()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.8))
                                .frame(width: 24, height: 26)
                                .background(Color.white.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                    }

                    if let err = privacy.authErrorMessage {
                        Text(err)
                            .font(.system(size: 9.5 * scale, weight: .semibold, design: design))
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                    }
                }
            } else {
                HStack(spacing: 9) {
                    Button {
                        store.togglePrivacyMode(fromLockScreen: isLockScreen)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isEnabled ? (privacy.hasBiometricsAvailable ? "touchid" : "lock.fill") : "eye.slash.fill")
                                .font(.system(size: 15 * scale, weight: .bold))
                                .foregroundStyle(isEnabled ? .black : textColor)
                                .frame(width: 30, height: 30)
                                .background(isEnabled ? Color.orange : palette.highlight.opacity(0.28))
                                .clipShape(Circle())

                            VStack(alignment: .leading, spacing: 1) {
                                Text(isEnabled ? (privacy.isAuthenticating ? "Authenticating…" : "Privacy Active") : "Privacy Off")
                                    .font(.system(size: 12.5 * scale, weight: .bold, design: design))
                                    .foregroundStyle(textColor)
                                    .lineLimit(1)
                                Text(isEnabled
                                     ? "Click to unlock (\(privacy.biometryLabel))"
                                     : (protectedCount == 0 ? "Pick widgets in Settings → Privacy" : "Tap to blur \(protectedCount) private widget\(protectedCount == 1 ? "" : "s")"))
                                    .font(.system(size: 9.6 * scale, weight: .medium, design: design))
                                    .foregroundStyle(isEnabled ? Color.orange.opacity(0.92) : textColor.opacity(0.65))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 2)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(isEnabled ? Color.orange.opacity(0.18) : Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(isEnabled ? Color.orange.opacity(0.65) : Color.white.opacity(0.14), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(privacy.isAuthenticating)

                    // On Lock Screen, offer a direct Mac Password button right beside Touch ID unlock
                    if isEnabled && isLockScreen && store.isActuallyScreenLocked {
                        Button {
                            privacy.openInlinePasswordPrompt()
                        } label: {
                            Image(systemName: "key.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white.opacity(0.9))
                                .frame(width: 30, height: 34)
                                .background(Color.white.opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.plain)
                        .help("Unlock with Mac Password")
                    }
                }

                if let err = privacy.authErrorMessage {
                    Text(err)
                        .font(.system(size: 9.5 * scale, weight: .medium, design: design))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func submitPassword() {
        let entered = passwordInput
        passwordInput = ""
        privacy.submitInlinePassword(entered)
    }
}
