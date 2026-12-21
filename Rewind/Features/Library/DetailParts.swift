import SwiftUI

/// Shared header for the Artist / Album / Track drill-downs: hero cover, accent eyebrow,
/// display title, and a slot for links and dates. One implementation keeps the three pages
/// pixel-identical in artwork size, spacing, and type.
struct DetailHeader<Details: View>: View {
    let eyebrow: String
    let title: String
    let artworkURL: String?
    var onTapArtwork: (() -> Void)? = nil
    @ViewBuilder let details: () -> Details

    @Environment(\.bandPaint) private var paint

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                if let artworkURL {
                    Button {
                        onTapArtwork?()
                    } label: {
                        DitheredArtworkView(urlString: artworkURL, pixelGrid: 56, allowPressReveal: false)
                            .frame(width: RewindMetrics.heroArtwork, height: RewindMetrics.heroArtwork)
                    }
                    .buttonStyle(.plain)
                    .disabled(onTapArtwork == nil)
                    .accessibilityLabel("View artwork")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(eyebrow.uppercased())
                        .font(RewindFont.monoLabel)
                        .foregroundStyle(paint.accent)
                    Text(title)
                        .font(RewindFont.displayTitle)
                        .foregroundStyle(RewindColor.ink)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    details()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(RewindMetrics.gutter)

            EditorialRule()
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
    /// Common chrome for drill-down screens: paper background, inline title, the dither sweep
    /// while refreshing, and a fade when the first report lands.
    func detailScreen(title: String, isRefreshing: Bool, hasContent: Bool) -> some View {
        background(RewindColor.paper)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .refreshIndicator(isActive: isRefreshing && hasContent)
            .animation(.easeOut(duration: 0.25), value: hasContent)
    }
}
