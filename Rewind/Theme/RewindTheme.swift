import SwiftUI
import UIKit

/// Rewind's Family.co-inspired warm, high-contrast, playful color palette.
///
/// Light mode uses a warm alabaster canvas (`#F7F6F3`), crisp white floating cards (`#FFFFFF`),
/// and Wallet Black ink (`#171717`). Dark mode uses deep warm obsidian (`#0E0E10`) with elevated
/// charcoal cards (`#18181B`) and soft linen text (`#F5F4F1`). Every functional accent maintains
/// >= 4.5:1 WCAG AA contrast against both canvas and card surfaces.
enum RewindColor {
    /// Ether Blue fill that carries white text (BrandMark, active links, primary highlights).
    static let brand = Color(hex: 0x0068D6)
    /// The lead band's text accent (Ether Blue in light, bright Sky Blue in dark).
    static let accent = BandPaint.lead.accent

    /// Primary page canvas: warm linen in light, warm obsidian in dark.
    static let paper = adaptive(light: 0xF7F6F3, dark: 0x0E0E10)
    /// Elevated card surface: crisp white in light, lifted charcoal in dark.
    static let card = adaptive(light: 0xFFFFFF, dark: 0x18181B)
    /// Recessed interactive surface (segmented control tracks, soft pills, text inputs).
    static let surface = adaptive(light: 0xEEEDE8, dark: 0x242428)
    /// Primary text: Wallet Black in light, soft linen white in dark.
    static let ink = adaptive(light: 0x171717, dark: 0xF5F4F1)
    /// Secondary copy (> 6.2:1 contrast on both canvas and card).
    static let inkMuted = adaptive(light: 0x5A5960, dark: 0xA4A4AD)
    /// Tertiary metadata (>= 4.6:1 contrast on canvas and card).
    static let inkSubtle = adaptive(light: 0x6E6D74, dark: 0x8D8D96)
    /// Hairline structural divider.
    static let rule = adaptive(light: 0x171717, lightAlpha: 0.11, dark: 0xFFFFFF, darkAlpha: 0.12)
    /// Whisper-soft inner separator between list rows.
    static let subtleRule = adaptive(light: 0x171717, lightAlpha: 0.06, dark: 0xFFFFFF, darkAlpha: 0.07)
    /// Wallet Black primary CTA background (inverts to warm linen in dark mode).
    static let primaryAction = adaptive(light: 0x171717, dark: 0xF5F4F1)
    /// Foreground text on `primaryAction`.
    static let primaryActionInk = adaptive(light: 0xFFFFFF, dark: 0x171717)
    /// Destructive / error semantic accent.
    static let danger = adaptive(light: 0xD1291D, dark: 0xFF6459)
    /// Synced / positive Mint Emerald semantic accent.
    static let success = adaptive(light: 0x007A47, dark: 0x2EE090)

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

    /// Raw canvas & ink hex values for pixel effects and contrast verification.
    static func paperHex(dark: Bool) -> UInt32 { dark ? 0x0E0E10 : 0xF7F6F3 }
    static func cardHex(dark: Bool) -> UInt32 { dark ? 0x18181B : 0xFFFFFF }
    static func inkHex(dark: Bool) -> UInt32 { dark ? 0xF5F4F1 : 0x171717 }
}

/// Space Grotesk (friendly geometric sans) paired with Space Mono (tabular numbers, ranks, timestamps).
enum RewindFont {
    static func sans(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo textStyle: Font.TextStyle = .body) -> Font {
        Font.custom("Space Grotesk", size: size, relativeTo: textStyle).weight(weight)
    }

    static func mono(_ size: CGFloat, bold: Bool = false, relativeTo textStyle: Font.TextStyle = .caption) -> Font {
        let name = bold ? "SpaceMono-Bold" : "SpaceMono-Regular"
        return Font.custom(name, size: size, relativeTo: textStyle)
    }

    // MARK: Type scale — every screen draws from these tokens so Dynamic Type scales cleanly.

    /// 28pt semibold — screen-level titles (artist, album, track, onboarding headline).
    static let displayTitle = sans(28, weight: .semibold, relativeTo: .title)
    /// 30pt semibold — headline numbers in the Overview metrics grid.
    static let metricValue = sans(30, weight: .semibold, relativeTo: .largeTitle)
    /// 22pt semibold — numbers in the compact `MetricStrip` on drill-downs.
    static let metricCompact = sans(22, weight: .semibold, relativeTo: .title2)
    /// 18pt semibold — section card titles and prominent secondary names.
    static let sectionTitle = sans(18, weight: .semibold, relativeTo: .headline)
    /// 15pt — row titles, primary buttons, and paragraph copy.
    static let body = sans(15, weight: .regular, relativeTo: .body)
    static let bodyMedium = sans(15, weight: .medium, relativeTo: .body)
    static let buttonLabel = sans(15, weight: .semibold, relativeTo: .body)
    /// 14pt semibold — segmented tabs, filter pills, and action chips.
    static let pillLabel = sans(14, weight: .semibold, relativeTo: .subheadline)
    /// 13pt — row subtitles and helper copy.
    static let caption = sans(13, weight: .regular, relativeTo: .footnote)
    static let captionMedium = sans(13, weight: .medium, relativeTo: .footnote)
    /// 12pt semibold — friendly eyebrows and card labels.
    static let eyebrow = sans(12, weight: .semibold, relativeTo: .caption)

    /// 13pt mono — wordmark, inline metrics, text fields.
    static let monoMetric = mono(13, bold: false, relativeTo: .footnote)
    static let monoMetricBold = mono(13, bold: true, relativeTo: .footnote)
    /// 12pt mono — play counts, badges, metadata labels.
    static let monoLabel = mono(12, bold: false, relativeTo: .caption)
    static let monoLabelBold = mono(12, bold: true, relativeTo: .caption)
    /// 11pt mono — timestamps, ranks, durations.
    static let monoSmall = mono(11, bold: false, relativeTo: .caption2)
    static let monoSmallBold = mono(11, bold: true, relativeTo: .caption2)
    /// 10pt mono — the floor. Only for dense chart ticks and tiny status tags; never tappable.
    static let monoMicro = mono(10, bold: false, relativeTo: .caption2)
    static let monoMicroBold = mono(10, bold: true, relativeTo: .caption2)
}

/// Shared layout geometry tokens for consistent spacing, continuous corners, and >=44pt hit targets.
enum RewindMetrics {
    /// Horizontal page margin.
    static let gutter: CGFloat = 16
    /// Inner padding of elevated cards.
    static let cardPadding: CGFloat = 16
    /// Continuous corner radius for primary floating cards.
    static let cardRadius: CGFloat = 22
    /// Continuous corner radius for trays & bottom sheets.
    static let trayRadius: CGFloat = 32
    /// Continuous corner radius for inner tiles, album art, and inputs.
    static let tileRadius: CGFloat = 14
    /// Continuous corner radius for list thumbnails.
    static let thumbnailRadius: CGFloat = 10
    /// Vertical spacing between stacked cards.
    static let sectionSpacing: CGFloat = 16
    /// Vertical padding inside list rows.
    static let rowPadding: CGFloat = 11
    /// Horizontal spacing inside rows.
    static let rowSpacing: CGFloat = 12
    /// Square artwork thumbnail in list rows.
    static let thumbnail: CGFloat = 46
    /// Square artwork in Artist / Album / Track headers.
    static let heroArtwork: CGFloat = 88
    /// Apple HIG minimum hit target in both axes.
    static let minTapTarget: CGFloat = 44
    /// Height of segmented control pills and filter chips.
    static let pillHeight: CGFloat = 40
    /// Height of compact action chips (inside a 44pt hit frame).
    static let tagHeight: CGFloat = 36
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

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.fill"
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
