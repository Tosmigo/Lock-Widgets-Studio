import SwiftUI

/// High-efficiency Spotify+ widget:
/// - Observes `SpotifyStateStore` directly (zero coupling to `WidgetStore` high-frequency updates)
/// - Track header, album art, and control buttons stay 100% STATIC unless track/play-state changes
/// - Only the lightweight scrubber/lyrics region ticks via `TimelineView` — at 1.0s while playing
///   (0.5s only when synced lyrics are open) and ZERO timer when paused/stopped!
struct SpotifyWidgetView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var spotify: SpotifyStateStore
    let instance: WidgetInstance
    let style: BoxStyle
    let palette: DominantColorExtractor.AdaptivePalette

    @State private var showLyrics: Bool = false
    @State private var isScrubbing: Bool = false
    @State private var scrubSeconds: Double = 0

    private var scale: CGFloat { CGFloat(style.fontScale) }
    private var design: Font.Design { style.fontStyle.swiftUIDesign }
    private var textColor: Color { Color(hex: style.textColorHex) }

    var body: some View {
        let track = spotify.track

        VStack(alignment: .leading, spacing: 8) {
            if showLyrics && track.hasTrack {
                liveLyricsContainer(track: track)
            } else {
                trackHeaderView(track: track)
            }

            Spacer(minLength: 2)

            if track.hasTrack && track.durationSeconds > 1 {
                liveScrubberContainer(track: track)
            }

            // Bottom Control Row: Real Spotify Like | Prev / Play-Pause / Next | Lyrics Toggle
            HStack(spacing: 6) {
                if track.hasTrack {
                    iconChip(
                        symbol: spotify.isCurrentTrackLiked ? "heart.fill" : "heart",
                        tint: spotify.isCurrentTrackLiked
                            ? Color(red: 0.18, green: 0.85, blue: 0.44)
                            : textColor.opacity(store.isSpotifyWebAPIConnected ? 0.78 : 0.40),
                        highlighted: spotify.isCurrentTrackLiked,
                        help: store.isSpotifyWebAPIConnected
                            ? (spotify.isCurrentTrackLiked ? "Remove from Spotify Liked Songs" : "Save to Spotify Liked Songs")
                            : "Sign in to Spotify Web API in Settings to sync Liked Songs"
                    ) {
                        store.spotifyToggleLike()
                    }
                    .disabled(spotify.isUpdatingLike)
                }

                if let toast = spotify.feedbackToast {
                    Text(toast)
                        .font(.system(size: 10 * scale, weight: .semibold, design: design))
                        .foregroundStyle(palette.highlight)
                        .lineLimit(1)
                        .transition(.opacity)
                }

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    transportButton(symbol: "backward.fill", size: 10.5 * scale, circleSize: 26) {
                        store.spotifyPrevious()
                    }
                    transportButton(
                        symbol: track.isPlaying ? "pause.fill" : "play.fill",
                        size: 12.5 * scale,
                        circleSize: 32,
                        prominent: true
                    ) {
                        store.spotifyPlayPause()
                    }
                    transportButton(symbol: "forward.fill", size: 10.5 * scale, circleSize: 26) {
                        store.spotifyNext()
                    }
                }

                Spacer(minLength: 4)

                if track.hasTrack {
                    iconChip(
                        symbol: showLyrics ? "music.note" : "quote.bubble",
                        tint: showLyrics ? palette.highlight : textColor.opacity(0.78),
                        highlighted: showLyrics,
                        help: showLyrics ? "Back to Track" : "Show Synced Lyrics"
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showLyrics.toggle()
                        }
                        if showLyrics && spotify.currentTrackLyrics == nil {
                            Task { await store.loadLyricsForCurrentTrack() }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Isolated Dynamic Subviews (Zero Timer When Paused/Stopped!)

    @ViewBuilder
    private func liveScrubberContainer(track: SpotifyTrackState) -> some View {
        if track.isPlaying && !isScrubbing {
            TimelineView(.periodic(from: .now, by: 1.0)) { context in
                scrubberView(position: track.interpolatedPosition(at: context.date), duration: track.durationSeconds)
            }
        } else {
            scrubberView(position: isScrubbing ? scrubSeconds : track.positionSeconds, duration: track.durationSeconds)
        }
    }

    @ViewBuilder
    private func liveLyricsContainer(track: SpotifyTrackState) -> some View {
        if track.isPlaying && !isScrubbing {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                inlineLyricsView(playbackSeconds: track.interpolatedPosition(at: context.date))
            }
        } else {
            inlineLyricsView(playbackSeconds: isScrubbing ? scrubSeconds : track.positionSeconds)
        }
    }

    // MARK: - Static Track Info Header

    private func trackHeaderView(track: SpotifyTrackState) -> some View {
        HStack(alignment: .center, spacing: 11) {
            ZStack {
                if let art = spotify.artwork {
                    Image(nsImage: art)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 54, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
                        )
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(palette.primary.opacity(0.22))
                        .frame(width: 54, height: 54)
                        .overlay(
                            Image(systemName: track.isPlaying ? "waveform" : "music.note")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(palette.highlight)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                        )
                }
            }

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(track.isPlaying ? Color(red: 0.18, green: 0.85, blue: 0.44) : Color.white.opacity(0.32))
                        .frame(width: 6, height: 6)

                    Text(track.isPlaying ? "SPOTIFY • PLAYING" : (track.hasTrack ? "SPOTIFY • PAUSED" : "SPOTIFY"))
                        .font(.system(size: 9.5 * scale, weight: .bold, design: design))
                        .tracking(0.8)
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity * 0.85))
                }

                if track.hasTrack {
                    Text(track.title)
                        .font(.system(size: 14 * scale, weight: .semibold, design: design))
                        .foregroundStyle(textColor)
                        .lineLimit(1)

                    Text(track.artist)
                        .font(.system(size: 12 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity))
                        .lineLimit(1)
                } else {
                    Text(track.isRunning ? "Ready to play" : "Spotify is idle")
                        .font(.system(size: 13 * scale, weight: .semibold, design: design))
                        .foregroundStyle(textColor.opacity(0.86))
                    Text("Press play to resume music")
                        .font(.system(size: 11 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor.opacity(style.secondaryTextOpacity * 0.8))
                }
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - Compact In-Place Synced Lyrics View

    private func inlineLyricsView(playbackSeconds: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "quote.bubble.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.highlight)
                Text(spotify.track.title)
                    .font(.system(size: 10.5 * scale, weight: .bold, design: design))
                    .foregroundStyle(textColor.opacity(0.75))
                    .lineLimit(1)
                Spacer()
                if spotify.currentTrackLyrics?.status == .synced {
                    Text("SYNCED")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.highlight)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(palette.primary.opacity(0.24))
                        .clipShape(Capsule())
                }
            }

            if spotify.isLoadingLyrics {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini).scaleEffect(0.75)
                    Text("Fetching lyrics...")
                        .font(.system(size: 11.5 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor.opacity(0.68))
                }
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .center)
            } else if let result = spotify.currentTrackLyrics {
                switch result.status {
                case .instrumental:
                    Text("♪ Instrumental track ♪")
                        .font(.system(size: 12 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor.opacity(0.72))
                        .frame(maxWidth: .infinity, minHeight: 38, alignment: .center)

                case .notFound:
                    Text("No lyrics found on LRCLIB for this track.")
                        .font(.system(size: 11.5 * scale, weight: .medium, design: design))
                        .foregroundStyle(textColor.opacity(0.62))
                        .frame(maxWidth: .infinity, minHeight: 38, alignment: .center)

                case .synced:
                    let activeIdx = result.activeLineIndex(at: playbackSeconds) ?? 0
                    let prevLine = activeIdx > 0 ? result.lines[activeIdx - 1].text : nil
                    let curLine = result.lines[activeIdx].text
                    let nextLine = (activeIdx + 1) < result.lines.count ? result.lines[activeIdx + 1].text : nil

                    VStack(alignment: .leading, spacing: 2.5) {
                        if let prevLine {
                            Text(prevLine)
                                .font(.system(size: 10.5 * scale, weight: .medium, design: design))
                                .foregroundStyle(textColor.opacity(0.40))
                                .lineLimit(1)
                        }
                        Text(curLine)
                            .font(.system(size: 12.5 * scale, weight: .bold, design: design))
                            .foregroundStyle(palette.highlight)
                            .lineLimit(2)
                        if let nextLine {
                            Text(nextLine)
                                .font(.system(size: 10.5 * scale, weight: .medium, design: design))
                                .foregroundStyle(textColor.opacity(0.54))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .animation(.easeInOut(duration: 0.2), value: activeIdx)

                case .plain:
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(result.lines.prefix(24)) { line in
                                Text(line.text)
                                    .font(.system(size: 11 * scale, weight: .medium, design: design))
                                    .foregroundStyle(textColor.opacity(0.84))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 54)
                }
            } else {
                Text("Loading lyrics...")
                    .font(.system(size: 11.5 * scale, weight: .medium))
                    .foregroundStyle(textColor.opacity(0.65))
                    .frame(maxWidth: .infinity, minHeight: 38, alignment: .center)
            }
        }
    }

    // MARK: - Interactive Draggable Seek Scrubber

    private func scrubberView(position: Double, duration: Double) -> some View {
        let fraction = max(0, min(1, position / max(1, duration)))

        return VStack(spacing: 3) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .frame(height: isScrubbing ? 6 : 4)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [palette.primary, palette.highlight],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, width * fraction), height: isScrubbing ? 6 : 4)

                    Circle()
                        .fill(.white)
                        .frame(width: isScrubbing ? 11 : 8, height: isScrubbing ? 11 : 8)
                        .offset(x: max(0, min(width - 8, width * fraction - 4)))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let ratio = max(0, min(1, value.location.x / width))
                            isScrubbing = true
                            scrubSeconds = ratio * duration
                        }
                        .onEnded { value in
                            let ratio = max(0, min(1, value.location.x / width))
                            let target = ratio * duration
                            scrubSeconds = target
                            isScrubbing = false
                            store.spotifySeek(to: target)
                        }
                )
            }
            .frame(height: 14)

            HStack {
                Text(formatTime(position))
                Spacer()
                Text(formatTime(duration))
            }
            .font(.system(size: 9.5 * scale, weight: .semibold, design: design))
            .monospacedDigit()
            .foregroundStyle(textColor.opacity(style.secondaryTextOpacity * 0.78))
        }
    }

    private func iconChip(symbol: String, tint: Color, highlighted: Bool = false, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5 * scale, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(highlighted ? palette.primary.opacity(0.28) : Color.white.opacity(0.10))
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(highlighted ? tint.opacity(0.50) : Color.white.opacity(0.14), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func transportButton(symbol: String, size: CGFloat, circleSize: CGFloat, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(prominent ? .black : textColor.opacity(0.92))
                .frame(width: circleSize, height: circleSize)
                .background(prominent ? palette.highlight : Color.white.opacity(0.14))
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(prominent ? 0.35 : 0.16), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
