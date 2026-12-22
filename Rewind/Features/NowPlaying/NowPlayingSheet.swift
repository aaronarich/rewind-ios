import SwiftUI

/// Detailed Now Playing sheet styled in warm Family.co cards, featuring the Bayer dither
/// flashlight, crumbling track-change cover, hopping cassette playhead, and tactile action pills.
struct NowPlayingSheet: View {
    let track: NowPlayingTrack
    let onNavigate: (LibraryRoute) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container
    @State private var revealOriginal = false

    private var coverHint: String {
        if revealOriginal { return "Tap cover to bring the dither back" }
        return container.whimsy.isPlayful ? "Hold and rub to peek through the dither" : "Hold cover to see the original"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: RewindMetrics.sectionSpacing) {
                    // Live Status Pill
                    HStack(spacing: 10) {
                        HStack(spacing: 7) {
                            if track.isPaused {
                                Image(systemName: "pause.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Color.white)
                            } else {
                                AnimatedEqualizer(tint: .white, height: 12)
                            }
                            Text(track.isPaused ? "Paused" : "Now Playing")
                                .font(RewindFont.pillLabel)
                                .foregroundStyle(Color.white)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(RewindColor.brand, in: Capsule())

                        Spacer()

                        Text(track.origin.badgeLabel)
                            .font(RewindFont.monoSmallBold)
                            .foregroundStyle(RewindColor.inkMuted)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RewindColor.surface, in: Capsule())
                    }

                    // Cover Card with Flashlight & Crumbling transitions
                    FamilyCard(padding: 18) {
                        VStack(spacing: 14) {
                            CrumblingCover(
                                track: track,
                                cornerRadius: 20,
                                request: { container.coverRequest($0, pixels: 112, isLarge: true) }
                            ) {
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
                                    .font(RewindFont.caption)
                                    .foregroundStyle(RewindColor.inkSubtle)
                            }

                            if track.durationMs ?? 0 > 0 {
                                EditorialRule(subtle: true)
                                PlayheadView(track: track, hops: true)
                                    .padding(.top, 2)
                            }
                        }
                    }

                    // Track Metadata + Family Action Pills
                    FamilyCard(padding: 18) {
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(track.trackName)
                                    .font(RewindFont.displayTitle)
                                    .foregroundStyle(RewindColor.ink)

                                Text(track.artistName)
                                    .font(RewindFont.sectionTitle)
                                    .foregroundStyle(RewindColor.inkMuted)

                                if let album = track.releaseName, !album.isEmpty {
                                    Text(album)
                                        .font(RewindFont.caption)
                                        .foregroundStyle(RewindColor.inkSubtle)
                                }
                            }

                            HStack(spacing: 8) {
                                FamilyButton(title: "Track", systemImage: "music.note", variant: .primary) {
                                    dismiss()
                                    onNavigate(.track(artist: track.artistName, track: track.trackName))
                                }
                                .accessibilityLabel("View track")

                                FamilyButton(title: "Artist", systemImage: "person.fill", variant: .secondary) {
                                    dismiss()
                                    onNavigate(.artist(name: track.artistName))
                                }
                                .accessibilityLabel("View artist")
                            }

                            if let album = track.releaseName, !album.isEmpty {
                                FamilyButton(title: "View Album", systemImage: "square.stack", variant: .secondary) {
                                    dismiss()
                                    onNavigate(.album(artist: track.artistName, release: album))
                                }
                                .accessibilityLabel("View album")
                            }
                        }
                    }
                }
                .padding(.horizontal, RewindMetrics.gutter)
                .padding(.vertical, 12)
            }
            .background(RewindColor.paper)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(RewindFont.pillLabel)
                }
            }
        }
        .presentationCornerRadius(RewindMetrics.trayRadius)
        .presentationBackground(RewindColor.paper)
    }
}
