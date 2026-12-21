import SwiftUI

/// Detailed Now Playing sheet showing live playback state, interactive Bayer dither reveal,
/// and source diagnostics (Spotify SDK/Web Live, Apple Music local, or Rewind Server).
struct NowPlayingSheet: View {
    let track: NowPlayingTrack
    let onNavigate: (LibraryRoute) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var revealOriginal = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    // Cobalt live banner matching ListeningReport.tsx
                    HStack {
                        HStack(spacing: 8) {
                            if track.isPaused {
                                Image(systemName: "pause.fill")
                                    .font(.caption)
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
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(RewindColor.brand)

                    EditorialRule()

                    // Large interactive Bayer-dithered artwork
                    VStack(spacing: 14) {
                        DitheredArtworkView(
                            urlString: track.artworkURL,
                            pixelGrid: 112,
                            accentPlaceholder: true,
                            allowPressReveal: !revealOriginal
                        )
                        .frame(maxWidth: 320)
                        .onTapGesture {
                            withAnimation(.easeOut(duration: 0.2)) {
                                revealOriginal.toggle()
                            }
                        }

                        Text("Hold cover to dissolve 4×4 Bayer dither")
                            .font(RewindFont.monoSmall)
                            .foregroundStyle(RewindColor.inkSubtle)
                    }
                    .padding(24)

                    EditorialRule()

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

                        if let duration = track.durationMs {
                            HStack {
                                Text("TRACK LENGTH")
                                    .font(RewindFont.monoSmall)
                                    .foregroundStyle(RewindColor.inkMuted)
                                Spacer()
                                Text(RewindFormat.durationMs(duration))
                                    .font(RewindFont.monoMetric)
                                    .monospacedDigit()
                                    .foregroundStyle(RewindColor.ink)
                            }
                            .padding(.top, 8)
                        }

                        // Liquid Glass action pills to jump directly into cached library reports
                        GlassEffectContainer(spacing: 8) {
                            HStack(spacing: 8) {
                                Button("View Track") {
                                    dismiss()
                                    onNavigate(.track(artist: track.artistName, track: track.trackName))
                                }
                                .font(RewindFont.monoLabelBold)
                                .buttonStyle(.glassProminent)
                                .tint(RewindColor.brand)

                                Button("View Artist") {
                                    dismiss()
                                    onNavigate(.artist(name: track.artistName))
                                }
                                .font(RewindFont.monoLabelBold)
                                .buttonStyle(.glass)

                                if let album = track.releaseName, !album.isEmpty {
                                    Button("Album") {
                                        dismiss()
                                        onNavigate(.album(artist: track.artistName, release: album))
                                    }
                                    .font(RewindFont.monoLabelBold)
                                    .buttonStyle(.glass)
                                }
                            }
                        }
                        .padding(.top, 12)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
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
}
