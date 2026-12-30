import SwiftUI

public struct ThemePreset: Identifiable, Equatable {
    public let id: String
    public let name: String
    public let description: String
    public let style: BoxStyle

    public static let allPresets: [ThemePreset] = [
        ThemePreset(
            id: "adaptive-glass",
            name: "Adaptive Frosted Glass",
            description: "Airy translucent blur tinted dynamically by live weather & Spotify art",
            style: {
                var s = BoxStyle()
                s.useGlobalTheme = false
                s.colorSource = .auto
                s.backgroundMode = .adaptiveGlass
                s.material = .hudWindow
                s.backgroundOpacity = 0.56
                s.tintStrength = 0.22
                s.cornerRadius = 18
                s.borderWidth = 1.0
                s.borderOpacity = 0.24
                s.fontStyle = .rounded
                return s
            }()
        ),
        ThemePreset(
            id: "song-sync-studio",
            name: "Spotify Song Sync",
            description: "Every widget across the screen breathes with your active Spotify album colors",
            style: {
                var s = BoxStyle()
                s.useGlobalTheme = false
                s.colorSource = .spotifySong
                s.backgroundMode = .adaptiveGlass
                s.material = .hudWindow
                s.backgroundOpacity = 0.52
                s.tintStrength = 0.28
                s.outerGlowRadius = 10
                s.outerGlowOpacity = 0.22
                s.breathingGlowWhenActive = true
                s.cornerRadius = 18
                s.borderWidth = 1.0
                s.borderOpacity = 0.28
                s.fontStyle = .rounded
                return s
            }()
        ),
        ThemePreset(
            id: "ultra-minimal",
            name: "Ultra-Minimal Borderless",
            description: "Floating crisp typography directly over your wallpaper with zero card box",
            style: {
                var s = BoxStyle()
                s.useGlobalTheme = false
                s.colorSource = .auto
                s.backgroundMode = .borderless
                s.material = .none
                s.backgroundOpacity = 0.0
                s.tintStrength = 0.0
                s.borderWidth = 0.0
                s.borderOpacity = 0.0
                s.shadowRadius = 4
                s.shadowOpacity = 0.55
                s.fontStyle = .system
                return s
            }()
        ),
        ThemePreset(
            id: "oled-cyber",
            name: "Deep OLED Midnight",
            description: "Rich dark translucent cards with sharp cyan-violet edge highlights",
            style: {
                var s = BoxStyle()
                s.useGlobalTheme = false
                s.colorSource = .custom
                s.backgroundMode = .solid
                s.material = .none
                s.backgroundOpacity = 0.78
                s.primaryColorHex = "#0B0F1A"
                s.secondaryColorHex = "#111827"
                s.accentColorHex = "#38BDF8"
                s.borderColorHex = "#38BDF8"
                s.borderWidth = 1.0
                s.borderOpacity = 0.42
                s.cornerRadius = 16
                s.fontStyle = .monospaced
                return s
            }()
        ),
        ThemePreset(
            id: "nordic-frost",
            name: "Nordic Frost",
            description: "Cool glacier-tinted ultra-thin frost with soft icy borders",
            style: {
                var s = BoxStyle()
                s.useGlobalTheme = false
                s.colorSource = .custom
                s.backgroundMode = .customGlass
                s.material = .underWindowBackground
                s.backgroundOpacity = 0.48
                s.tintStrength = 0.26
                s.primaryColorHex = "#5E81AC"
                s.secondaryColorHex = "#2E3440"
                s.accentColorHex = "#88C0D0"
                s.borderColorHex = "#D8DEE9"
                s.borderOpacity = 0.30
                s.cornerRadius = 20
                s.fontStyle = .rounded
                return s
            }()
        ),
        ThemePreset(
            id: "warm-studio",
            name: "Warm Dusk Studio",
            description: "Sunset amber & espresso tinted glass with golden accents",
            style: {
                var s = BoxStyle()
                s.useGlobalTheme = false
                s.colorSource = .custom
                s.backgroundMode = .gradient
                s.material = .hudWindow
                s.backgroundOpacity = 0.52
                s.tintStrength = 0.30
                s.primaryColorHex = "#7C2D12"
                s.secondaryColorHex = "#1C1917"
                s.accentColorHex = "#FBBF24"
                s.borderColorHex = "#FDE68A"
                s.borderOpacity = 0.28
                s.cornerRadius = 18
                s.fontStyle = .serif
                return s
            }()
        )
    ]
}

public enum ThemeEngine {
    /// Resolves effective BoxStyle for a widget (inheriting Global Theme, while ALWAYS honoring
    /// explicit per-widget behavior toggles such as Song Color, Privacy Redaction, Headerless, and Hover Auto-Dim!).
    public static func resolvedStyle(for instance: WidgetInstance, globalTheme: BoxStyle) -> BoxStyle {
        if instance.style.useGlobalTheme {
            var merged = globalTheme
            merged.useGlobalTheme = true
            // Preserve per-box explicit overrides even while inheriting the global theme!
            if instance.style.colorSource != .auto {
                merged.colorSource = instance.style.colorSource
            }
            merged.hideHeader = instance.style.hideHeader || globalTheme.hideHeader
            merged.redactOnLockScreen = instance.style.redactOnLockScreen
            merged.blurInPrivacyMode = instance.style.blurInPrivacyMode
            merged.hoverAutoDimEnabled = instance.style.hoverAutoDimEnabled || globalTheme.hoverAutoDimEnabled
            if instance.style.hoverAutoDimEnabled {
                merged.idleOpacity = instance.style.idleOpacity
            }
            if !instance.style.backgroundImagePath.isEmpty {
                merged.backgroundImagePath = instance.style.backgroundImagePath
                merged.backgroundImageOpacity = instance.style.backgroundImageOpacity
                merged.backgroundImageBlur = instance.style.backgroundImageBlur
            }
            if instance.style.breathingGlowWhenActive {
                merged.breathingGlowWhenActive = true
            }
            return merged
        }
        return instance.style
    }

    /// Pure helper: determines whether a widget should be blurred by active Privacy Mode.
    /// The Privacy Mode toggle widget itself is NEVER blurred, and Studio Mode previews stay clear.
    public static func shouldBlurForPrivacyMode(
        kind: WidgetKind,
        style: BoxStyle,
        isPrivacyModeEnabled: Bool,
        isStudioPreview: Bool
    ) -> Bool {
        guard !isStudioPreview, kind != .privacyMode else { return false }
        return isPrivacyModeEnabled && style.blurInPrivacyMode
    }

    /// Pure helper: determines whether a widget should be blurred by Lock-Screen Redaction.
    public static func shouldBlurForLockRedaction(
        kind: WidgetKind,
        style: BoxStyle,
        isLockScreen: Bool,
        isStudioPreview: Bool
    ) -> Bool {
        guard !isStudioPreview, kind != .privacyMode else { return false }
        return isLockScreen && style.redactOnLockScreen
    }

    /// Resolves the active AdaptivePalette for a widget box based on its explicit `colorSource` and `backgroundMode`.
    static func resolvedPalette(
        for instance: WidgetInstance,
        style: BoxStyle,
        weatherPalette: DominantColorExtractor.AdaptivePalette,
        spotifyPalette: DominantColorExtractor.AdaptivePalette
    ) -> DominantColorExtractor.AdaptivePalette {
        switch style.colorSource {
        case .spotifySong:
            return spotifyPalette
        case .spotifyAccentOnly:
            // Keeps neutral/custom primary & secondary background colors while applying live Spotify Song accent highlights!
            return DominantColorExtractor.AdaptivePalette(
                primary: Color(hex: style.primaryColorHex).opacity(0.35),
                secondary: Color(hex: style.secondaryColorHex).opacity(0.35),
                highlight: spotifyPalette.highlight
            )
        case .weather:
            return weatherPalette
        case .custom:
            return DominantColorExtractor.AdaptivePalette(
                primary: Color(hex: style.primaryColorHex),
                secondary: Color(hex: style.secondaryColorHex),
                highlight: Color(hex: style.accentColorHex)
            )
        case .auto:
            switch style.backgroundMode {
            case .adaptiveGlass:
                switch instance.kind {
                case .spotify, .appleMusic, .audioControl, .todoCountdown, .systemStats, .bambuLab, .mediaServer, .entertainmentTracker, .gamingHub:
                    return spotifyPalette
                default:
                    return weatherPalette
                }
            case .customGlass, .solid, .gradient, .borderless:
                return DominantColorExtractor.AdaptivePalette(
                    primary: Color(hex: style.primaryColorHex),
                    secondary: Color(hex: style.secondaryColorHex),
                    highlight: Color(hex: style.accentColorHex)
                )
            }
        }
    }
}
