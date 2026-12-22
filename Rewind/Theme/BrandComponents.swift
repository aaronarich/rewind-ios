import SwiftUI
import UIKit

/// Rewind's signature rounded cobalt/blue mark with crisp white double-triangle rewind icon.
struct BrandMark: View {
    enum Size {
        case sm, md, lg

        var box: CGFloat {
            switch self {
            case .sm: 24
            case .md: 30
            case .lg: 42
            }
        }

        var icon: CGFloat {
            switch self {
            case .sm: 13
            case .md: 16
            case .lg: 22
            }
        }

        var radius: CGFloat {
            switch self {
            case .sm: 7
            case .md: 9
            case .lg: 12
            }
        }
    }

    var size: Size = .md

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size.radius, style: .continuous)
                .fill(RewindColor.brand)
            RewindGlyphShape()
                .fill(Color.white)
                .frame(width: size.icon, height: size.icon)
        }
        .frame(width: size.box, height: size.box)
        .accessibilityHidden(true)
    }
}

/// Exact SVG path `M11 18 3 12l8-6v12Zm10 0-8-6 8-6v12Z` in 24×24 coordinates.
struct RewindGlyphShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var path = Path()
        path.move(to: CGPoint(x: 11 * sx, y: 18 * sy))
        path.addLine(to: CGPoint(x: 3 * sx, y: 12 * sy))
        path.addLine(to: CGPoint(x: 11 * sx, y: 6 * sy))
        path.closeSubpath()
        path.move(to: CGPoint(x: 21 * sx, y: 18 * sy))
        path.addLine(to: CGPoint(x: 13 * sx, y: 12 * sy))
        path.addLine(to: CGPoint(x: 21 * sx, y: 6 * sy))
        path.closeSubpath()
        return path
    }
}

/// Animated 3-bar rounded equalizer matching `.eq-bar-1/2/3`, calming automatically under Reduce Motion.
struct AnimatedEqualizer: View {
    var tint: Color = .white
    var height: CGFloat = 12
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animate = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            bar(restingScale: 0.45, minScale: 0.28, duration: 0.85, delay: 0.0)
            bar(restingScale: 0.85, minScale: 0.35, duration: 0.68, delay: 0.16)
            bar(restingScale: 0.60, minScale: 0.24, duration: 0.98, delay: 0.32)
        }
        .frame(height: height)
        .onAppear {
            if !reduceMotion { animate = true }
        }
        .onChange(of: reduceMotion) { _, reduced in
            animate = !reduced
        }
        .accessibilityHidden(true)
    }

    private func bar(restingScale: CGFloat, minScale: CGFloat, duration: Double, delay: Double) -> some View {
        let scale: CGFloat = reduceMotion ? restingScale : (animate ? 1.0 : minScale)
        return Capsule()
            .fill(tint)
            .frame(width: 2.5)
            .scaleEffect(y: scale, anchor: .bottom)
            .animation(
                reduceMotion ? nil : .easeInOut(duration: duration).repeatForever(autoreverses: true).delay(delay),
                value: animate
            )
    }
}

/// Hairline divider tinted softly against warm linen / obsidian cards.
struct EditorialRule: View {
    var subtle: Bool = false

    var body: some View {
        Rectangle()
            .fill(subtle ? RewindColor.subtleRule : RewindColor.rule)
            .frame(height: subtle ? 0.5 : 1)
    }
}

/// Playful card section header with a color band dot, readable title, and optional trailing pill.
struct SectionBandHeader: View {
    let title: String
    var trailingLabel: String? = nil

    @Environment(\.bandPaint) private var paint

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            Circle()
                .fill(paint.pop)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(title)
                .font(RewindFont.sectionTitle)
                .foregroundStyle(RewindColor.ink)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let trailingLabel {
                Text(trailingLabel)
                    .font(RewindFont.monoSmall)
                    .foregroundStyle(RewindColor.inkMuted)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(RewindColor.surface, in: Capsule())
            }
        }
        .padding(.horizontal, RewindMetrics.cardPadding)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }
}

/// One metric card cell in the Overview 2×2 grid.
struct MetricCell: View {
    let label: String
    let value: String
    var systemImage: String? = nil
    var accent: Bool = false

    @Environment(\.bandPaint) private var paint

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent ? paint.accent : RewindColor.inkSubtle)
                        .accessibilityHidden(true)
                }
                Text(label)
                    .font(RewindFont.captionMedium)
                    .foregroundStyle(accent ? paint.accent : RewindColor.inkMuted)
                    .lineLimit(1)
            }
            Text(value)
                .font(RewindFont.metricValue)
                .monospacedDigit()
                .foregroundStyle(accent ? paint.accent : RewindColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.35), value: value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            accent ? paint.tint : RewindColor.card,
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(accent ? paint.accent.opacity(0.22) : RewindColor.rule, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

/// Single-row compact metric strip inside a card on Artist / Album / Track drill-downs.
struct MetricStrip: View {
    struct Item {
        let label: String
        let value: String
        var accent: Bool = false
    }

    let items: [Item]

    @Environment(\.bandPaint) private var paint

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Rectangle()
                        .fill(RewindColor.subtleRule)
                        .frame(width: 1)
                        .padding(.vertical, 10)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.label)
                        .font(RewindFont.caption)
                        .foregroundStyle(item.accent ? paint.accent : RewindColor.inkMuted)
                    Text(item.value)
                        .font(RewindFont.metricCompact)
                        .monospacedDigit()
                        .foregroundStyle(item.accent ? paint.accent : RewindColor.ink)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                        .animation(.snappy(duration: 0.35), value: item.value)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.label)
                .accessibilityValue(item.value)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Rewind's signature 4×4 Bayer color-dithered artwork view with continuous rounded corners.
/// Renders only the dithered layer when press-reveal is disabled and dithering is on, avoiding
/// redundant full-size bitmap compositing in scrolling lists.
struct DitheredArtworkView: View {
    let urlString: String?
    var pixelGrid: CGFloat = 56
    var cornerRadius: CGFloat = RewindMetrics.thumbnailRadius
    var showBorder: Bool = true
    var accentPlaceholder: Bool = false
    var placeholderIconOffsetY: CGFloat = 0
    var allowPressReveal: Bool = true

    private struct LoadedArtwork {
        let key: CoverRequest
        let original: UIImage
        let dithered: UIImage?
    }

    @Environment(AppContainer.self) private var container
    @Environment(\.bandPaint) private var paint
    @State private var loaded: LoadedArtwork?
    @State private var isPressed = false

    private var request: CoverRequest? {
        container.coverRequest(urlString, pixels: Int(pixelGrid))
    }

    private var artwork: (original: UIImage, dithered: UIImage?)? {
        guard let request else { return nil }
        if let loaded, loaded.key == request {
            return (loaded.original, loaded.dithered)
        }
        return container.artworkCache
            .cachedPair(for: request)
            .map { ($0.original, $0.dithered) }
    }

    var body: some View {
        let showDitherOverlay = container.bayerDitherEnabled && !(allowPressReveal && isPressed)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let artwork {
                    if !allowPressReveal, showDitherOverlay, let dithered = artwork.dithered {
                        // Single-layer fast path for scrolling row thumbnails.
                        Image(uiImage: dithered)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFill()
                            .transition(.opacity)
                    } else {
                        Image(uiImage: artwork.original)
                            .resizable()
                            .scaledToFill()
                            .transition(.opacity)
                        if let dithered = artwork.dithered {
                            Image(uiImage: dithered)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFill()
                                .opacity(showDitherOverlay ? 1.0 : 0.0)
                                .animation(.easeOut(duration: 0.2), value: showDitherOverlay)
                        }
                    }
                } else {
                    placeholderView
                        .transition(.opacity)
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
            .task(id: request) {
                await loadArtwork()
            }
    }

    private var placeholderView: some View {
        ZStack {
            if accentPlaceholder {
                paint.pop.opacity(0.85)
                DitherCheckerboardView(tint: Color.white.opacity(0.16))
            } else {
                RewindColor.surface
                DitherCheckerboardView(tint: paint.pop.opacity(0.22))
            }
            Image(systemName: "opticaldisc")
                .font(.system(size: accentPlaceholder ? 24 : 18, weight: .regular))
                .foregroundStyle(accentPlaceholder ? Color.white.opacity(0.72) : RewindColor.inkSubtle)
                .offset(y: placeholderIconOffsetY)
        }
    }

    private func loadArtwork() async {
        guard let request else {
            loaded = nil
            return
        }
        if let warm = container.artworkCache.cachedPair(for: request) {
            loaded = LoadedArtwork(key: request, original: warm.original, dithered: warm.dithered)
            return
        }
        let pair = await container.artworkCache.ditheredImage(for: request)
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.22)) {
            loaded = pair.map { LoadedArtwork(key: request, original: $0.original, dithered: $0.dithered) }
        }
    }
}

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

/// GPU-tiled 2pt checkerboard rendered from a tiny pre-baked 4×4 template image instead of
/// building thousands of `Path.addRect` calls per placeholder.
struct DitherCheckerboardView: View {
    let tint: Color

    private static let tileImage: UIImage = {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        return renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
            ctx.fill(CGRect(x: 2, y: 2, width: 2, height: 2))
        }.withRenderingMode(.alwaysTemplate)
    }()

    var body: some View {
        Image(uiImage: Self.tileImage)
            .resizable(resizingMode: .tile)
            .foregroundStyle(tint)
            .accessibilityHidden(true)
    }
}

/// Full-screen artwork lightbox. The cover snaps into focus and settles on the crisp undithered original.
struct ArtworkLightboxSheet: View {
    let urlString: String
    let title: String
    let subtitle: String?

    @Environment(\.dismiss) private var dismiss
    @State private var showDithered = false

    var body: some View {
        NavigationStack {
            ZStack {
                RewindColor.paper.ignoresSafeArea()
                VStack(spacing: 22) {
                    Spacer()
                    LargeCoverView(urlString: urlString, isDithered: showDithered, snapsIntoFocus: true)
                        .padding(.horizontal, 24)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Album artwork")

                    VStack(spacing: 4) {
                        Text(title)
                            .font(RewindFont.sectionTitle)
                            .foregroundStyle(RewindColor.ink)
                            .multilineTextAlignment(.center)
                        if let subtitle {
                            Text(subtitle)
                                .font(RewindFont.caption)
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
                    .font(RewindFont.pillLabel)
                    .accessibilityHint("Toggles the Bayer dither overlay")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(RewindFont.pillLabel)
                }
            }
        }
    }
}
