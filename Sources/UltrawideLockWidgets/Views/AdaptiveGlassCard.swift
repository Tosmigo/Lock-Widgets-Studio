import AppKit
import SwiftUI

/// Wraps NSVisualEffectView pinned to `.active` state and `.darkAqua` appearance so
/// real macOS frosted backdrop blur stays active behind apps AND on the Lock Screen.
struct FrostedBackdropView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var alpha: Double = 0.56

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = false
        view.appearance = NSAppearance(named: .darkAqua)
        view.alphaValue = CGFloat(max(0.0, min(1.0, alpha)))
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material { nsView.material = material }
        if nsView.blendingMode != blendingMode { nsView.blendingMode = blendingMode }
        if nsView.state != .active { nsView.state = .active }
        let targetAlpha = CGFloat(max(0.0, min(1.0, alpha)))
        if abs(nsView.alphaValue - targetAlpha) > 0.002 {
            nsView.alphaValue = targetAlpha
        }
    }
}

/// Simple shared NSImage cache for per-box custom background textures so disk isn't hit on redraws.
final class BackgroundImageCache {
    static let shared = BackgroundImageCache()
    private var cache: [String: NSImage] = [:]

    func image(at path: String) -> NSImage? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let hit = cache[trimmed] { return hit }
        guard let img = NSImage(contentsOfFile: trimmed) else { return nil }
        if cache.count > 20 { cache.removeAll() }
        cache[trimmed] = img
        return img
    }
}

/// Full-featured v3 customizable Bento widget box supporting:
/// - All 5 background modes (`adaptiveGlass`, `customGlass`, `solid`, `gradient`, `borderless`)
/// - Per-widget Spotify Song Color / Song Accent Only / Weather / Custom color sources
/// - Custom gradient angles (`0...360°`), outer accent glow, and optional breathing active pulse
/// - Custom per-box background image/texture
/// - Lock-Screen Privacy Redaction blur shield
/// - Desktop Hover Auto-Dim and subtle hover-only Refresh button
struct AdaptiveGlassCard<Content: View>: View {
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette
    var isLockScreen: Bool = false
    var isStudioPreview: Bool = false
    var isPrivacyModeBlur: Bool = false
    var isActiveHighlight: Bool = false
    var onManualRefresh: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    @State private var isCardHovered: Bool = false
    @State private var isRefreshHovered: Bool = false
    @State private var refreshSpinAngle: Double = 0
    @State private var breathePhase: Bool = false

    private var isHovered: Bool { isCardHovered || isRefreshHovered }

    var body: some View {
        let clampedTint = max(0.0, min(0.75, style.tintStrength))
        let clampedAlpha = max(0.0, min(1.0, style.backgroundOpacity))
        let radius = CGFloat(max(0, style.cornerRadius))
        let padH = CGFloat(max(4, style.paddingHorizontal))
        let padV = CGFloat(max(4, style.paddingVertical))
        let isBorderless = (style.backgroundMode == .borderless)
        let isLockRedacted = !isStudioPreview && isLockScreen && style.redactOnLockScreen
        let isPrivacyBlurred = !isStudioPreview && isPrivacyModeBlur
        let shouldRedact = isPrivacyBlurred || isLockRedacted
        let effectiveCardOpacity: Double = (!isLockScreen && !isStudioPreview && style.hoverAutoDimEnabled && !isHovered)
            ? max(0.15, min(1.0, style.idleOpacity))
            : 1.0

        ZStack(alignment: .top) {
            ZStack {
                // Only apply an offscreen Metal content shadow in borderless floating mode
                // (avoids expensive per-frame offscreen GPU shadow passes on every frosted card!)
                content()
                    .shadow(color: isBorderless ? Color.black.opacity(0.65) : .clear, radius: isBorderless ? 4 : 0, x: 0, y: isBorderless ? 1 : 0)
                    .padding(EdgeInsets(top: padV, leading: padH, bottom: padV, trailing: padH))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .blur(radius: shouldRedact ? 18 : 0)
                    .allowsHitTesting(!shouldRedact)

                if shouldRedact {
                    VStack(spacing: 5) {
                        Image(systemName: isPrivacyBlurred ? "eye.slash.fill" : "lock.shield.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(palette.highlight)
                        Text(isPrivacyBlurred ? "Privacy Mode Active" : "Private on Lock Screen")
                            .font(.system(size: 11, weight: .semibold, design: style.fontStyle.swiftUIDesign))
                            .foregroundStyle(.white.opacity(0.86))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.36))
                    .contentShape(Rectangle())
                }
            }
            .background(backgroundLayer(clampedTint: clampedTint, clampedAlpha: clampedAlpha, radius: radius))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(borderLayer(radius: radius))
            .onHover { hovering in
                if !isLockScreen && !isStudioPreview {
                    isCardHovered = hovering
                }
            }

            // Subtle Hover-Only Refresh Pill centered on the OUTER top border rim (inside the 12pt panel halo)
            // so it NEVER covers top-right widget buttons (Bambu camera/light, Ollama clear, AI badges, etc.)!
            if !isLockScreen && !isStudioPreview && isHovered, let onManualRefresh {
                Button {
                    withAnimation(.easeInOut(duration: 0.45)) { refreshSpinAngle += 360 }
                    onManualRefresh()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 8.5, weight: .bold))
                            .rotationEffect(.degrees(refreshSpinAngle))
                        Text("Refresh")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.76))
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(palette.highlight.opacity(0.45), lineWidth: 1))
                    .shadow(color: .black.opacity(0.45), radius: 4, y: 1)
                }
                .buttonStyle(.plain)
                .offset(y: -10)
                .onHover { hovering in
                    isRefreshHovered = hovering
                }
                .help("Refresh Widget Now")
                .transition(.opacity)
            }
        }
        .shadow(
            color: glowShadowColor(isBorderless: isBorderless),
            radius: glowShadowRadius(isBorderless: isBorderless),
            x: 0,
            y: style.outerGlowOpacity > 0.05 ? 0 : 4
        )
        .opacity(effectiveCardOpacity)
        .animation(.easeInOut(duration: 0.20), value: isHovered)
        .contextMenu {
            if !isLockScreen && !isStudioPreview, let onManualRefresh {
                Button {
                    onManualRefresh()
                } label: {
                    Label("Refresh Widget Now", systemImage: "arrow.clockwise")
                }
            }
        }
        .onAppear {
            updateBreathingAnimation()
        }
        .onChange(of: style.breathingGlowWhenActive) { _ in
            updateBreathingAnimation()
        }
        .onChange(of: isActiveHighlight) { _ in
            updateBreathingAnimation()
        }
    }

    private func updateBreathingAnimation() {
        if style.breathingGlowWhenActive && isActiveHighlight {
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
                breathePhase = true
            }
        } else {
            withAnimation(.default) {
                breathePhase = false
            }
        }
    }

    private func glowShadowColor(isBorderless: Bool) -> Color {
        if style.breathingGlowWhenActive && isActiveHighlight {
            return palette.highlight.opacity(breathePhase ? 0.55 : 0.20)
        }
        if style.outerGlowOpacity > 0.02 && style.outerGlowRadius > 0.5 {
            return palette.highlight.opacity(style.outerGlowOpacity)
        }
        return isBorderless ? .clear : Color.black.opacity(style.shadowOpacity)
    }

    private func glowShadowRadius(isBorderless: Bool) -> CGFloat {
        if style.breathingGlowWhenActive && isActiveHighlight {
            return CGFloat(breathePhase ? max(12, style.outerGlowRadius) : max(6, style.outerGlowRadius * 0.5))
        }
        if style.outerGlowOpacity > 0.02 && style.outerGlowRadius > 0.5 {
            return CGFloat(style.outerGlowRadius)
        }
        return CGFloat(style.shadowRadius)
    }

    private var gradientPoints: (start: UnitPoint, end: UnitPoint) {
        let rad = style.gradientAngle * .pi / 180.0
        let dx = cos(rad) * 0.5
        let dy = sin(rad) * 0.5
        return (UnitPoint(x: 0.5 - dx, y: 0.5 - dy), UnitPoint(x: 0.5 + dx, y: 0.5 + dy))
    }

    @ViewBuilder
    private func backgroundLayer(clampedTint: Double, clampedAlpha: Double, radius: CGFloat) -> some View {
        let pts = gradientPoints
        ZStack {
            switch style.backgroundMode {
            case .borderless:
                Color.clear

            case .adaptiveGlass, .customGlass:
                if let mat = style.material.nsMaterial, clampedAlpha > 0.01 {
                    FrostedBackdropView(
                        material: mat,
                        blendingMode: .behindWindow,
                        alpha: clampedAlpha
                    )
                }

                Color.black.opacity(0.14 * clampedAlpha)

                let washMultiplier = (style.colorSource == .spotifyAccentOnly) ? 0.22 : 0.78
                LinearGradient(
                    colors: [
                        palette.primary.opacity(clampedTint * washMultiplier),
                        palette.secondary.opacity(clampedTint * washMultiplier * 0.62),
                        Color.clear
                    ],
                    startPoint: pts.start,
                    endPoint: pts.end
                )

                RadialGradient(
                    colors: [
                        palette.highlight.opacity(clampedTint * 0.34),
                        Color.clear
                    ],
                    center: .topLeading,
                    startRadius: 4,
                    endRadius: 220
                )

            case .solid:
                if let mat = style.material.nsMaterial, clampedAlpha < 0.92 {
                    FrostedBackdropView(material: mat, blendingMode: .behindWindow, alpha: clampedAlpha * 0.5)
                }
                let solidBase = (style.colorSource == .spotifySong || style.colorSource == .weather)
                    ? palette.secondary
                    : Color(hex: style.primaryColorHex)
                solidBase.opacity(clampedAlpha)

            case .gradient:
                if let mat = style.material.nsMaterial {
                    FrostedBackdropView(material: mat, blendingMode: .behindWindow, alpha: clampedAlpha * 0.55)
                }
                let c1 = (style.colorSource == .spotifySong || style.colorSource == .weather)
                    ? palette.primary : Color(hex: style.primaryColorHex)
                let c2 = (style.colorSource == .spotifySong || style.colorSource == .weather)
                    ? palette.secondary : Color(hex: style.secondaryColorHex)
                LinearGradient(
                    colors: [c1.opacity(max(0.20, clampedAlpha)), c2.opacity(max(0.20, clampedAlpha))],
                    startPoint: pts.start,
                    endPoint: pts.end
                )
            }

            // Optional Per-Box Custom Background Image / Texture
            if !style.backgroundImagePath.isEmpty, let bgImg = BackgroundImageCache.shared.image(at: style.backgroundImagePath) {
                GeometryReader { geo in
                    Image(nsImage: bgImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: CGFloat(max(0, style.backgroundImageBlur)))
                        .opacity(max(0.05, min(1.0, style.backgroundImageOpacity)))
                        .clipped()
                }
            }
        }
    }

    @ViewBuilder
    private func borderLayer(radius: CGFloat) -> some View {
        if style.backgroundMode != .borderless && style.borderWidth > 0.05 && style.borderOpacity > 0.01 {
            let usesAdaptiveBorder = (style.backgroundMode == .adaptiveGlass || style.colorSource == .spotifySong || style.colorSource == .spotifyAccentOnly || style.colorSource == .weather)
            let borderBase = usesAdaptiveBorder ? palette.highlight : Color(hex: style.borderColorHex)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            borderBase.opacity(min(1.0, style.borderOpacity * 1.85)),
                            Color(hex: style.borderColorHex).opacity(style.borderOpacity),
                            Color(hex: style.borderColorHex).opacity(style.borderOpacity * 0.35)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: CGFloat(style.borderWidth)
                )
        }
    }
}

extension Color {
    public init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: Double
        if cleaned.count == 6 {
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        } else {
            r = 0.38; g = 0.65; b = 0.98
        }
        self.init(red: r, green: g, blue: b)
    }

    public func toHexString() -> String {
        guard let ns = NSColor(self).usingColorSpace(.sRGB) else { return "#FFFFFF" }
        let r = Int(round(ns.redComponent * 255))
        let g = Int(round(ns.greenComponent * 255))
        let b = Int(round(ns.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
