import SwiftUI
import UIKit

/// Rewind design tokens mirrored from `resources/css/app.css`.
///
/// The colours are Dick Bruna's: `brand` blue fills carry white text in both themes. Text, borders, bars and
/// pixels take the colour of the band they sit in, so read those from `\.bandPaint` (see `BandPaint`).
enum RewindColor {
    static let brand = Color(hex: 0x0057A8)
    /// The theme's own accent (blue in light, yellow in dark), for chrome that belongs to no band.
    static let accent = BandPaint.lead.accent

    static let paper = adaptive(light: 0xFFFFFF, dark: 0x0A0A0B)
    static let surface = adaptive(light: 0xFAFAFA, dark: 0x111113)
    static let ink = adaptive(light: 0x000000, dark: 0xF2F2F3)
    static let inkMuted = adaptive(light: 0x4B4B52, dark: 0xA1A1AA)
    static let inkSubtle = adaptive(light: 0x71717A, dark: 0x8A8A93)
    static let rule = adaptive(light: 0x000000, dark: 0xE4E4E7)
    static let subtleRule = adaptive(light: 0x000000, lightAlpha: 0.15, dark: 0xE4E4E7, darkAlpha: 0.16)
    static let danger = Color(hex: 0xDC2626)

    static func adaptive(
        light: UInt32,
        lightAlpha: CGFloat = 1.0,
        dark: UInt32,
        darkAlpha: CGFloat = 1.0
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            return UIColor(hex: isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }

    /// Paper and ink as raw values, for effects that write pixels instead of drawing views.
    static func paperHex(dark: Bool) -> UInt32 { dark ? 0x0A0A0B : 0xFFFFFF }
    static func inkHex(dark: Bool) -> UInt32 { dark ? 0xF2F2F3 : 0x000000 }
}

/// Space Grotesk (UI sans) and Space Mono (metrics, dates, labels) matching `app.html`.
enum RewindFont {
    static func sans(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo textStyle: Font.TextStyle = .body) -> Font {
        Font.custom("Space Grotesk", size: size, relativeTo: textStyle).weight(weight)
    }

    static func mono(_ size: CGFloat, bold: Bool = false, relativeTo textStyle: Font.TextStyle = .caption) -> Font {
        let name = bold ? "SpaceMono-Bold" : "SpaceMono-Regular"
        return Font.custom(name, size: size, relativeTo: textStyle)
    }

    // MARK: Type scale — every screen draws from these tokens; avoid ad-hoc sizes at call sites.

    /// 28pt — screen-level names (artist, album, track, onboarding headline).
    static let displayTitle = sans(28, weight: .medium, relativeTo: .title)
    /// 32pt — headline numbers in the 2×2 Overview grid.
    static let metricValue = sans(32, weight: .regular, relativeTo: .largeTitle)
    /// 22pt — numbers in the single-row `MetricStrip` on drill-downs.
    static let metricCompact = sans(22, weight: .regular, relativeTo: .title2)
    /// 17pt — section band titles and prominent secondary names.
    static let sectionTitle = sans(17, weight: .medium, relativeTo: .headline)
    /// 15pt — row titles and paragraph copy.
    static let body = sans(15, weight: .regular, relativeTo: .body)
    static let bodyMedium = sans(15, weight: .medium, relativeTo: .body)
    /// 13pt — row subtitles and helper copy.
    static let caption = sans(13, weight: .regular, relativeTo: .footnote)

    /// 13pt mono — wordmark, inline metrics, text fields.
    static let monoMetric = mono(13, bold: false, relativeTo: .footnote)
    static let monoMetricBold = mono(13, bold: true, relativeTo: .footnote)
    /// 12pt mono — uppercase labels, pills, badges, buttons.
    static let monoLabel = mono(12, bold: false, relativeTo: .caption)
    static let monoLabelBold = mono(12, bold: true, relativeTo: .caption)
    /// 11pt mono — timestamps, ranks, secondary labels.
    static let monoSmall = mono(11, bold: false, relativeTo: .caption2)
    static let monoSmallBold = mono(11, bold: true, relativeTo: .caption2)
    /// 10pt mono — the floor. Only for dense chart ticks and tags; never for anything tappable.
    static let monoMicro = mono(10, bold: false, relativeTo: .caption2)
    static let monoMicroBold = mono(10, bold: true, relativeTo: .caption2)
}

/// Shared layout constants so rows, thumbnails, and controls line up across every screen.
enum RewindMetrics {
    /// Horizontal page gutter.
    static let gutter: CGFloat = 16
    /// Vertical padding inside list rows.
    static let rowPadding: CGFloat = 12
    /// Spacing between a row's leading, content, and trailing columns.
    static let rowSpacing: CGFloat = 12
    /// Square artwork thumbnail in list rows.
    static let thumbnail: CGFloat = 44
    /// Square artwork in Artist / Album / Track headers.
    static let heroArtwork: CGFloat = 84
    /// Apple HIG minimum hit target. Every tappable control must reach this in both axes.
    static let minTapTarget: CGFloat = 44
    /// Visible height of Liquid Glass pills (their hit area still extends to `minTapTarget`).
    static let pillHeight: CGFloat = 40
    /// Visible height of squared editorial tag buttons (hit area extends to `minTapTarget`).
    static let tagHeight: CGFloat = 30
    /// Column width reserved for `01`-style rank labels.
    static let rankWidth: CGFloat = 26
}

enum RewindAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Formatting helpers mirroring `resources/js/types/rewind.ts`.
enum RewindFormat {
    static func relativeTime(from date: Date, now: Date = .now) -> String {
        let diffSeconds = Int(floor(now.timeIntervalSince(date)))
        if diffSeconds < 60 {
            return "just now"
        }
        let diffMinutes = diffSeconds / 60
        if diffMinutes < 60 {
            return "\(diffMinutes)m ago"
        }
        let diffHours = diffMinutes / 60
        if diffHours < 24 {
            return "\(diffHours)h ago"
        }
        let diffDays = diffHours / 24
        if diffDays < 30 {
            return "\(diffDays)d ago"
        }
        return shortDate(date)
    }

    static func durationMs(_ ms: Int64?) -> String {
        guard let ms, ms > 0 else { return "--:--" }
        let totalSeconds = ms / 1000
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return "\(minutes):\(String(format: "%02d", seconds))"
    }

    static func hours(fromMs ms: Int64) -> String {
        let minutes = Int((Double(ms) / 60_000.0).rounded())
        if minutes < 60 {
            return "\(minutes)m"
        }
        let hours = Int((Double(ms) / 3_600_000.0).rounded())
        return "\(hours.formatted())h"
    }

    static func plays(_ count: Int) -> String {
        "\(count.formatted()) \(count == 1 ? "play" : "plays")"
    }

    static func scrobbles(_ count: Int) -> String {
        "\(count.formatted()) \(count == 1 ? "scrobble" : "scrobbles")"
    }

    static func shortDate(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    static func dateTime(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year().hour().minute())
    }

    static func timeOnly(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute())
    }

    /// Short uppercase label for a listen's source (`apple_music` → `APPLE MUSIC`).
    static func sourceLabel(_ source: String) -> String {
        source.replacingOccurrences(of: "_", with: " ").uppercased()
    }

    /// Date and time on separate lines for dense rows (`Dec 21, 2026` / `10:40 AM`).
    static func dayOnly(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// Rewrites Spotify 640px cover URLs to 300px thumbnails matching `TrackArtwork.tsx`.
    static func spotifyThumbnailURL(_ raw: String) -> String {
        raw.replacingOccurrences(
            of: "i.scdn.co/image/ab67616d0000b273",
            with: "i.scdn.co/image/ab67616d00001e02"
        )
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}
