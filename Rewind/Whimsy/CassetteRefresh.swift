import SwiftUI

/// Pure, testable geometry and animation model for Rewind's spilled-tape cassette,
/// faithfully ported from the web app's 404 `LooseTape.tsx`.
enum CassetteTapeModel {
    static let gridWidth = 96
    static let gridHeight = 86

    static let shellLeft = 18
    static let shellTop = 5
    static let shellWidth = 60
    static let shellHeight = 36

    static let reelCenters = [shellLeft + 17, shellLeft + 43]
    static let reelY = shellTop + 21

    struct Cell: Equatable, Sendable {
        let x: Int
        let y: Int
    }

    /// Every pixel cell the loose magnetic tape ribbon covers, ordered from the cassette slot
    /// down to the loose pile on the floor (exact curve from `LooseTape.tsx`).
    static let tapeCells: [Cell] = {
        var cells: [Cell] = []
        let samples = 2_400
        cells.reserveCapacity(600)
        for index in 0...samples {
            let along = Double(index) / Double(samples)
            let x = 48.0 + sin(along * 15.0) * 40.0 * min(1.0, along * 3.0 + 0.15) + sin(along * 52.0) * 5.0
            let y = Double(shellTop + shellHeight) + along * 38.0 + sin(along * 34.0) * 5.0 * min(1.0, along * 6.0)
            let cell = Cell(x: Int(x.rounded()), y: min(gridHeight - 2, Int(y.rounded())))
            if cells.last != cell {
                cells.append(cell)
            }
        }
        return cells
    }()

    /// 3×5 pixel glyphs matching `LooseTape.tsx` plus refresh captions (`REW`, `SIDE A`).
    static let glyphs: [Character: [String]] = [
        "0": ["###", "#.#", "#.#", "#.#", "###"],
        "4": ["#.#", "#.#", "###", "..#", "..#"],
        "A": ["###", "#.#", "###", "#.#", "#.#"],
        "D": ["##.", "#.#", "#.#", "#.#", "##."],
        "E": ["###", "#..", "##.", "#..", "###"],
        "I": ["###", ".#.", ".#.", ".#.", "###"],
        "R": ["##.", "#.#", "##.", "#.#", "#.#"],
        "S": ["###", "#..", "###", "..#", "###"],
        "W": ["#.#", "#.#", "#.#", "###", "#.#"],
        " ": ["...", "...", "...", "...", "..."],
    ]

    /// Number of loose ribbon cells visible for a given wound progress (`0` = all spilled, `1` = all wound in).
    static func looseCellCount(wound: Double) -> Int {
        let clamped = min(1.0, max(0.0, wound))
        return Int((Double(tapeCells.count) * (1.0 - clamped)).rounded())
    }

    /// Left reel fills up with tape as the spilled ribbon winds back into the shell.
    static func reelPackRadius(reelIndex: Int, wound: Double) -> Double {
        let clamped = min(1.0, max(0.0, wound))
        return reelIndex == 0 ? 3.5 + clamped * 3.0 : 4.5
    }

    /// Label printed on the cassette strip: `"REW"` while spilled/winding, `"SIDE A"` once wound in.
    static func label(wound: Double) -> String {
        wound >= 0.995 ? "SIDE A" : "REW"
    }

    /// Celebratory hop curve (`--animate-tape-hop` from `app.css`), parameterized by progress `0...1`.
    static func hopTransform(progress: Double) -> (yOffset: CGFloat, rotationDegrees: Double) {
        let p = min(1.0, max(0.0, progress))
        if p < 0.30 {
            let t = sin((p / 0.30) * .pi * 0.5)
            return (-14.0 * t, -3.5 * t)
        } else if p < 0.60 {
            let t = (p - 0.30) / 0.30
            let ease = 1.0 - t * t
            return (-14.0 * ease, -3.5 * ease)
        } else if p < 0.80 {
            let t = sin(((p - 0.60) / 0.20) * .pi)
            return (-5.0 * t, 1.2 * t)
        } else {
            return (0, 0)
        }
    }
}

/// Crisp pixel-art cassette drawing with spilled tape, spinning reels, trembling ribbon while winding,
/// and thickening left tape pack.
struct CassetteTapeArtwork: View {
    /// `0` = tape fully spilled out; `1` = tape completely wound back in.
    let wound: Double
    /// Reel rotation angle in radians.
    let angle: Double
    /// Whether the loose ribbon should actively tremble as it's being pulled in.
    let isWinding: Bool
    /// Clock time (seconds) driving the subtle tape tremble.
    let clock: Double
    /// Shell fill tint (defaults to brand blue or band pop).
    var shellColor: Color = RewindColor.brand
    /// Logical pixel size in points (`1.25pt` → `120 × 107.5pt`).
    var pixelSize: CGFloat = 1.25

    var body: some View {
        let w = CGFloat(CassetteTapeModel.gridWidth) * pixelSize
        let h = CGFloat(CassetteTapeModel.gridHeight) * pixelSize

        Canvas { graphics, _ in
            let ink = RewindColor.ink
            let paper = RewindColor.card
            let px = pixelSize

            var inkPath = Path()
            var shellPath = Path()
            var paperPath = Path()

            @inline(__always)
            func rect(_ x: Int, _ y: Int, _ width: Int = 1, _ height: Int = 1) -> CGRect {
                CGRect(
                    x: CGFloat(x) * px,
                    y: CGFloat(y) * px,
                    width: CGFloat(width) * px,
                    height: CGFloat(height) * px
                )
            }

            // 1. Loose spilled magnetic tape ribbon below the cassette.
            let looseCount = CassetteTapeModel.looseCellCount(wound: wound)
            let nowMs = clock * 1_000.0
            for index in 0..<looseCount {
                let cell = CassetteTapeModel.tapeCells[index]
                let jitter = isWinding ? Int(sin(nowMs / 45.0 + Double(index) / 9.0).rounded()) : 0
                inkPath.addRect(rect(cell.x + jitter, cell.y))
            }

            // 2. Cassette shell outline, body, label strip, reel window, and bottom capstan slot.
            let sl = CassetteTapeModel.shellLeft
            let st = CassetteTapeModel.shellTop
            let sw = CassetteTapeModel.shellWidth
            let sh = CassetteTapeModel.shellHeight
            let ry = CassetteTapeModel.reelY

            inkPath.addRect(rect(sl, st, sw, sh))
            shellPath.addRect(rect(sl + 1, st + 1, sw - 2, sh - 2))
            paperPath.addRect(rect(sl + 5, st + 4, sw - 10, 7))
            paperPath.addRect(rect(sl + 6, ry - 7, sw - 12, 14))
            inkPath.addRect(rect(sl + 14, st + sh - 4, sw - 28, 3))

            // Corner screw dots for tactile cassette realism.
            paperPath.addRect(rect(sl + 2, st + 2))
            paperPath.addRect(rect(sl + sw - 3, st + 2))
            paperPath.addRect(rect(sl + 2, st + sh - 3))
            paperPath.addRect(rect(sl + sw - 3, st + sh - 3))

            graphics.fill(inkPath, with: .color(ink))
            graphics.fill(shellPath, with: .color(shellColor))
            graphics.fill(paperPath, with: .color(paper))

            // 3. Foreground details drawn over paper (label glyphs + spinning spoked reels).
            var detailPath = Path()

            let label = CassetteTapeModel.label(wound: wound)
            for (place, ch) in label.enumerated() {
                guard let rows = CassetteTapeModel.glyphs[ch] else { continue }
                for (rowIdx, row) in rows.enumerated() {
                    for (colIdx, pixel) in row.enumerated() where pixel == "#" {
                        detailPath.addRect(rect(sl + 8 + place * 4 + colIdx, st + 5 + rowIdx))
                    }
                }
            }

            // Bottom capstan slot redrawn cleanly over shell.
            detailPath.addRect(rect(sl + 14, st + sh - 4, sw - 28, 3))

            for (reelIdx, center) in CassetteTapeModel.reelCenters.enumerated() {
                let pack = CassetteTapeModel.reelPackRadius(reelIndex: reelIdx, wound: wound)
                for y in -7..<7 {
                    for x in -8...8 {
                        let dy = Double(y) + 0.5
                        let dx = Double(x)
                        let away = hypot(dx, dy)
                        guard away <= pack else { continue }
                        let spoke = abs(sin((atan2(dy, dx) + angle) * 1.5)) < 0.42
                        if away > 3.0 || (away > 1.0 && spoke) {
                            detailPath.addRect(rect(center + x, ry + y))
                        }
                    }
                }
            }

            graphics.fill(detailPath, with: .color(ink))
        }
        .frame(width: w, height: h)
        .accessibilityHidden(true)
    }
}

/// Interactive pull-to-refresh scroll container:
/// - Pulling down reveals the cassette and spills its magnetic tape further out 1:1 with your drag,
///   while the reels spin backward with tactile haptics at the release threshold.
/// - Releasing holds the cassette open and actively winds the trembling tape back into the shell
///   as the async refresh runs (protected from scroll-bounce cancellation!).
/// - Finishing flips the label to `SIDE A` and plays the joyful tape hop before gliding shut.
struct CassetteRefreshScrollView<Content: View>: View {
    let onRefresh: @MainActor () async -> Void
    var showsIndicators: Bool = true
    var accentColor: Color = RewindColor.brand
    @ViewBuilder let content: () -> Content

    private enum Phase: Equatable {
        case idle
        case pulling
        case winding
        case completing
    }

    private var triggerDistance: CGFloat { 86 }
    private var expandedHeight: CGFloat { 128 }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppContainer.self) private var container

    @State private var phase: Phase = .idle
    @State private var pullDistance: CGFloat = 0
    @State private var isArmed: Bool = false
    @State private var isInteracting: Bool = false
    @State private var refreshStartedAt: Date = .distantPast
    @State private var completedAt: Date = .distantPast
    @State private var finishStartWound: Double = 0.0
    @State private var refreshFinished: Bool = false
    @State private var hapticArmCount: Int = 0
    @State private var hapticDoneCount: Int = 0
    @State private var headerFrame: CGRect = .zero

    private var pullProgress: Double {
        min(1.0, max(0.0, Double(pullDistance / triggerDistance)))
    }

    private var heldSpacerHeight: CGFloat {
        switch phase {
        case .winding, .completing: expandedHeight
        case .idle, .pulling: 0
        }
    }

    private var isHeaderVisible: Bool {
        phase != .idle || pullDistance > 4
    }

    var body: some View {
        ScrollView(showsIndicators: showsIndicators) {
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: heldSpacerHeight)
                content()
            }
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
        } action: { _, newPull in
            handlePullChanged(newPull)
        }
        .onScrollPhaseChange { _, newPhase in
            let nowInteracting = (newPhase == .interacting)
            if isInteracting && !nowInteracting && isArmed && phase == .pulling {
                beginWindingRefresh()
            }
            isInteracting = nowInteracting
            if !nowInteracting && phase == .pulling && !isArmed {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    phase = .idle
                }
            }
        }
        .overlay(alignment: .top) {
            if isHeaderVisible {
                headerOverlay
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { headerFrame = $0 }
            }
        }
        .sensoryFeedback(.impact(flexibility: .solid, intensity: 0.7), trigger: hapticArmCount)
        .sensoryFeedback(.success, trigger: hapticDoneCount)
    }

    @ViewBuilder
    private var headerOverlay: some View {
        let visibleHeight = max(pullDistance, heldSpacerHeight)
        let activeTimeline = (phase == .winding || phase == .completing) && !reduceMotion

        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !activeTimeline)) { context in
            let state = visualState(at: context.date)
            VStack(spacing: 4) {
                CassetteTapeArtwork(
                    wound: state.wound,
                    angle: state.angle,
                    isWinding: phase == .winding && !reduceMotion,
                    clock: context.date.timeIntervalSinceReferenceDate,
                    shellColor: accentColor,
                    pixelSize: 1.1
                )
                .offset(y: state.hopY)
                .rotationEffect(.degrees(state.hopRotation))
                .scaleEffect(phase == .pulling ? 0.82 + 0.18 * pullProgress : 1.0)

                Text(statusCaption)
                    .font(RewindFont.monoMicroBold)
                    .tracking(0.6)
                    .foregroundStyle(isArmed || phase == .completing ? accentColor : RewindColor.inkMuted)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity)
            .frame(height: max(visibleHeight, 0), alignment: .center)
            .opacity(phase == .pulling ? min(1.0, pullProgress * 1.45) : 1.0)
            .clipped()
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(statusCaption)
        }
    }

    private var statusCaption: String {
        switch phase {
        case .idle:
            ""
        case .pulling:
            isArmed ? "RELEASE TO WIND" : "PULL TO REWIND"
        case .winding:
            "WINDING TAPE…"
        case .completing:
            "ALL WOUND UP"
        }
    }

    private func visualState(at now: Date) -> (wound: Double, angle: Double, hopY: CGFloat, hopRotation: Double) {
        switch phase {
        case .idle:
            return (1.0, 0, 0, 0)
        case .pulling:
            // Pulling down literally spills the tape out: 0 pull -> mostly tucked, full pull -> fully spilled!
            let wound = reduceMotion ? 0.5 : max(0.0, 1.0 - pullProgress)
            let angle = reduceMotion ? 0.0 : -pullProgress * 4.2
            return (wound, angle, 0, 0)
        case .winding:
            if reduceMotion {
                return (0.5, 0, 0, 0)
            }
            let elapsed = max(0, now.timeIntervalSince(refreshStartedAt))
            if refreshFinished {
                let zipElapsed = max(0, now.timeIntervalSince(completedAt))
                let zipProgress = min(1.0, zipElapsed / 0.24)
                let eased = 1.0 - pow(1.0 - zipProgress, 3)
                let wound = finishStartWound + (1.0 - finishStartWound) * eased
                return (wound, elapsed * 10.5, 0, 0)
            } else {
                // Smooth asymptotic wind up to 0.86 while network work runs, so it never freezes awkwardly.
                let wound = 0.86 * (1.0 - exp(-elapsed / 1.15))
                return (wound, elapsed * 9.5, 0, 0)
            }
        case .completing:
            if reduceMotion {
                return (1.0, 0, 0, 0)
            }
            let hopElapsed = max(0, now.timeIntervalSince(completedAt))
            let hop = CassetteTapeModel.hopTransform(progress: hopElapsed / 0.44)
            return (1.0, 0, hop.yOffset, hop.rotationDegrees)
        }
    }

    private func handlePullChanged(_ newPull: CGFloat) {
        pullDistance = newPull
        guard phase == .idle || phase == .pulling else { return }

        if newPull > 4 {
            if phase == .idle {
                phase = .pulling
            }
            let crossed = newPull >= triggerDistance
            if crossed != isArmed {
                isArmed = crossed
                if crossed {
                    hapticArmCount += 1
                }
            }
        } else if phase == .pulling && !isInteracting {
            isArmed = false
            phase = .idle
        }
    }

    private func beginWindingRefresh() {
        isArmed = false
        refreshFinished = false
        refreshStartedAt = .now
        withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
            phase = .winding
        }

        // Independent task so scroll-view bounce can never cancel an in-flight refresh.
        Task { @MainActor in
            let work = Task { @MainActor in
                await onRefresh()
            }
            // Give the winding tape a brief minimum beat so cached/fast refreshes still feel rewarding.
            let minBeat: Duration = reduceMotion ? .milliseconds(220) : .milliseconds(620)
            async let beat: Void = { try? await Task.sleep(for: minBeat) }()
            await work.value
            await beat

            let elapsed = max(0, Date.now.timeIntervalSince(refreshStartedAt))
            finishStartWound = reduceMotion ? 1.0 : 0.86 * (1.0 - exp(-elapsed / 1.15))
            completedAt = .now
            refreshFinished = true

            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(250))
            }

            completedAt = .now
            phase = .completing
            hapticDoneCount += 1
            if container.whimsy.isPlayful, !headerFrame.isEmpty {
                let puffFrame = CGRect(
                    x: headerFrame.midX - 54,
                    y: headerFrame.midY - 6,
                    width: 108,
                    height: 16
                )
                container.whimsy.field.puff(under: puffFrame, paint: .lead)
            }

            let hopHold: Duration = reduceMotion ? .milliseconds(260) : .milliseconds(460)
            try? await Task.sleep(for: hopHold)

            withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                phase = .idle
                refreshFinished = false
            }
        }
    }
}
