import SwiftUI

/// The 4×4 ordered-dither threshold matrix that drives Rewind's artwork renderer, reused here so
/// loading states are drawn with the same pixels as the covers they stand in for.
enum BayerPattern {
    static let matrix: [Int] = [
         0,  8,  2, 10,
        12,  4, 14,  6,
         3, 11,  1,  9,
        15,  7, 13,  5,
    ]

    /// Normalised threshold (0…1) for a pixel coordinate, tiling every 4 pixels.
    static func threshold(x: Int, y: Int) -> Double {
        (Double(matrix[(y & 3) * 4 + (x & 3)]) + 0.5) / 16.0
    }
}

/// Rewind's loading mark: a 4×4 block of pixels that switches on in Bayer threshold order
/// and then drains in the same order — a dither ramp from 0% to 100% and back.
struct DitherLoader: View {
    var size: CGFloat = 32
    /// Defaults to the band's accent.
    var tint: Color? = nil

    @Environment(\.bandPaint) private var paint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tint = tint ?? paint.accent
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: reduceMotion)) { context in
            Canvas { graphics, canvasSize in
                let cell = canvasSize.width / 4
                let gap = max(1, (cell * 0.14).rounded())
                // 0→1 fills the block, 1→2 drains it. Reduce Motion holds a static 50% dither.
                let phase = reduceMotion
                    ? 0.5
                    : (context.date.timeIntervalSinceReferenceDate / 0.85).truncatingRemainder(dividingBy: 2)

                var lit = Path()
                var dim = Path()
                for index in 0..<16 {
                    let threshold = (Double(BayerPattern.matrix[index]) + 0.5) / 16.0
                    let isLit = phase <= 1 ? threshold < phase : threshold >= phase - 1
                    let rect = CGRect(
                        x: CGFloat(index % 4) * cell + gap / 2,
                        y: CGFloat(index / 4) * cell + gap / 2,
                        width: cell - gap,
                        height: cell - gap
                    )
                    if isLit { lit.addRect(rect) } else { dim.addRect(rect) }
                }
                graphics.fill(dim, with: .color(tint.opacity(0.14)))
                graphics.fill(lit, with: .color(tint))
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Loading")
    }
}

/// Indeterminate refresh strip: a blue comet whose soft tail is rendered as an ordered-dither
/// gradient, sweeping left to right. Shown under the navigation bar while a screen refreshes.
struct DitherSweepBar: View {
    var pixel: CGFloat = 2
    var tint: Color = RewindColor.brand

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
            Canvas { graphics, canvasSize in
                let columns = Int((canvasSize.width / pixel).rounded(.up))
                guard columns > 0 else { return }
                let progress = reduceMotion
                    ? 0.5
                    : (context.date.timeIntervalSinceReferenceDate / 1.3).truncatingRemainder(dividingBy: 1)
                // Overscan so the comet fully enters and leaves the strip.
                let head = progress * 1.7 - 0.2

                var path = Path()
                for x in 0..<columns {
                    let position = Double(x) / Double(columns)
                    let behind = head - position
                    let intensity = reduceMotion
                        ? 0.5
                        : (behind >= 0 ? 1 - behind / 0.5 : 1 + behind / 0.06)
                    guard intensity > 0 else { continue }
                    for y in 0..<4 where BayerPattern.threshold(x: x, y: y) < intensity {
                        path.addRect(CGRect(
                            x: CGFloat(x) * pixel,
                            y: CGFloat(y) * pixel,
                            width: pixel,
                            height: pixel
                        ))
                    }
                }
                graphics.fill(path, with: .color(tint))
            }
        }
        .frame(height: pixel * 4)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Full-width first-load state: the dither mark over an uppercase mono caption.
struct LoadingBand: View {
    var label: String = "Loading"

    var body: some View {
        VStack(spacing: 14) {
            DitherLoader(size: 36)
            Text(label.uppercased())
                .font(RewindFont.monoLabel)
                .tracking(0.6)
                .foregroundStyle(RewindColor.inkMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 72)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// Consistent empty state for bands and whole screens.
struct EmptyBand: View {
    let title: String
    var message: String? = nil
    var systemImage: String? = nil

    @Environment(\.bandPaint) private var paint

    var body: some View {
        VStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(paint.accent)
                    .padding(.bottom, 4)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(RewindFont.sectionTitle)
                .foregroundStyle(RewindColor.ink)
            if let message {
                Text(message)
                    .font(RewindFont.caption)
                    .foregroundStyle(RewindColor.inkMuted)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.vertical, 40)
    }
}

extension View {
    /// Pins a `DitherSweepBar` to the top of a scrolling screen while `isActive` is true,
    /// replacing the small spinner that used to sit in the toolbar.
    func refreshIndicator(isActive: Bool) -> some View {
        overlay(alignment: .top) {
            if isActive {
                DitherSweepBar()
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: isActive)
    }
}
