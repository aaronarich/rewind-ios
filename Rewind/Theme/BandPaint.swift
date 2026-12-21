import SwiftUI

/// The four flat primaries that take turns down a page, mirroring `.band` in `app.css`.
///
/// The theme's own colour leads (blue in light, yellow in dark), and no two neighbouring bands share one.
/// Put `.band(_:)` on a section and everything inside it follows: badges, bars, links and dither pixels.
enum BandPaint: Int, CaseIterable, Sendable {
    /// Blue in light, yellow in dark.
    case lead
    case red
    case green
    /// Yellow in light, blue in dark.
    case last

    /// The paint for the band at `position` down a page, counting from zero.
    static func turn(_ position: Int) -> BandPaint {
        allCases[((position % 4) + 4) % 4]
    }

    /// Text, borders and outlines on paper. In light these are a shade deeper than `pop`, and yellow, which
    /// can't be read on white at any strength, is printed black on yellow.
    var accent: Color { Self.inks[rawValue].accent }
    /// The paint at full strength, for flat shapes only: bars, pixels and placeholders, never text.
    var pop: Color { Self.inks[rawValue].pop }
    /// The fill behind a badge or an outlined button.
    var soft: Color { Self.inks[rawValue].soft }
    /// The faintest wash, for a selected column or row.
    var tint: Color { Self.inks[rawValue].tint }

    func accentHex(dark: Bool) -> UInt32 {
        switch self {
        case .lead: dark ? 0xFFD200 : 0x0057A8
        case .red: dark ? 0xFF5A3C : 0xCF2A14
        case .green: dark ? 0x2FB865 : 0x007A3D
        case .last: dark ? 0x4AA3E8 : 0x000000
        }
    }

    func popHex(dark: Bool) -> UInt32 {
        switch self {
        case .lead: dark ? 0xFFD200 : 0x0057A8
        case .red: dark ? 0xFF5A3C : 0xE5371B
        case .green: dark ? 0x2FB865 : 0x00853F
        case .last: dark ? 0x4AA3E8 : 0xFFD200
        }
    }

    private struct Inks: Sendable {
        let accent, pop, soft, tint: Color
    }

    private static let inks: [Inks] = allCases.map { paint in
        // Yellow needs far more of itself than the others before it shows on white.
        let lightMix = paint == .last ? (soft: 0.45, tint: 0.14) : (soft: 0.09, tint: 0.04)
        func wash(_ light: Double, _ dark: Double) -> Color {
            RewindColor.adaptive(
                light: mix(paint.popHex(dark: false), light, into: RewindColor.paperHex(dark: false)),
                dark: mix(paint.popHex(dark: true), dark, into: RewindColor.paperHex(dark: true))
            )
        }
        return Inks(
            accent: RewindColor.adaptive(light: paint.accentHex(dark: false), dark: paint.accentHex(dark: true)),
            pop: RewindColor.adaptive(light: paint.popHex(dark: false), dark: paint.popHex(dark: true)),
            soft: wash(lightMix.soft, 0.18),
            tint: wash(lightMix.tint, 0.09)
        )
    }

    /// CSS `color-mix(in srgb, colour amount, paper)`.
    static func mix(_ colour: UInt32, _ amount: Double, into paper: UInt32) -> UInt32 {
        [16, 8, 0].reduce(0) { result, shift in
            let top = Double((colour >> UInt32(shift)) & 0xFF)
            let bottom = Double((paper >> UInt32(shift)) & 0xFF)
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
