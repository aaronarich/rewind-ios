import SwiftUI

extension NowPlayingTrack {
    /// How far into the track playback is, or nil when the player hasn't said.
    func elapsedMs(at now: Date) -> Int64? {
        guard let durationMs, durationMs > 0 else { return nil }
        let elapsed: Int64
        if !isPaused, let startedAt {
            elapsed = Int64(now.timeIntervalSince(startedAt) * 1000)
        } else if let progressMs {
            elapsed = progressMs
        } else {
            return nil
        }
        return min(durationMs, max(0, elapsed))
    }
}

/// How far the track has got: a dithered bar with a small cassette walking along the end of it.
/// A port of `Playhead` in `resources/js/components/NowPlaying.tsx`.
///
/// Under Reduce Motion, or when the player hasn't said where it is, this is just the track's length.
struct PlayheadView: View {
    let track: NowPlayingTrack
    /// Whether tapping makes the cassette hop. Leave off inside a button.
    var hops = false

    @Environment(AppContainer.self) private var container
    @Environment(\.bandPaint) private var paint
    @State private var hoppedAt = Date.distantPast
    @State private var isHopping = false

    private static let cell: CGFloat = 3
    private static let barRows = 4
    /// Rows above the bar: the walker's seven and room for it to hop.
    private static let headroom = 11
    private static let hopSeconds = 0.42

    var body: some View {
        if let durationMs = track.durationMs, durationMs > 0 {
            if container.whimsy.isPlayful, track.elapsedMs(at: .now) != nil {
                walking(durationMs)
            } else {
                HStack {
                    Text("TRACK LENGTH")
                        .foregroundStyle(RewindColor.inkMuted)
                    Spacer()
                    Text(RewindFormat.durationMs(durationMs))
                        .monospacedDigit()
                        .foregroundStyle(RewindColor.ink)
                }
                .font(RewindFont.monoSmall)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func walking(_ durationMs: Int64) -> some View {
        // Twelve frames a second suits a creature eleven pixels wide.
        // Pause when playback is paused AND no hop animation is currently in flight.
        TimelineView(.animation(minimumInterval: 0.08, paused: track.isPaused && !isHopping)) { context in
            let elapsed = track.elapsedMs(at: context.date) ?? 0
            VStack(spacing: 6) {
                Canvas { graphics, size in
                    graphics.fill(
                        picture(width: size.width, progress: Double(elapsed) / Double(durationMs), at: context.date),
                        with: .color(paint.pop)
                    )
                }
                .frame(height: CGFloat(Self.headroom + Self.barRows) * Self.cell)
                .contentShape(Rectangle())
                .onTapGesture {
                    hoppedAt = .now
                    isHopping = true
                    Task {
                        try? await Task.sleep(for: .seconds(Self.hopSeconds + 0.08))
                        if Date.now.timeIntervalSince(hoppedAt) >= Self.hopSeconds {
                            isHopping = false
                        }
                    }
                }
                .allowsHitTesting(hops)

                HStack {
                    Text(elapsed < 1000 ? "0:00" : RewindFormat.durationMs(elapsed))
                        .foregroundStyle(RewindColor.inkMuted)
                    Spacer()
                    Text(RewindFormat.durationMs(durationMs))
                        .foregroundStyle(RewindColor.ink)
                }
                .font(RewindFont.monoSmall)
                .monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Track length")
        .accessibilityValue(RewindFormat.durationMs(durationMs))
    }

    private func picture(width: CGFloat, progress: Double, at now: Date) -> Path {
        let columns = Int(width / Self.cell)
        guard columns > CassetteSprite.width else { return Path() }
        let head = Int((progress * Double(columns)).rounded())
        var path = Path()
        func light(_ x: Int, _ y: Int) {
            path.addRect(CGRect(
                x: CGFloat(x) * Self.cell, y: CGFloat(y) * Self.cell, width: Self.cell, height: Self.cell
            ))
        }

        for y in 0..<Self.barRows {
            for x in 0..<columns {
                // Solid behind, thinning out over the last stretch, and a sparse path still to walk.
                let strength = x < head ? min(1, 0.45 + Double(head - x) / 28) : 0.13
                if BayerPattern.threshold(x: x, y: y) < strength {
                    light(x, Self.headroom + y)
                }
            }
        }

        let air = now.timeIntervalSince(hoppedAt) / Self.hopSeconds
        let hop = air >= 0 && air < 1 ? Int((sin(air * .pi) * 4).rounded()) : 0
        let sprite = CassetteSprite.rows(
            at: now.timeIntervalSinceReferenceDate,
            // Paused, or with nowhere left to go, it stands still and waits.
            isWalking: !track.isPaused && progress < 1 && hop == 0
        )
        let left = max(0, min(columns - CassetteSprite.width, head - CassetteSprite.width / 2))
        for (y, row) in sprite.enumerated() {
            for (x, cell) in row.enumerated() where cell == "#" {
                light(left + x, Self.headroom - sprite.count - hop + y)
            }
        }
        return path
    }
}

/// A cassette on legs. Its eyes are the reels.
enum CassetteSprite {
    static let width = 11
    private static let body = [".#########.", "##...#...##", "##.#.#.#.##", "##...#...##", ".#########."]
    private static let blink = [".#########.", "##...#...##", "##...#...##", "##.#.#.#.##", ".#########."]
    private static let strides = [["..#.....#..", ".##....##.."], ["...#...#...", "...##..##.."]]

    static func rows(at seconds: Double, isWalking: Bool) -> [String] {
        let isBlinking = seconds.truncatingRemainder(dividingBy: 4.1) < 0.17
        let stride = isWalking ? Int(seconds / 0.26) % 2 : 0
        return (isBlinking ? blink : body) + strides[stride]
    }
}
