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
    var tint: Color? = nil

    @Environment(\.bandPaint) private var paint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tint = tint ?? paint.accent
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: reduceMotion)) { context in
            Canvas { graphics, canvasSize in
                let cell = canvasSize.width / 4
                let gap = max(1, (cell * 0.14).rounded())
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

/// Indeterminate refresh strip: a dithered comet sweeping left to right.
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

/// Full-width first-load state: the dither mark over a friendly caption.
struct LoadingBand: View {
    var label: String = "Loading"

    var body: some View {
        VStack(spacing: 14) {
            DitherLoader(size: 36)
            Text(label)
                .font(RewindFont.captionMedium)
                .foregroundStyle(RewindColor.inkMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// Consistent, friendly empty state inside a card or screen.
struct EmptyBand: View {
    let title: String
    var message: String? = nil
    var systemImage: String? = nil

    @Environment(\.bandPaint) private var paint

    var body: some View {
        VStack(spacing: 10) {
            if let systemImage {
                ZStack {
                    Circle()
                        .fill(paint.soft)
                        .frame(width: 56, height: 56)
                    Image(systemName: systemImage)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(paint.accent)
                }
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
        .padding(.horizontal, 28)
        .padding(.vertical, 36)
    }
}

/// Subtle, whimsical archive sync status card shown while automatic background sync
/// is incrementally pulling the rest of your Rewind web database.
struct ArchiveSyncBanner: View {
    let status: SyncStatus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let total = status.totalRemoteCount,
           total > 0,
           !status.isFullySynced,
           (status.isBackfilling || status.syncedCount < total)
        {
            let fraction = status.progress ?? 0
            HStack(spacing: 12) {
                if status.isBackfilling && status.backfillPausedUntil == nil {
                    DitherLoader(size: 20, tint: BandPaint.lead.accent)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(BandPaint.lead.accent)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(headlineText)
                            .font(RewindFont.captionMedium)
                            .foregroundStyle(RewindColor.ink)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(status.syncedCount.formatted()) / \(total.formatted())")
                            .font(RewindFont.monoSmallBold)
                            .monospacedDigit()
                            .foregroundStyle(BandPaint.lead.accent)
                            .contentTransition(.numericText())
                    }

                    Capsule()
                        .fill(BandPaint.lead.soft)
                        .frame(height: 5)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in
                                Capsule()
                                    .fill(BandPaint.lead.pop)
                                    .frame(width: max(5, proxy.size.width * fraction))
                                    .animation(
                                        reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85),
                                        value: fraction
                                    )
                            }
                        }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RewindColor.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(RewindColor.rule, lineWidth: 1)
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(headlineText), \(status.syncedCount) of \(total) scrobbles synced")
        }
    }

    private var headlineText: String {
        if let paused = status.backfillPausedUntil, paused > .now {
            return "Pacing archive sync…"
        }
        return status.isBackfilling ? "Syncing full archive" : "Archive sync ready"
    }
}

extension View {
    /// Pins a `DitherSweepBar` to the top of a screen while background report refreshes are active.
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
