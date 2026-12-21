import SwiftUI
import UIKit

/// One see-through canvas over the whole app that every loose pixel is drawn on: scrobble puffs, confetti, tape
/// noise and the flood that changes the theme. A port of `resources/js/lib/pixelField.ts`.
///
/// Its cells never move. Things pass over them and they switch on and off in Bayer order, which is what makes it
/// read as dither and not as particles. Nothing runs while nothing is alight.
@MainActor
final class PixelField: PixelAnimation {
    static let cell: CGFloat = 4
    /// Each way: once to cover the screen and once to drain.
    static let floodSeconds = 0.42

    /// What a loose pixel is drawn in, resolved every frame so it follows the theme.
    enum Ink: Equatable {
        case paint(BandPaint)
        case ink
        case paper

        func hex(dark: Bool) -> UInt32 {
            switch self {
            case .paint(let paint): paint.popHex(dark: dark)
            case .ink: RewindColor.inkHex(dark: dark)
            case .paper: RewindColor.paperHex(dark: dark)
            }
        }
    }

    struct Particle {
        var x, y, vx, vy: Double
        var gravity: Double
        /// Seconds; starts below zero for a particle that is still waiting its turn.
        var age: Double
        var life: Double
        var size: Int
        var ink: Ink
    }

    private struct Flood {
        let x, y: Double
        let colour: UInt32
        var isRising = true
        /// When the current phase began; nil until its first frame.
        var since: CFTimeInterval?
        /// Changes the screen while it is hidden.
        let whenCovered: () -> Void
    }

    var wake: (() -> Void)?
    private(set) var particles: [Particle] = []
    private var flood: Flood?
    private var isTracking = false
    private var trackingSince: CFTimeInterval?
    private var confettiIsDue = false

    // MARK: - Setting things off

    /// Kicks up a little dust, in the band's paint, along the bottom edge of something that has just landed.
    func puff(under frame: CGRect, paint: BandPaint) {
        guard let wake else { return }
        for _ in 0..<44 {
            let along = Double.random(in: 0...1)
            particles.append(Particle(
                x: (frame.minX + along * frame.width) / Self.cell,
                y: frame.maxY / Self.cell - 1,
                vx: (along - 0.5) * 40 + .random(in: -6...6),
                vy: .random(in: -34 ... -8),
                gravity: 70,
                age: 0,
                life: .random(in: 0.3...0.75),
                size: 1,
                ink: .random(in: 0...1) < 0.75 ? .paint(paint) : .ink
            ))
        }
        wake()
    }

    /// Square confetti in every paint over the whole screen.
    func confetti() {
        guard let wake else { return }
        // Thrown on the next frame, which knows how wide the screen is.
        confettiIsDue = true
        wake()
    }

    /// Rolls tape noise over the screen until it is called again with `false`.
    func setTracking(_ isOn: Bool) {
        isTracking = isOn
        trackingSince = nil
        wake?()
    }

    /// Floods the screen with a colour from a point, calls `whenCovered`, then drains the same way.
    /// Returns false without calling it when there is no surface to draw on.
    func flood(from point: CGPoint, colour: UInt32, whenCovered: @escaping () -> Void) -> Bool {
        guard let wake else { return false }
        finishFlood()
        flood = Flood(
            x: point.x / Self.cell,
            y: point.y / Self.cell,
            colour: PixelBitmap.pack(colour),
            whenCovered: whenCovered
        )
        wake()
        return true
    }

    /// Jumps a flood that is still rising to its end, so the change it covers is never left waiting.
    func finishFlood() {
        let current = flood
        flood = nil
        if let current, current.isRising {
            current.whenCovered()
        }
    }

    // MARK: - Drawing

    func draw(on canvas: inout PixelCanvas, now: CFTimeInterval, elapsed: Double) -> Bool {
        if confettiIsDue {
            confettiIsDue = false
            throwConfetti(columns: canvas.columns)
        }
        drawParticles(on: &canvas, elapsed: elapsed)
        if isTracking {
            let since = trackingSince ?? now
            trackingSince = since
            drawTracking(on: &canvas, seconds: now - since)
        }
        drawFlood(on: &canvas, now: now)
        return !particles.isEmpty || isTracking || flood != nil
    }

    private func throwConfetti(columns: Int) {
        for index in 0..<260 {
            particles.append(Particle(
                x: .random(in: 0..<Double(columns)),
                y: -4,
                vx: .random(in: -9...9),
                vy: .random(in: 18...50),
                gravity: 22,
                age: -.random(in: 0...1.6),
                life: .random(in: 3...4.5),
                size: .random(in: 0...1) < 0.6 ? 2 : 3,
                ink: .paint(.turn(index))
            ))
        }
    }

    private func drawParticles(on canvas: inout PixelCanvas, elapsed: Double) {
        let rows = Double(canvas.rows)
        particles.removeAll { $0.age >= $0.life || $0.y >= rows }
        for index in particles.indices {
            particles[index].age += elapsed
            guard particles[index].age >= 0 else { continue }
            particles[index].vy += particles[index].gravity * elapsed
            particles[index].x += particles[index].vx * elapsed
            particles[index].y += particles[index].vy * elapsed

            let particle = particles[index]
            let colour = PixelBitmap.pack(particle.ink.hex(dark: canvas.isDark))
            // Whole for the first half of its life, then dithered away.
            let strength = 2 * (1 - particle.age / particle.life)
            let left = Int(particle.x.rounded(.down)), top = Int(particle.y.rounded(.down))
            for y in top..<top + particle.size {
                for x in left..<left + particle.size
                where canvas.contains(x, y) && BayerPattern.threshold(x: x, y: y) < strength {
                    canvas.pixels[y * canvas.columns + x] = colour
                }
            }
        }
    }

    private static let everyInk: [Ink] = [.ink, .paper] + BandPaint.allCases.map(Ink.paint)

    /// Worn tape: bands of static rolling up the picture, with a little snow in between.
    private func drawTracking(on canvas: inout PixelCanvas, seconds: Double) {
        let bands = 3, height = 6
        let columns = canvas.columns, rows = canvas.rows
        let colours = Self.everyInk.map { PixelBitmap.pack($0.hex(dark: canvas.isDark)) }
        let span = rows + height
        let travelled = Int(seconds * Double(rows) * 0.9)

        for band in 0..<bands {
            let top = rows - (travelled + band * span / bands) % span
            for y in max(0, top)..<max(0, min(rows, top + height)) where y < rows {
                // Runs of three cells look like torn scan lines; single ones only like noise.
                var colour = colours[0]
                for x in 0..<columns {
                    if x % 3 == 0 {
                        colour = colours[Int.random(in: 0..<colours.count)]
                    }
                    if Double.random(in: 0...1) < 0.6 {
                        canvas.pixels[y * columns + x] = colour
                    }
                }
            }
        }
        for flake in 0..<columns * rows / 250 {
            canvas.pixels[Int.random(in: 0..<canvas.pixels.count)] = colours[flake % colours.count]
        }
    }

    /// A flood of one colour spreading from a point or draining back out from it, its edge sparkling in every paint.
    private func drawFlood(on canvas: inout PixelCanvas, now: CFTimeInterval) {
        guard var current = flood else { return }
        let since = current.since ?? now
        current.since = since

        let columns = canvas.columns, rows = canvas.rows
        let pops = BandPaint.allCases.map { PixelBitmap.pack($0.popHex(dark: canvas.isDark)) }
        let farthest = hypot(
            max(current.x, Double(columns) - current.x),
            max(current.y, Double(rows) - current.y)
        )
        let edge = farthest * 0.45
        let progress = min(1, (now - since) / Self.floodSeconds)
        let front = progress * (farthest + edge)

        for y in 0..<rows {
            for x in 0..<columns {
                // How far past its own threshold the front has carried this cell.
                let away = hypot(Double(x) - current.x, Double(y) - current.y)
                let past = (front - away) / edge - BayerPattern.threshold(x: x, y: y)
                if (past > 0) == current.isRising {
                    canvas.pixels[y * columns + x] = abs(past) < 0.16
                        ? pops[Int(Self.cellNoise(x, y) * Double(pops.count))]
                        : current.colour
                }
            }
        }

        guard progress >= 1 else {
            flood = current
            return
        }
        if current.isRising {
            // Covered to the last cell on the frame the screen changes under it.
            canvas.pixels = [UInt32](repeating: current.colour, count: columns * rows)
            current.isRising = false
            current.since = nil
            flood = current
            current.whenCovered()
        } else {
            flood = nil
        }
    }

    /// A steady pseudo-random number in 0..<1 for a cell, so its colour doesn't flicker between frames.
    private static func cellNoise(_ x: Int, _ y: Int) -> Double {
        let mixed = sin(Double(x) * 12.9898 + Double(y) * 78.233) * 43_758.5453
        return mixed - mixed.rounded(.down)
    }
}
