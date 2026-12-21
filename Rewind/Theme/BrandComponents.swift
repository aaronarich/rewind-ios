import SwiftUI

/// Rewind's signature cobalt square with white double-triangle rewind mark (`BrandMark.tsx`).
struct BrandMark: View {
    enum Size {
        case sm, md, lg

        var box: CGFloat {
            switch self {
            case .sm: 20
            case .md: 26
            case .lg: 34
            }
        }

        var icon: CGFloat {
            switch self {
            case .sm: 11
            case .md: 14
            case .lg: 18
            }
        }
    }

    var size: Size = .md

    var body: some View {
        ZStack {
            Rectangle()
                .fill(RewindColor.brand)
            RewindGlyphShape()
                .fill(Color.white)
                .frame(width: size.icon, height: size.icon)
        }
        .frame(width: size.box, height: size.box)
        .accessibilityHidden(true)
    }
}

/// Exact SVG path `M11 18 3 12l8-6v12Zm10 0-8-6 8-6v12Z` in 24x24 coordinates.
struct RewindGlyphShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var path = Path()
        // Left triangle
        path.move(to: CGPoint(x: 11 * sx, y: 18 * sy))
        path.addLine(to: CGPoint(x: 3 * sx, y: 12 * sy))
        path.addLine(to: CGPoint(x: 11 * sx, y: 6 * sy))
        path.closeSubpath()
        // Right triangle
        path.move(to: CGPoint(x: 21 * sx, y: 18 * sy))
        path.addLine(to: CGPoint(x: 13 * sx, y: 12 * sy))
        path.addLine(to: CGPoint(x: 21 * sx, y: 6 * sy))
        path.closeSubpath()
        return path
    }
}

/// Animated 3-bar equalizer matching `.eq-bar-1/2/3` in `app.css`.
struct AnimatedEqualizer: View {
    var tint: Color = .white
    var height: CGFloat = 12
    @State private var animate = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            bar(minScale: 0.28, duration: 0.85, delay: 0.0)
            bar(minScale: 0.35, duration: 0.68, delay: 0.16)
            bar(minScale: 0.24, duration: 0.98, delay: 0.32)
        }
        .frame(height: height)
        .onAppear { animate = true }
        .accessibilityHidden(true)
    }

    private func bar(minScale: CGFloat, duration: Double, delay: Double) -> some View {
        Rectangle()
            .fill(tint)
            .frame(width: 2)
            .scaleEffect(y: animate ? 1.0 : minScale, anchor: .bottom)
            .animation(
                .easeInOut(duration: duration).repeatForever(autoreverses: true).delay(delay),
                value: animate
            )
    }
}

/// Crisp 1px editorial rule matching Rewind's `border-rule`.
struct EditorialRule: View {
    var subtle: Bool = false

    var body: some View {
        Rectangle()
            .fill(subtle ? RewindColor.subtleRule : RewindColor.rule)
            .frame(height: subtle ? 0.5 : 1)
    }
}

/// Editorial band header matching `SectionBand.tsx` + section heading strip.
struct SectionBandHeader: View {
    let title: String
    var trailingLabel: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(RewindFont.sectionTitle)
                    .foregroundStyle(RewindColor.ink)
                Spacer()
                if let trailingLabel {
                    Text(trailingLabel.uppercased())
                        .font(RewindFont.monoLabel)
                        .foregroundStyle(RewindColor.inkMuted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            EditorialRule()
        }
        .background(RewindColor.paper)
    }
}

/// One cell in the 2x2 Overview / LibraryHeader headline metrics grid.
struct MetricCell: View {
    let label: String
    let value: String
    var accent: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(label.uppercased())
                .font(RewindFont.monoLabel)
                .foregroundStyle(accent ? RewindColor.accent : RewindColor.inkMuted)
                .lineLimit(1)
            Text(value)
                .font(RewindFont.metricValue)
                .monospacedDigit()
                .foregroundStyle(accent ? RewindColor.accent : RewindColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RewindColor.paper)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

/// Single-row compact metrics used on Artist / Album / Track drill-downs, where the headline
/// numbers should not push the charts and lists below the fold.
struct MetricStrip: View {
    struct Item {
        let label: String
        let value: String
        var accent: Bool = false
    }

    let items: [Item]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Rectangle().fill(RewindColor.rule).frame(width: 1)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.label.uppercased())
                        .font(RewindFont.monoSmall)
                        .foregroundStyle(item.accent ? RewindColor.accent : RewindColor.inkMuted)
                    Text(item.value)
                        .font(RewindFont.sans(22, weight: .regular, relativeTo: .title2))
                        .monospacedDigit()
                        .foregroundStyle(item.accent ? RewindColor.accent : RewindColor.ink)
                        .minimumScaleFactor(0.6)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.label)
                .accessibilityValue(item.value)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(RewindColor.paper)
    }
}

/// Rewind's signature 4x4 Bayer color-dithered artwork view matching `DitheredImage.tsx`.
/// Renders the pixelated dithered cover over the crisp original and dissolves cleanly on press.
struct DitheredArtworkView: View {
    let urlString: String?
    var pixelGrid: CGFloat = 56
    var cornerRadius: CGFloat = 0
    var showBorder: Bool = true
    var accentPlaceholder: Bool = false
    var allowPressReveal: Bool = true

    private struct LoadedArtwork {
        let key: String
        let original: UIImage
        let dithered: UIImage?
    }

    @Environment(AppContainer.self) private var container
    @State private var loaded: LoadedArtwork?
    @State private var isPressed = false

    /// Small thumbnails use Spotify's 300px rendition; everything is downsampled to what is drawn.
    private var request: (url: String, maxPixelSize: Int)? {
        guard let raw = urlString, !raw.isEmpty else { return nil }
        return pixelGrid <= 64
            ? (RewindFormat.spotifyThumbnailURL(raw), 300)
            : (raw, 640)
    }

    private var loadKey: String { "\(urlString ?? "")-\(Int(pixelGrid))" }

    /// Loaded state for this exact URL, or a synchronous warm-cache hit so rows scrolled back
    /// into view (and screens revisited) render artwork on the first frame with no placeholder flash.
    private var artwork: (original: UIImage, dithered: UIImage?)? {
        if let loaded, loaded.key == loadKey {
            return (loaded.original, loaded.dithered)
        }
        guard let request else { return nil }
        return container.artworkCache
            .cachedPair(for: request.url, pixels: Int(pixelGrid), maxPixelSize: request.maxPixelSize)
            .map { ($0.original, $0.dithered) }
    }

    var body: some View {
        let showDitherOverlay = container.bayerDitherEnabled && !(allowPressReveal && isPressed)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let artwork {
                    Image(uiImage: artwork.original)
                        .resizable()
                        .scaledToFill()
                    if let dithered = artwork.dithered {
                        Image(uiImage: dithered)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFill()
                            .opacity(showDitherOverlay ? 1.0 : 0.0)
                            .animation(.easeOut(duration: 0.2), value: showDitherOverlay)
                    }
                } else {
                    placeholderView
                }
            }
            .clipShape(shape)
            .overlay {
                if showBorder {
                    shape.strokeBorder(RewindColor.rule, lineWidth: 1)
                }
            }
            .contentShape(shape)
            .modifier(PressRevealModifier(enabled: allowPressReveal, isPressed: $isPressed))
            .task(id: loadKey) {
                await loadArtwork()
            }
    }

    private var placeholderView: some View {
        ZStack {
            (accentPlaceholder ? RewindColor.brand : RewindColor.surface)
            Image(systemName: "opticaldisc")
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(accentPlaceholder ? Color.white.opacity(0.8) : RewindColor.inkSubtle)
        }
    }

    private func loadArtwork() async {
        let key = loadKey
        guard let request else {
            loaded = nil
            return
        }
        let pair = await container.artworkCache.ditheredImage(
            for: request.url,
            pixels: Int(pixelGrid),
            maxPixelSize: request.maxPixelSize
        )
        guard !Task.isCancelled else { return }
        loaded = pair.map { LoadedArtwork(key: key, original: $0.original, dithered: $0.dithered) }
    }
}

/// Attaches the press-to-reveal gesture only where it is wanted, so plain thumbnails inside
/// rows never compete with the row's own tap or the list's scroll gesture.
private struct PressRevealModifier: ViewModifier {
    let enabled: Bool
    @Binding var isPressed: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.onLongPressGesture(minimumDuration: 0.08, pressing: { isPressed = $0 }, perform: {})
        } else {
            content
        }
    }
}

/// Full-screen artwork lightbox revealing the crisp undithered album cover.
struct ArtworkLightboxSheet: View {
    let urlString: String
    let title: String
    let subtitle: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container
    @State private var fullImage: UIImage?
    @State private var ditheredImage: UIImage?
    @State private var showDithered = false

    var body: some View {
        NavigationStack {
            ZStack {
                RewindColor.paper.ignoresSafeArea()
                VStack(spacing: 20) {
                    Spacer()
                    Group {
                        if let fullImage {
                            ZStack {
                                Image(uiImage: fullImage)
                                    .resizable()
                                    .scaledToFill()
                                if let ditheredImage {
                                    Image(uiImage: ditheredImage)
                                        .interpolation(.none)
                                        .resizable()
                                        .scaledToFill()
                                        .opacity(showDithered ? 1 : 0)
                                        .animation(.easeOut(duration: 0.2), value: showDithered)
                                }
                            }
                            .aspectRatio(1, contentMode: .fit)
                            .clipped()
                            .overlay(Rectangle().strokeBorder(RewindColor.rule, lineWidth: 1))
                        } else {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .aspectRatio(1, contentMode: .fit)
                        }
                    }
                    .padding(.horizontal, 24)

                    VStack(spacing: 4) {
                        Text(title)
                            .font(RewindFont.sectionTitle)
                            .foregroundStyle(RewindColor.ink)
                            .multilineTextAlignment(.center)
                        if let subtitle {
                            Text(subtitle)
                                .font(RewindFont.monoMetric)
                                .foregroundStyle(RewindColor.inkMuted)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(.horizontal, 24)

                    Spacer()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(showDithered ? "Original" : "Dither") {
                        withAnimation(.easeOut(duration: 0.2)) {
                            showDithered.toggle()
                        }
                    }
                    .font(RewindFont.monoLabelBold)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(RewindFont.bodyMedium)
                }
            }
            .task {
                if let pair = await container.artworkCache.ditheredImage(for: urlString, pixels: 112, maxPixelSize: 1280) {
                    fullImage = pair.original
                    ditheredImage = pair.dithered
                }
            }
        }
    }
}

/// Interactive Liquid Glass time-range switcher (`7D / 30D / 90D / 365D / ALL`).
struct GlassRangeBar: View {
    @Binding var selection: StatsRange
    @Namespace private var glassNamespace

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(StatsRange.allCases) { range in
                    let isSelected = selection == range
                    Button {
                        withAnimation(.snappy(duration: 0.25)) {
                            selection = range
                        }
                    } label: {
                        Text(range.label)
                            .font(RewindFont.monoLabelBold)
                            .foregroundStyle(isSelected ? Color.white : RewindColor.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .contentShape(.capsule)
                            .glassEffect(
                                isSelected ? .regular.tint(RewindColor.brand) : .regular,
                                in: .capsule
                            )
                            .glassEffectID(range.rawValue, in: glassNamespace)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}
