import Foundation
import Testing
import UIKit
@testable import Rewind

@Suite("Rewind Formatting & Period Tests")
struct ThemeFormattingTests {
    @Test("BayerDitherRenderer produces exact square quantized 4-shade-per-channel image")
    func bayerDitherQuantization() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 48))
        let source = renderer.image { ctx in
            UIColor(red: 0.48, green: 0.22, blue: 0.77, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        }

        let dithered = try #require(BayerDitherRenderer.dither(source, pixels: 32))
        let cg = try #require(dithered.cgImage)
        #expect(cg.width == 32)
        #expect(cg.height == 32)

        let dataProvider = try #require(cg.dataProvider)
        let data = try #require(dataProvider.data)
        let bytes = CFDataGetBytePtr(data)!
        let validShades: Set<UInt8> = [0, 85, 170, 255]
        for i in stride(from: 0, to: 32 * 32 * 4, by: 4) {
            #expect(validShades.contains(bytes[i]))
            #expect(validShades.contains(bytes[i + 1]))
            #expect(validShades.contains(bytes[i + 2]))
        }
    }
    @Test("Duration and listening-hour formatters match Rewind web conventions")
    func formattingMatchesWeb() {
        #expect(RewindFormat.durationMs(nil) == "--:--")
        #expect(RewindFormat.durationMs(0) == "--:--")
        #expect(RewindFormat.durationMs(185_000) == "3:05")
        #expect(RewindFormat.hours(fromMs: 45 * 60_000) == "45m")
        #expect(RewindFormat.hours(fromMs: 3_600_000 * 12) == "12h")
        #expect(RewindFormat.plays(1) == "1 play")
        #expect(RewindFormat.plays(42) == "42 plays")
    }

    @Test("Spotify 640px cover URL is rewritten to 300px thumbnail")
    func spotifyThumbnailRewrite() {
        let full = "https://i.scdn.co/image/ab67616d0000b273abcdef123456"
        let thumb = RewindFormat.spotifyThumbnailURL(full)
        #expect(thumb == "https://i.scdn.co/image/ab67616d00001e02abcdef123456")
    }

    @Test("HistoryPeriod shifts across month boundaries and handles leap years")
    func historyPeriodShiftingAndLeapYears() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        #expect(HistoryPeriod.daysIn(year: 2024, month: 2, calendar: cal) == 29)
        #expect(HistoryPeriod.daysIn(year: 2025, month: 2, calendar: cal) == 28)

        let jan = HistoryPeriod(year: 2026, month: 1, day: nil)
        let prevMonth = jan.shifted(by: -1, calendar: cal)
        #expect(prevMonth == HistoryPeriod(year: 2025, month: 12, day: nil))

        let feb29 = HistoryPeriod(year: 2024, month: 2, day: 29)
        let nextDay = feb29.shifted(by: 1, calendar: cal)
        #expect(nextDay == HistoryPeriod(year: 2024, month: 3, day: 1))
    }

    @Test("FTS5 query sanitizer wraps tokens cleanly and strips punctuation")
    func ftsQuerySanitizer() {
        #expect(RewindDatabase.makeFTSQuery("boards of canada!") == "\"boards\"* \"of\"* \"canada\"*")
        #expect(RewindDatabase.makeFTSQuery("   ...  ") == nil)
    }
}
