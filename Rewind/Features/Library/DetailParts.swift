import SwiftUI

/// Shared hero header for Artist / Album / Track drill-downs inside a `FamilyCard`:
/// rounded Bayer artwork, colored eyebrow pill, display title, and metadata links.
struct DetailHeader<Details: View>: View {
    let eyebrow: String
    let title: String
    let artworkURL: String?
    var onTapArtwork: (() -> Void)? = nil
    @ViewBuilder let details: () -> Details

    @Environment(\.bandPaint) private var paint

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                if let artworkURL {
                    Button {
                        onTapArtwork?()
                    } label: {
                        DitheredArtworkView(
                            urlString: artworkURL,
                            pixelGrid: 56,
                            cornerRadius: RewindMetrics.tileRadius,
                            allowPressReveal: false
                        )
                        .frame(width: RewindMetrics.heroArtwork, height: RewindMetrics.heroArtwork)
                    }
                    .buttonStyle(TactilePressStyle(scale: 0.96))
                    .disabled(onTapArtwork == nil)
                    .accessibilityLabel("View artwork")
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(eyebrow)
                        .font(RewindFont.eyebrow)
                        .foregroundStyle(paint.accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(paint.soft, in: Capsule())

                    Text(title)
                        .font(RewindFont.displayTitle)
                        .foregroundStyle(RewindColor.ink)
                        .lineLimit(3)
                        .minimumScaleFactor(0.72)
                        .accessibilityAddTraits(.isHeader)

                    details()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(RewindMetrics.cardPadding)

            EditorialRule(subtle: true)
        }
    }
}

/// Mono metadata line under a detail title (`First played Nov 17, 2022`).
struct DetailMetaText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(RewindFont.monoSmall)
            .foregroundStyle(RewindColor.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// Common chrome for drill-down screens: warm canvas background, inline title,
    /// dither sweep while refreshing, and smooth entrance fade.
    func detailScreen(title: String, isRefreshing: Bool, hasContent: Bool) -> some View {
        background(RewindColor.paper)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .refreshIndicator(isActive: isRefreshing && hasContent)
            .animation(.easeOut(duration: 0.25), value: hasContent)
    }
}
