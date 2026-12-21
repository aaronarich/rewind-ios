import SwiftUI
import UIKit

/// Exact Rewind design tokens mirrored from `resources/css/app.css`.
/// Brand cobalt (`#2732ff`) carries white text; accent lightens in dark mode (`#7a84ff`)
/// so text, borders, and outlines stay legible on `#0a0a0b` paper.
enum RewindColor {
    static let brand = Color(hex: 0x2732FF)

    static let brandHover = adaptive(light: 0x1A23D9, dark: 0x3D47FF)
    static let brandSoft = adaptive(light: 0xEEF0FF, dark: 0x171A4A)
    static let brandTint = adaptive(light: 0xF5F7FF, dark: 0x101233)
    static let accent = adaptive(light: 0x2732FF, dark: 0x7A84FF)

    static let paper = adaptive(light: 0xFFFFFF, dark: 0x0A0A0B)
    static let surface = adaptive(light: 0xFAFAFA, dark: 0x111113)
    static let ink = adaptive(light: 0x000000, dark: 0xF2F2F3)
    static let inkMuted = adaptive(light: 0x4B4B52, dark: 0xA1A1AA)
    static let inkSubtle = adaptive(light: 0x71717A, dark: 0x8A8A93)
    static let rule = adaptive(light: 0x000000, dark: 0xE4E4E7)
    static let subtleRule = adaptive(light: 0x000000, lightAlpha: 0.15, dark: 0xE4E4E7, darkAlpha: 0.16)
    static let danger = Color(hex: 0xDC2626)

    private static func adaptive(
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

    static let displayTitle = sans(28, weight: .medium, relativeTo: .title)
    static let sectionTitle = sans(16, weight: .medium, relativeTo: .headline)
    static let metricValue = sans(32, weight: .regular, relativeTo: .largeTitle)
    static let body = sans(14, weight: .regular, relativeTo: .body)
    static let bodyMedium = sans(14, weight: .medium, relativeTo: .body)
    static let caption = sans(12, weight: .regular, relativeTo: .caption)
    static let monoLabel = mono(11, bold: false, relativeTo: .caption2)
    static let monoLabelBold = mono(11, bold: true, relativeTo: .caption2)
    static let monoMetric = mono(12, bold: false, relativeTo: .caption)
    static let monoSmall = mono(10, bold: false, relativeTo: .caption2)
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
