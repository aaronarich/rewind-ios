import SwiftUI

/// Tactile Family-inspired floating Now Playing capsule bar (zero Liquid Glass!).
/// Sits gracefully above the tab bar with warm card elevation, rounded Bayer cover art,
/// origin badge, and animated equalizer.
struct NowPlayingBar: View {
    let track: NowPlayingTrack
    let onTap: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 11) {
                DitheredArtworkView(
                    urlString: track.artworkURL,
                    pixelGrid: 32,
                    cornerRadius: 9,
                    showBorder: false,
                    accentPlaceholder: true,
                    allowPressReveal: false
                )
                .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 1) {
                    Text(track.trackName)
                        .font(RewindFont.pillLabel)
                        .foregroundStyle(RewindColor.ink)
                        .lineLimit(1)
                    Text(track.artistName)
                        .font(RewindFont.caption)
                        .foregroundStyle(RewindColor.inkMuted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(track.origin.badgeLabel)
                    .font(RewindFont.monoMicroBold)
                    .foregroundStyle(BandPaint.lead.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(BandPaint.lead.soft, in: Capsule())

                if track.isPaused {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(RewindColor.inkMuted)
                } else {
                    AnimatedEqualizer(tint: BandPaint.lead.pop, height: 13)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 54)
            .background(RewindColor.card, in: Capsule())
            .overlay(
                Capsule().strokeBorder(RewindColor.rule, lineWidth: 1)
            )
            .shadow(
                color: colorScheme == .light ? Color.black.opacity(0.10) : Color.black.opacity(0.42),
                radius: 16,
                x: 0,
                y: 6
            )
            .contentShape(Capsule())
        }
        .buttonStyle(TactilePressStyle(scale: 0.98))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(track.isPaused ? "Paused" : "Now playing"), \(track.trackName) by \(track.artistName)"
        )
        .accessibilityHint("Opens Now Playing")
    }
}
