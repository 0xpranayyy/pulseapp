#if canImport(SwiftUI)
import SwiftUI

/// Pulse's colour system.
///
/// One signature colour on a quiet canvas. Ultraviolet is Pulse's own: the
/// primary action, the live dot, the brand moments, and nothing else. Every
/// other surface is a warm neutral, so the colour that *is* on screen means
/// something — and markets, which bring their own artwork, never fight a
/// loud interface for attention.
///
/// Two more colours carry exactly one meaning each, everywhere: **green is
/// Yes, red is No.** Category colours (`MarketCategory`) say what a market is
/// about and are never green, red or ultraviolet; a test holds them to that.
///
/// Every colour resolves for light and dark. Light is warm bone and white;
/// dark is near-black with a warm cast, never pure #000, so Liquid Glass
/// floating above it has something to refract.
///
/// Contrast (WCAG): every ink clears 4.5:1 on both canvas and card in both
/// modes; white on the accent, Yes and No fills clears 3:1, the large-text
/// threshold their bold button labels meet.
public enum Brand {

    // MARK: Canvas and surfaces

    /// The screen behind everything.
    public static let canvas = Color.adaptive(light: "F4F3EF", dark: "0B0B0D")
    /// Content surfaces: rows, cards, the chart's panel.
    public static let card = Color.adaptive(light: "FFFFFF", dark: "17171B")
    /// Inset areas inside a card: summaries, segmented tracks, skeletons.
    public static let cardSunken = Color.adaptive(light: "ECEAE4", dark: "111114")
    /// One-pixel rules between rows and around cards. Linear-thin: felt,
    /// not seen.
    public static let hairline = Color.adaptive(light: "E2E0DA", dark: "26262C")

    // MARK: Ink

    public static let ink = Color.adaptive(light: "111113", dark: "F4F4F6")
    public static let inkSecondary = Color.adaptive(light: "54545C", dark: "A3A3AD")
    /// The quietest text allowed: ≥ 4.5:1 on canvas and card, both modes.
    public static let inkTertiary = Color.adaptive(light: "6B6B74", dark: "8A8A94")

    // MARK: Ultraviolet — the signature

    /// Primary actions, the live dot, selection, brand moments.
    public static let accent = Color.adaptive(light: "5B3FE6", dark: "8A76FF")
    /// The far end of accent gradients.
    public static let accentDeep = Color.adaptive(light: "3A22B8", dark: "4B33D6")
    /// Washes behind selected rows and chips.
    public static let accentTint = Color.adaptive(light: "ECE8FF", dark: "211A45")

    // MARK: Yes and No — the only meanings green and red ever carry

    /// Yes as a fill, under white text.
    public static let yes = Color.adaptive(light: "15803D", dark: "16A34A")
    /// Yes as text and lines on the canvas.
    public static let yesInk = Color.adaptive(light: "15803D", dark: "4ADE80")
    public static let yesTint = Color.adaptive(light: "E3F3E8", dark: "10291A")
    /// No as a fill, under white text.
    public static let no = Color.adaptive(light: "D1343A", dark: "E5484D")
    /// No as text and lines on the canvas.
    public static let noInk = Color.adaptive(light: "BE2A30", dark: "FF6B6F")
    public static let noTint = Color.adaptive(light: "FBE7E6", dark: "35161A")

    // MARK: Spectrum — brand moments only

    /// The stops of the signature mesh: onboarding, sign-in, the Home
    /// header. Ultraviolet leaning into blue and magenta, the way a lit
    /// surface shifts hue at its edges. Never behind data.
    public static let spectrum: [Color] = [
        Color(hex: "1B1040"), Color(hex: "3A22B8"), Color(hex: "120A2E"),
        Color(hex: "2F5BFF"), Color(hex: "7C5CFF"), Color(hex: "C04BD9"),
        Color(hex: "0B0B0D"), Color(hex: "3A22B8"), Color(hex: "0B0B0D")
    ]

    // MARK: Categories

    /// Bright shade: icons, dots, bars.
    public static func fill(_ category: MarketCategory) -> Color {
        Color(hex: category.fillHex)
    }

    /// Deep shade: any surface carrying white text.
    public static func panel(_ category: MarketCategory) -> Color {
        Color(hex: category.panelHex)
    }
}

#endif
