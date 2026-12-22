import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Rewind

@Suite("Band Paint Tests")
struct BandPaintTests {
    /// WCAG contrast ratio between two `0xRRGGBB` colours.
    private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            let channels = [16, 8, 0].map { shift -> Double in
                let value = Double((hex >> UInt32(shift)) & 0xFF) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test("Paints take turns so no two neighbouring bands share one")
    func turns() {
        #expect(BandPaint.turn(0) == .lead)
        #expect(BandPaint.turn(4) == .lead)
        for position in 0..<8 {
            #expect(BandPaint.turn(position) != BandPaint.turn(position + 1))
        }
    }

    @Test("Every accent reads as text on both canvas and card", arguments: BandPaint.allCases, [false, true])
    func accentContrast(paint: BandPaint, dark: Bool) {
        #expect(contrast(paint.accentHex(dark: dark), RewindColor.paperHex(dark: dark)) >= 4.5)
        #expect(contrast(paint.accentHex(dark: dark), RewindColor.cardHex(dark: dark)) >= 4.5)
    }

    @Test("Washes match sRGB color-mix")
    func mixing() {
        #expect(BandPaint.mix(0x0057A8, 0.09, into: 0xFFFFFF) == 0xE8F0F7)
        #expect(BandPaint.mix(0x123456, 1, into: 0xFFFFFF) == 0x123456)
        #expect(BandPaint.mix(0x123456, 0, into: 0x0E0E10) == 0x0E0E10)
    }
}

@Suite("Cassette Pull-to-Refresh Model Tests")
struct CassetteTapeModelTests {
    @Test("Spilled magnetic tape curve stays inside the 96x86 grid and winds down to zero")
    func tapeCurveAndWinding() {
        #expect(CassetteTapeModel.tapeCells.count > 200)
        for cell in CassetteTapeModel.tapeCells {
            #expect(cell.x >= 0 && cell.x < CassetteTapeModel.gridWidth)
            #expect(cell.y >= CassetteTapeModel.shellTop + CassetteTapeModel.shellHeight)
            #expect(cell.y < CassetteTapeModel.gridHeight)
        }
        let fullSpill = CassetteTapeModel.looseCellCount(wound: 0.0)
        let halfSpill = CassetteTapeModel.looseCellCount(wound: 0.5)
        let woundIn = CassetteTapeModel.looseCellCount(wound: 1.0)
        #expect(fullSpill == CassetteTapeModel.tapeCells.count)
        #expect(halfSpill > 0 && halfSpill < fullSpill)
        #expect(woundIn == 0)
    }

    @Test("Left reel thickens as spilled tape winds in and label flips from REW to SIDE A")
    func reelPackAndLabelFlip() {
        let emptyPack = CassetteTapeModel.reelPackRadius(reelIndex: 0, wound: 0.0)
        let fullPack = CassetteTapeModel.reelPackRadius(reelIndex: 0, wound: 1.0)
        #expect(fullPack > emptyPack)
        #expect(CassetteTapeModel.reelPackRadius(reelIndex: 1, wound: 0.0) == 4.5)
        #expect(CassetteTapeModel.reelPackRadius(reelIndex: 1, wound: 1.0) == 4.5)

        #expect(CassetteTapeModel.label(wound: 0.0) == "REW")
        #expect(CassetteTapeModel.label(wound: 0.85) == "REW")
        #expect(CassetteTapeModel.label(wound: 1.0) == "SIDE A")
    }

    @Test("Completion hop lifts upward with a slight tilt and settles cleanly to zero")
    func completionHop() {
        let peak = CassetteTapeModel.hopTransform(progress: 0.30)
        #expect(peak.yOffset < -10)
        #expect(peak.rotationDegrees < 0)
        let rest = CassetteTapeModel.hopTransform(progress: 1.0)
        #expect(rest.yOffset == 0)
        #expect(rest.rotationDegrees == 0)
    }
}

@Suite("Whimsy Tests")
@MainActor
struct WhimsyTests {
    private func listen(_ track: String, at seconds: TimeInterval, id: Int64 = 0) -> Listen {
        Listen(
            localID: id, remoteID: nil, artistName: "Artist", trackName: track, releaseName: nil, durationMs: nil,
            isrc: nil, externalID: nil, source: "spotify", playedAt: Date(timeIntervalSince1970: seconds),
            artworkURL: nil
        )
    }

    private func playing(started: Date?, progress: Int64? = nil, paused: Bool = false) -> NowPlayingTrack {
        NowPlayingTrack(
            artistName: "A", trackName: "T", releaseName: nil, durationMs: 200_000, progressMs: progress,
            source: "spotify", artworkURL: nil, startedAt: started, expiresAt: nil, isPaused: paused,
            origin: .rewindServer
        )
    }

    @Test("Milestones fire once when a round number is passed")
    func milestones() {
        #expect(Milestone.between(8_999, 9_000) == 9_000)
        #expect(Milestone.between(9_000, 9_001) == nil)
        #expect(Milestone.between(95, 205) == 200)
        #expect(Milestone.between(99_998, 100_004) == 100_000)
        #expect(Milestone.between(0, 40) == nil)
        #expect(Milestone.between(9_500, 9_400) == nil)
    }

    @Test("Only a run of plays at the top of the list lands, and each lands once")
    func landings() {
        let landings = Landings()
        let old = [listen("b", at: 200), listen("a", at: 100)]
        landings.update(old)
        #expect(!landings.land(old[0]), "The first look at a list has nothing new in it")

        let new = listen("c", at: 300)
        landings.update([new] + old)
        // The same play under a new row id, as when the server confirms one queued on the phone.
        landings.update([listen("c", at: 300, id: 9)] + old)
        #expect(landings.land(new))
        #expect(!landings.land(new))
        #expect(!landings.land(old[0]))

        landings.update([listen("x", at: 900), listen("y", at: 800)])
        #expect(!landings.land(listen("x", at: 900)), "A different library is not a run of new plays")
    }

    @Test("Elapsed time follows the clock while playing and holds still while paused")
    func elapsed() {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(playing(started: now - 30).elapsedMs(at: now) == 30_000)
        #expect(playing(started: now - 900).elapsedMs(at: now) == 200_000)
        #expect(playing(started: now + 5).elapsedMs(at: now) == 0)
        #expect(playing(started: now - 90, progress: 42_000, paused: true).elapsedMs(at: now) == 42_000)
        #expect(playing(started: nil).elapsedMs(at: now) == nil)
    }

    @Test("Covers the server found are resolved against it")
    func artworkURLs() {
        let server = URL(string: "https://rewind.example")
        #expect(
            AppContainer.absoluteArtworkURL("/storage/artwork/a.png", server: server)
                == "https://rewind.example/storage/artwork/a.png"
        )
        #expect(
            AppContainer.absoluteArtworkURL("https://i.scdn.co/image/x", server: server) == "https://i.scdn.co/image/x"
        )
        #expect(AppContainer.absoluteArtworkURL("", server: server) == nil)
    }

    @Test("Game Boy mode dithers to its four greens")
    func gameBoy() throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { context in
            for x in 0..<32 {
                UIColor(white: CGFloat(x) / 31, alpha: 1).setFill()
                context.fill(CGRect(x: x, y: 0, width: 1, height: 32))
            }
        }
        let dithered = try #require(BayerDitherRenderer.dither(source, pixels: 32, palette: .gameBoy))
        let pixels = try #require(PixelBitmap.pixels(of: dithered, size: 32))
        let greens = Set([0x0F380F, 0x306230, 0x8BAC0F, 0x9BBC0F].map { PixelBitmap.pack(UInt32($0)) })
        #expect(Set(pixels) == greens)
    }

    @Test("The flashlight clears under the finger and the dither grows back")
    func flashlight() {
        let original = [UInt32](repeating: 7, count: 32 * 32)
        let light = Flashlight(dithered: original, size: 32)
        light.shine(0.5, 0.5)
        var canvas = PixelCanvas(columns: 32, rows: 32, isDark: false)
        #expect(light.draw(on: &canvas, now: 0, elapsed: 0.016))
        #expect(canvas.pixels[16 * 32 + 16] == 0)
        #expect(canvas.pixels[0] == 7)

        light.dim()
        var isMoving = true
        for _ in 0..<200 where isMoving {
            canvas = PixelCanvas(columns: 32, rows: 32, isDark: false)
            isMoving = light.draw(on: &canvas, now: 0, elapsed: 0.016)
        }
        #expect(!isMoving)
        #expect(canvas.pixels == original)
    }

    @Test("Rubble starts as the old cover, ends as the new one, and clears itself away")
    func rubble() {
        let size = 16
        let rubble = Rubble(from: [UInt32](repeating: 1, count: size * size), size: size)
        var isDone = false
        rubble.onDone = { isDone = true }

        var canvas = PixelCanvas(columns: size, rows: size, isDark: false)
        _ = rubble.draw(on: &canvas, now: 0, elapsed: 0)
        #expect(canvas.pixels.allSatisfy { $0 == 1 })

        rubble.build([UInt32](repeating: 2, count: size * size))
        var lastFrame = canvas.pixels
        for _ in 0..<300 where !isDone {
            canvas = PixelCanvas(columns: size, rows: size, isDark: false)
            if rubble.draw(on: &canvas, now: 0, elapsed: 0.016) { lastFrame = canvas.pixels }
        }
        #expect(isDone)
        #expect(lastFrame.allSatisfy { $0 == 2 })
    }

    @Test("Rubble with nothing to build clears away")
    func abandonedRubble() {
        let rubble = Rubble(from: [UInt32](repeating: 1, count: 64), size: 8)
        var isDone = false
        rubble.onDone = { isDone = true }
        rubble.abandon()
        for _ in 0..<100 {
            var canvas = PixelCanvas(columns: 8, rows: 8, isDark: false)
            _ = rubble.draw(on: &canvas, now: 0, elapsed: 0.016)
        }
        #expect(isDone)
    }

    @Test("A flood changes the screen only while it is completely covered, then drains")
    func flood() {
        let field = PixelField()
        #expect(!field.flood(from: .zero, colour: 0x0A0A0B) {}, "Nothing to draw on, so the caller changes it itself")

        field.wake = {}
        var changes = 0
        #expect(field.flood(from: CGPoint(x: 40, y: 80), colour: 0x0A0A0B) { changes += 1 })
        var now = 0.0
        var isMoving = true
        while isMoving, now < 5 {
            var canvas = PixelCanvas(columns: 100, rows: 200, isDark: false)
            let before = changes
            isMoving = field.draw(on: &canvas, now: now, elapsed: 0.016)
            if changes > before {
                #expect(canvas.pixels.allSatisfy { $0 == PixelBitmap.pack(0x0A0A0B) })
            }
            now += 0.016
        }
        #expect(changes == 1)
        #expect(!isMoving)
    }

    @Test("Interrupting a flood still makes its change")
    func interruptedFlood() {
        let field = PixelField()
        field.wake = {}
        var changes = 0
        _ = field.flood(from: .zero, colour: 0) { changes += 1 }
        field.finishFlood()
        field.finishFlood()
        #expect(changes == 1)
    }

    @Test("Confetti and dust burn out and leave the field at rest")
    func particlesBurnOut() {
        let field = PixelField()
        field.wake = {}
        field.confetti()
        field.puff(under: CGRect(x: 0, y: 100, width: 300, height: 60), paint: .red)
        var frames = 0
        var isMoving = true
        while isMoving, frames < 1_000 {
            var canvas = PixelCanvas(columns: 100, rows: 200, isDark: true)
            isMoving = field.draw(on: &canvas, now: Double(frames) / 60, elapsed: 1.0 / 60)
            frames += 1
        }
        #expect(!isMoving)
        #expect(field.particles.isEmpty)
    }
}
