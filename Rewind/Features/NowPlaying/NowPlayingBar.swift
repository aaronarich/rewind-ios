import SwiftUI

/// Floating Liquid Glass Now Playing accessory used inside `.tabViewBottomAccessory`.
/// Automatically adapts between `.expanded` (above tab bar) and `.inline` (docked on scroll).
struct NowPlayingBar: View {
    let track: NowPlayingTrack
    let onTap: () -> Void

    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                DitheredArtworkView(
                    urlString: track.artworkURL,
                    pixelGrid: 32,
                    cornerRadius: 6,
                    showBorder: false,
                    accentPlaceholder: true,
                    allowPressReveal: false
                )
                .frame(width: placement == .inline ? 28 : 34, height: placement == .inline ? 28 : 34)

                VStack(alignment: .leading, spacing: 1) {
                    Text(track.trackName)
                        .font(RewindFont.sans(13, weight: .medium, relativeTo: .footnote))
                        .foregroundStyle(RewindColor.ink)
                        .lineLimit(1)
                    Text(track.artistName)
                        .font(RewindFont.caption)
                        .foregroundStyle(RewindColor.inkMuted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if placement != .inline {
                    Text(track.origin.badgeLabel)
                        .font(RewindFont.monoMicroBold)
                        .foregroundStyle(RewindColor.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(RewindColor.brandSoft)
                        .clipShape(Capsule())
                }

                if track.isPaused {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(RewindColor.inkMuted)
                } else {
                    AnimatedEqualizer(tint: RewindColor.accent, height: 12)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(track.isPaused ? "Paused" : "Now playing"), \(track.trackName) by \(track.artistName)"
        )
        .accessibilityHint("Opens Now Playing")
    }
}
