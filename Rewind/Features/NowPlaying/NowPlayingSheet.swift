import SwiftUI

/// Detailed Now Playing sheet showing live playback state, a flashlight for the Bayer dither,
/// and source diagnostics (Spotify SDK/Web Live, Apple Music local, or Rewind Server).
struct NowPlayingSheet: View {
    let track: NowPlayingTrack
    let onNavigate: (LibraryRoute) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container
    @State private var revealOriginal = false

    private var coverHint: String {
        if revealOriginal { return "Tap to bring the dither back" }
        return container.whimsy.isPlayful ? "Hold and drag to rub away the dither" : "Hold to see the original"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    // Live banner matching ListeningReport.tsx
                    HStack {
                        HStack(spacing: 8) {
                            if track.isPaused {
                                Image(systemName: "pause.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.white)
                            } else {
                                AnimatedEqualizer(tint: .white, height: 12)
                            }
                            Text(track.isPaused ? "PAUSED" : "NOW PLAYING")
                                .font(RewindFont.monoLabelBold)
                                .foregroundStyle(Color.white)
                        }
                        Spacer()
                        Text(track.origin.badgeLabel)
                            .font(RewindFont.monoSmall)
                            .foregroundStyle(Color.white.opacity(0.9))
                    }
                    .padding(.horizontal, RewindMetrics.gutter)
                    .frame(height: 36)
                    .background(RewindColor.brand)

                    EditorialRule()

                    // Large cover: a finger held on it is a flashlight
                    VStack(spacing: 14) {
                        CrumblingCover(track: track, request: {
                            container.coverRequest($0, pixels: 112, isLarge: true)
                        }) {
                            LargeCoverView(
                                urlString: track.artworkURL,
                                isDithered: container.bayerDitherEnabled && !revealOriginal
                            )
                        }
                        .frame(maxWidth: 320)
                        .onTapGesture {
                            withAnimation(.easeOut(duration: 0.2)) {
                                revealOriginal.toggle()
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Album artwork")
                        .accessibilityHint("Double tap to toggle the dither overlay")
                        .accessibilityAddTraits(.isButton)

                        if container.bayerDitherEnabled {
                            Text(coverHint)
                                .font(RewindFont.monoSmall)
                                .foregroundStyle(RewindColor.inkSubtle)
                        }
                    }
                    .padding(24)

                    EditorialRule()

                    if track.durationMs ?? 0 > 0 {
                        PlayheadView(track: track, hops: true)
                            .padding(.horizontal, RewindMetrics.gutter)
                            .padding(.vertical, 8)
                        EditorialRule()
                    }

                    // Metadata & Quick Drill-Down Links
                    VStack(alignment: .leading, spacing: 10) {
                        Text(track.trackName)
                            .font(RewindFont.displayTitle)
                            .foregroundStyle(RewindColor.ink)

                        Text(track.artistName)
                            .font(RewindFont.sectionTitle)
                            .foregroundStyle(RewindColor.inkMuted)

                        if let album = track.releaseName, !album.isEmpty {
                            Text(album)
                                .font(RewindFont.monoMetric)
                                .foregroundStyle(RewindColor.inkSubtle)
                        }

                        // Liquid Glass action pills to jump directly into cached library reports
                        GlassEffectContainer(spacing: 8) {
                            HStack(spacing: 8) {
                                Button {
                                    dismiss()
                                    onNavigate(.track(artist: track.artistName, track: track.trackName))
                                } label: {
                                    actionLabel("Track")
                                }
                                .buttonStyle(.glassProminent)
                                .tint(RewindColor.brand)
                                .accessibilityLabel("View track")

                                Button {
                                    dismiss()
                                    onNavigate(.artist(name: track.artistName))
                                } label: {
                                    actionLabel("Artist")
                                }
                                .buttonStyle(.glass)
                                .accessibilityLabel("View artist")

                                if let album = track.releaseName, !album.isEmpty {
                                    Button {
                                        dismiss()
                                        onNavigate(.album(artist: track.artistName, release: album))
                                    } label: {
                                        actionLabel("Album")
                                    }
                                    .buttonStyle(.glass)
                                    .accessibilityLabel("View album")
                                }
                            }
                        }
                        .controlSize(.large)
                        .padding(.top, 12)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(RewindMetrics.gutter)
                }
            }
            .background(RewindColor.paper)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(RewindFont.bodyMedium)
                }
            }
        }
    }

    /// Equal-width, full-height labels so the three actions read as one row of matching buttons.
    private func actionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(RewindFont.monoLabelBold)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
    }
}
