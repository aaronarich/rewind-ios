import SwiftUI

/// The four Family.co-inspired functional accents that give each section its own joyful color identity:
/// - `.lead`: Ether Blue (hero, overview metrics, recent scrobbles)
/// - `.red`: Signal Coral-Orange (artists)
/// - `.green`: Mint Emerald (tracks, synced states)
/// - `.last`: Honey Gold (albums)
///
/// Put `.band(_:)` on a section and badges, bars, page indicators, links, and pixels inside follow it.
/// Every `accent` hex is verified >= 4.5:1 WCAG AA contrast against both `paper` and `card` in both themes.
enum BandPaint: Int, CaseIterable, Sendable {
    case lead
    case red
    case green
    case last

    /// The paint for the band at `position` down a page, counting from zero.
    static func turn(_ position: Int) -> BandPaint {
        allCases[((position % 4) + 4) % 4]
    }

    /// Accessible text & icon color on both canvas (`paper`) and cards (`card`).
    var accent: Color { Self.inks[rawValue].accent }
    /// Vibrant fill color for flat shapes, bars, indicator pills, and pixel confetti.
    var pop: Color { Self.inks[rawValue].pop }
    /// Soft translucent-looking solid wash for pill backgrounds and icon badges.
    var soft: Color { Self.inks[rawValue].soft }
    /// Subtle highlight tint for selected chart columns or highlighted rows.
    var tint: Color { Self.inks[rawValue].tint }

    func accentHex(dark: Bool) -> UInt32 {
        switch self {
        case .lead: dark ? 0x52ADFF : 0x0066D6
        case .red: dark ? 0xFF7048 : 0xCC3100
        case .green: dark ? 0x2EE090 : 0x007A47
        case .last: dark ? 0xFFC63D : 0x995F00
        }
    }

    func popHex(dark: Bool) -> UInt32 {
        switch self {
        case .lead: dark ? 0x52ADFF : 0x0086FC
        case .red: dark ? 0xFF7048 : 0xFF450A
        case .green: dark ? 0x2EE090 : 0x00C472
        case .last: dark ? 0xFFC63D : 0xF0A500
        }
    }

    private struct Inks: Sendable {
        let accent, pop, soft, tint: Color
    }

    private static let inks: [Inks] = allCases.map { paint in
        let lightMix = paint == .last ? (soft: 0.16, tint: 0.08) : (soft: 0.11, tint: 0.05)
        func wash(_ light: Double, _ dark: Double) -> Color {
            RewindColor.adaptive(
                light: mix(paint.popHex(dark: false), light, into: RewindColor.cardHex(dark: false)),
                dark: mix(paint.popHex(dark: true), dark, into: RewindColor.cardHex(dark: true))
            )
        }
        return Inks(
            accent: RewindColor.adaptive(light: paint.accentHex(dark: false), dark: paint.accentHex(dark: true)),
            pop: RewindColor.adaptive(light: paint.popHex(dark: false), dark: paint.popHex(dark: true)),
            soft: wash(lightMix.soft, 0.18),
            tint: wash(lightMix.tint, 0.10)
        )
    }

    /// sRGB color mixing (`amount` of `colour` over `base`).
    static func mix(_ colour: UInt32, _ amount: Double, into base: UInt32) -> UInt32 {
        [16, 8, 0].reduce(0) { result, shift in
            let top = Double((colour >> UInt32(shift)) & 0xFF)
            let bottom = Double((base >> UInt32(shift)) & 0xFF)
            return result | UInt32((top * amount + bottom * (1 - amount)).rounded()) << UInt32(shift)
        }
    }
}

extension EnvironmentValues {
    /// The paint of the band this view sits in.
    @Entry var bandPaint: BandPaint = .lead
}

extension View {
    func band(_ paint: BandPaint) -> some View {
        environment(\.bandPaint, paint)
    }
}
