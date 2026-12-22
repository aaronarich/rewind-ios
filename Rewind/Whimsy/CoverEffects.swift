import SwiftUI
import UIKit

// MARK: - Flashlight

/// A dithered cover whose dither clears around a finger, cell by cell, and grows back behind it.
/// A port of `createFlashlight` in `resources/js/lib/covers.ts`.
@MainActor
final class Flashlight: PixelAnimation {
    /// How far the lamp reaches, as a share of the cover.
    private static let radius = 0.3
    private static let regrowSeconds = 1.1

    let size: Int
    var wake: (() -> Void)?
    private let original: [UInt32]
    private var cleared: [Double]
    private var lamp: (x: Double, y: Double)?

    init(dithered: [UInt32], size: Int) {
        self.size = size
        original = dithered
        cleared = [Double](repeating: 0, count: size * size)
    }

    /// Points the lamp at a spot on the cover, both ways from 0 to 1.
    func shine(_ u: Double, _ v: Double) {
        lamp = (u * Double(size), v * Double(size))
        wake?()
    }

    /// Takes the lamp away and lets the dither grow back.
    func dim() {
        lamp = nil
        wake?()
    }

    func draw(on canvas: inout PixelCanvas, now: CFTimeInterval, elapsed: Double) -> Bool {
        let regrown = elapsed / Self.regrowSeconds
        let reach = Double(size) * Self.radius
        var isMoving = lamp != nil

        for y in 0..<size {
            for x in 0..<size {
                let index = y * size + x
                var clear = max(0, cleared[index] - regrown)
                if let lamp {
                    // Past 1 near the middle, so the spot under the finger is wholly clear, not just mostly.
                    let light = 1.7 * (1 - hypot(Double(x) - lamp.x, Double(y) - lamp.y) / reach)
                    clear = max(clear, min(1, light))
                }
                cleared[index] = clear
                isMoving = isMoving || clear > 0
                if BayerPattern.threshold(x: x, y: y) >= clear {
                    canvas.pixels[index] = original[index]
                }
            }
        }
        return isMoving
    }
}

// MARK: - Rubble

/// The last track's cover falling to bits, and the new one being built from them.
/// A port of `Rubble` in `resources/js/components/NowPlaying.tsx`.
@MainActor
final class Rubble: PixelAnimation, Identifiable {
    // Seconds. Each pixel falls, lies in the pile, takes on its new colour there and climbs to its new place.
    private static let fall = 0.32
    private static let fallSpread = 0.4
    private static let settled = 0.8
    private static let rise = 0.4
    private static let riseSpread = 0.5
    private static let riseTotal = 0.2 + riseSpread + rise
    /// How long the pile waits for the new cover, which may still be on its way from the server.
    private static let giveUp = 5.0

    let size: Int
    var wake: (() -> Void)?
    var onDone: (() -> Void)?
    private let before: [UInt32]
    private var after: [UInt32]?
    private var isAbandoned = false
    private var clock = 0.0
    private var riseClock = 0.0
    /// Where each pixel comes to rest: a heap, tallest in the middle.
    private let rest: [(x: Int, y: Int)]

    init(from before: [UInt32], size: Int) {
        self.before = before
        self.size = size
        let width = Double(size)
        rest = (0..<size * size).map { index in
            let scatter = Int((Double.random(in: -0.5...0.5) * width * 0.32).rounded())
            let x = max(0, min(size - 1, index % size + scatter))
            let height = width * 0.3 * (1 - abs(Double(x) - width / 2) / (width * 0.62))
            return (x, size - 1 - Int(Double.random(in: 0..<1) * height))
        }
    }

    /// The new cover is ready to be built.
    func build(_ pixels: [UInt32]) {
        after = pixels
    }

    /// There is no new cover to build; clear away once the old one has come down.
    func abandon() {
        isAbandoned = true
    }

    func draw(on canvas: inout PixelCanvas, now: CFTimeInterval, elapsed: Double) -> Bool {
        clock += elapsed
        let isRising = clock >= Self.settled && after != nil
        if isRising {
            riseClock += elapsed
        }
        if riseClock > Self.riseTotal
            || (after == nil && clock >= Self.settled && (isAbandoned || clock > Self.settled + Self.giveUp))
        {
            onDone?()
            onDone = nil
            return false
        }

        let colours = isRising ? after ?? before : before
        for index in 0..<size * size {
            let x = index % size, y = index / size
            let chance = BayerPattern.threshold(x: x, y: y)
            // Lower rows let go first, so the picture comes down from the bottom.
            let height = 1 - Double(y) / Double(size)
            let risen = isRising ? (riseClock - chance * 0.2 - height * Self.riseSpread) / Self.rise : 0
            let fallen = (clock - (chance * 0.4 + height * 0.6) * Self.fallSpread) / Self.fall

            let away = risen > 0 ? pow(1 - min(1, risen), 3) : pow(min(1, max(0, fallen)), 2)
            let drawX = Int((Double(x) + Double(rest[index].x - x) * away).rounded())
            let drawY = Int((Double(y) + Double(rest[index].y - y) * away).rounded())
            canvas.pixels[drawY * size + drawX] = colours[index]
        }
        return true
    }
}

/// Lays the crumbling animation over `cover` whenever the playing track changes.
struct CrumblingCover<Cover: View>: View {
    let track: NowPlayingTrack
    var cornerRadius: CGFloat = RewindMetrics.tileRadius
    let request: (String?) -> CoverRequest?
    @ViewBuilder let cover: () -> Cover

    @Environment(AppContainer.self) private var container
    @State private var rubble: Rubble?

    private struct Shown: Equatable {
        let track: String
        let artworkURL: String?
    }

    /// Players go quiet for a moment between songs, and the panel goes away with them. A cover that left this
    /// recently still counts as the one before.
    private static var memorySeconds: Double { 60 }

    private var shown: Shown {
        Shown(track: "\(track.artistName)|\(track.trackName)", artworkURL: track.artworkURL)
    }

    var body: some View {
        cover()
            .overlay {
                if let rubble {
                    PixelSurface(animation: rubble, grid: .square(rubble.size))
                        .background(RewindColor.surface)
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(RewindColor.rule, lineWidth: 1)
                        )
                        .id(rubble.id)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: shown, initial: true) { old, new in
                if old != new {
                    crumble(from: old.track, old.artworkURL, to: new)
                } else if let last = LastCover.current,
                          Date.now.timeIntervalSince(last.leftAt) < Self.memorySeconds
                {
                    crumble(from: last.track, last.artworkURL, to: new)
                }
                remember()
            }
            .onDisappear(perform: remember)
    }

    private func remember() {
        LastCover.current = LastCover(track: shown.track, artworkURL: shown.artworkURL, leftAt: .now)
    }

    private func crumble(from oldTrack: String, _ oldURL: String?, to new: Shown) {
        guard oldTrack != new.track,
              container.whimsy.isPlayful,
              container.bayerDitherEnabled,
              let old = request(oldURL),
              let picture = container.artworkCache.cachedPair(for: old)?.dithered,
              let before = PixelBitmap.pixels(of: picture, size: old.pixels)
        else { return }

        let next = Rubble(from: before, size: old.pixels)
        next.onDone = { [weak next] in
            if rubble === next {
                rubble = nil
            }
        }
        rubble = next
        Task {
            guard let wanted = request(new.artworkURL),
                  let dithered = await container.artworkCache.ditheredImage(for: wanted)?.dithered,
                  let pixels = PixelBitmap.pixels(of: dithered, size: wanted.pixels)
            else {
                next.abandon()
                return
            }
            next.build(pixels)
        }
    }
}

@MainActor
private struct LastCover {
    static var current: LastCover?

    let track: String
    let artworkURL: String?
    let leftAt: Date
}

// MARK: - Large covers

/// A cover shown large: the Now Playing sheet and the lightbox.
///
/// While dithered, holding a finger on it is a flashlight that clears only the dither around it. With
/// `snapsIntoFocus` it opens on the dither already on hand and steps up through coarser grids until the
/// original has arrived. Under Reduce Motion it opens plainly and holding reveals the whole original instead.
struct LargeCoverView: View {
    let urlString: String?
    let isDithered: Bool
    var snapsIntoFocus = false

    /// Resolutions a cover snaps through as it comes into focus, and how long it holds each one.
    private static let focusSteps = [8, 16, 32, 64]
    private static let focusStepSeconds = 0.085
    /// Added to the first step, which would otherwise be over before the sheet has finished sliding up.
    private static let focusLeadSeconds = 0.3

    @Environment(AppContainer.self) private var container
    @State private var original: UIImage?
    @State private var flashlight: Flashlight?
    @State private var focus: UIImage?
    @State private var isFocusing = false
    @State private var isHeld = false
    @State private var hasFailed = false

    var body: some View {
        let hidesDither = !isDithered || (isHeld && !container.whimsy.isPlayful)
        GeometryReader { geometry in
            ZStack {
                RewindColor.surface
                if let original {
                    Image(uiImage: original)
                        .resizable()
                        .scaledToFill()
                }
                if let flashlight {
                    PixelSurface(animation: flashlight, grid: .square(flashlight.size))
                        .opacity(hidesDither ? 0 : 1)
                        .animation(.easeOut(duration: 0.2), value: hidesDither)
                }
                if let focus, isFocusing || original == nil {
                    Image(uiImage: focus)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else if original == nil {
                    if hasFailed {
                        Image(systemName: "opticaldisc")
                            .font(.system(size: 44, weight: .light))
                            .foregroundStyle(RewindColor.inkSubtle)
                    } else {
                        DitherLoader(size: 44)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .overlay(alignment: .top) {
                if focus != nil, original == nil, !hasFailed {
                    DitherSweepBar()
                }
            }
            .contentShape(Rectangle())
            .gesture(HoldGesture { point in
                isHeld = true
                if container.whimsy.isPlayful {
                    flashlight?.shine(point.x / geometry.size.width, point.y / geometry.size.height)
                }
            } onEnd: {
                isHeld = false
                flashlight?.dim()
            })
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(RewindColor.rule, lineWidth: 1)
        )
        .task(id: "\(container.whimsy.palette.rawValue)|\(urlString ?? "")") {
            await load()
        }
    }

    private func load() async {
        original = nil
        flashlight = nil
        focus = nil
        hasFailed = false
        guard let request = container.coverRequest(urlString, pixels: 112, isLarge: true) else {
            hasFailed = true
            return
        }

        if snapsIntoFocus, let urlString, let preview = container.largestCachedDither(of: urlString) {
            focus = preview
            isFocusing = container.whimsy.isPlayful
        }
        async let focusing: Void = snapIntoFocus()
        let pair = await container.artworkCache.ditheredImage(for: request)
        if !Task.isCancelled {
            original = pair?.original
            flashlight = pair?.dithered
                .flatMap { PixelBitmap.pixels(of: $0, size: request.pixels) }
                .map { Flashlight(dithered: $0, size: request.pixels) }
            hasFailed = pair == nil
        }
        await focusing
    }

    /// Pulled into focus from the dither already on hand, so it starts before the original has arrived.
    private func snapIntoFocus() async {
        guard isFocusing, let preview = focus else { return }
        let width = preview.cgImage?.width ?? 0
        for pixels in Self.focusSteps where pixels < width {
            focus = BayerDitherRenderer.dither(preview, pixels: pixels, palette: container.whimsy.palette)
            let lead = pixels == Self.focusSteps[0] ? Self.focusLeadSeconds : 0
            try? await Task.sleep(for: .seconds(lead + Self.focusStepSeconds))
            guard !Task.isCancelled else { return }
        }
        focus = preview
        try? await Task.sleep(for: .seconds(Self.focusStepSeconds))
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            isFocusing = false
        }
    }
}

/// A finger held in place and then moved. A quick swipe still scrolls, because this only begins once the finger
/// has rested for a moment, and once it has begun nothing underneath scrolls or dismisses.
struct HoldGesture: UIGestureRecognizerRepresentable {
    var minimumDuration = 0.12
    /// The finger's place in the view, now and every time it moves.
    let onHold: (CGPoint) -> Void
    let onEnd: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = minimumDuration
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onHold(context.converter.localLocation)
        case .ended, .cancelled, .failed: onEnd()
        default: break
        }
    }
}
