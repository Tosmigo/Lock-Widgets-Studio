import AppKit
import Foundation

/// Dedicated high-frequency observable stores separated from `WidgetStore` so updates to
/// System Stats, Spotify, Deep Hardware, or Network Ping ONLY redraw their own widget
/// instead of triggering all 13+ widgets and forcing WindowServer to re-composite frosted glass.

@MainActor
final class SystemStatsStore: ObservableObject {
    @Published private(set) var snapshot: SystemStatsSnapshot = SystemStatsSnapshot()

    func updateIfVisiblyChanged(_ next: SystemStatsSnapshot) {
        if snapshot.hasVisibleChange(comparedTo: next) {
            snapshot = next
        }
    }
}

@MainActor
final class DeepHardwareStore: ObservableObject {
    @Published private(set) var snapshot: DeepHardwareSnapshot = DeepHardwareSnapshot()

    func updateIfChanged(_ next: DeepHardwareSnapshot) {
        if snapshot != next {
            snapshot = next
        }
    }
}

@MainActor
final class NetworkMonitorStore: ObservableObject {
    @Published private(set) var snapshot: NetworkMonitorSnapshot = NetworkMonitorSnapshot()

    func updateIfChanged(_ next: NetworkMonitorSnapshot) {
        if snapshot != next {
            snapshot = next
        }
    }
}

@MainActor
final class SpotifyStateStore: ObservableObject {
    @Published var track: SpotifyTrackState = SpotifyTrackState()
    @Published var artwork: NSImage? = nil
    @Published var currentTrackLyrics: TrackLyricsResult? = nil
    @Published var isLoadingLyrics: Bool = false
    @Published var webAPILiked: Bool = false
    @Published var isUpdatingLike: Bool = false
    @Published var feedbackToast: String? = nil

    var isCurrentTrackLiked: Bool { webAPILiked }

    /// Only updates `@Published track` when metadata/state actually changed or playback position
    /// drifted by more than 2.0 seconds, preventing pointless redraws during periodic syncs.
    func updateTrackIfMeaningfullyChanged(_ next: SpotifyTrackState) -> Bool {
        let metadataChanged = (
            track.isRunning != next.isRunning ||
            track.isPlaying != next.isPlaying ||
            track.trackID != next.trackID ||
            track.title != next.title ||
            track.artist != next.artist ||
            track.album != next.album ||
            abs(track.durationSeconds - next.durationSeconds) > 0.5
        )
        let currentInterp = track.interpolatedPosition(at: next.lastSyncDate)
        let positionDrifted = abs(currentInterp - next.positionSeconds) > 2.0
        guard metadataChanged || positionDrifted else { return false }
        track = next
        return true
    }
}

/// Pure helper used by `WindowManager` and `WidgetStore` to guarantee ONLY widgets visible on
/// the active layer are mounted and polled (zero duplicate Desktop+Lock panels, zero wasted blur).
public enum WidgetLayerPolicy {
    public static func shouldMount(
        visibility: WidgetVisibility,
        forLockLayer: Bool,
        isLockLayerActive: Bool,
        showOnDesktopWhenUnlocked: Bool
    ) -> Bool {
        guard forLockLayer == isLockLayerActive else { return false }
        if forLockLayer {
            return visibility == .both || visibility == .lockScreenOnly
        } else {
            return showOnDesktopWhenUnlocked && (visibility == .both || visibility == .desktopOnly)
        }
    }

    public static func isVisibleOnActiveLayer(
        visibility: WidgetVisibility,
        isLockLayerActive: Bool,
        showOnDesktopWhenUnlocked: Bool
    ) -> Bool {
        if isLockLayerActive {
            return visibility == .both || visibility == .lockScreenOnly
        } else {
            return showOnDesktopWhenUnlocked && (visibility == .both || visibility == .desktopOnly)
        }
    }
}
