#if canImport(SwiftUI)
import SwiftUI

/// Pulse's colour system: **Quiet**.
///
/// Black on white. The interface adds no colour of its own: markets bring
/// their artwork, and exactly two colours carry meaning, everywhere —
/// **green is Yes, red is No.** Everything else is ink at three strengths,
/// a white page, and a soft grey for the few things that need grouping.
/// "Go" is ink, so the one primary action on a screen is the darkest thing
/// on it.
///
/// Rows are not boxed. They sit on the page, divided by dotted rules
/// (`DottedRule`); a grey panel is kept for forms and summaries, where
/// grouping is the point.
///
/// Every colour resolves for light and dark. Dark is near-black, never
/// pure #000, so the Liquid Glass of the tab bar has something to refract.
///
/// Contrast (WCAG): every ink clears 4.5:1 on canvas and panel in both
/// modes; `onAccent` on `accent` clears 15:1.
public enum Brand {

    // MARK: Canvas and surfaces

    /// The page behind everything.
    public static let canvas = Color.adaptive(light: "FFFFFF", dark: "0B0B0D")
    /// A grouped panel on the page: forms, summaries, the chart's inset.
    /// No border — a tone, not a box.
    public static let card = Color.adaptive(light: "F5F5F7", dark: "161619")
    /// Inset areas inside a panel: segmented tracks, skeletons, wells.
    public static let cardSunken = Color.adaptive(light: "EBEBEF", dark: "1F1F24")
    /// The dots of a dotted rule, and the rare solid hairline.
    public static let hairline = Color.adaptive(light: "D4D4D9", dark: "34343B")

    // MARK: Ink

    public static let ink = Color.adaptive(light: "111113", dark: "F4F4F6")
    public static let inkSecondary = Color.adaptive(light: "5C5C64", dark: "A3A3AD")
    /// The quietest text allowed: ≥ 4.5:1 on canvas and panel, both modes.
    public static let inkTertiary = Color.adaptive(light: "65656E", dark: "8A8A94")

    // MARK: Go

    /// The primary action, the live dot, selection. Ink: in Quiet, "go" is
    /// the darkest thing on the screen rather than a colour.
    public static let accent = ink
    /// Text and icons on `accent`.
    public static let onAccent = Color.adaptive(light: "FFFFFF", dark: "111113")
    /// The wash behind a selected row or chip.
    public static let accentTint = Color.adaptive(light: "EBEBEF", dark: "232328")

    // MARK: The mark

    /// The second half of the Pulse mark, and nowhere else: the mark is a
    /// market split at its odds, ink on one side and lilac on the other.
    /// Never used for text, so it carries no contrast duty.
    public static let markLilac = Color.adaptive(light: "B9A9FF", dark: "A797FF")

    /// Lilac as a line or a control on the page: the market's chart, the
    /// chosen range, the selected outcome. On white the mark's pale lilac
    /// disappears, so the light page takes a deeper violet.
    public static let lilacLine = Color.adaptive(light: "6D4AFF", dark: "A797FF")
    /// Text on `lilacLine`.
    /// The part of a combo that is still possible. White type sits on it in
    /// both appearances.
    public static let comboBar = Color.adaptive(light: "6D4AFF", dark: "5B3FD6")
    public static let onLilacLine = Color.adaptive(light: "FFFFFF", dark: "16131F")

    // MARK: Odds chart

    /// The lines of an odds chart with several outcomes, the leader first.
    /// Ink, then a violet, a blue and an amber: told apart by hue and by
    /// lightness, so they still separate for red–green colour blindness,
    /// and never green or red, which mean Yes and No. Each clears 3:1
    /// against the canvas in both modes, as a chart line must.
    public static let series: [Color] = [
        ink,
        Color.adaptive(light: "6D4AFF", dark: "A797FF"),
        Color.adaptive(light: "1D6FE0", dark: "5AA2FF"),
        Color.adaptive(light: "B26A00", dark: "F2B23E"),
    ]

    // MARK: Yes and No — the only meanings green and red ever carry

    /// Yes as a fill, under white text.
    public static let yes = Color.adaptive(light: "15803D", dark: "16A34A")

    /// A switch that is on: green in both appearances, as iOS's own are,
    /// so a setting reads the same in light and dark.
    public static let switchOn = Color.adaptive(light: "16A34A", dark: "16A34A")
    /// Yes as text and lines on the canvas.
    public static let yesInk = Color.adaptive(light: "137A39", dark: "4ADE80")
    public static let yesTint = Color.adaptive(light: "E3F3E8", dark: "10291A")
    /// No as a fill, under white text.
    public static let no = Color.adaptive(light: "D1343A", dark: "E5484D")
    /// No as text and lines on the canvas.
    public static let noInk = Color.adaptive(light: "BE2A30", dark: "FF6B6F")
    public static let noTint = Color.adaptive(light: "FBE7E6", dark: "35161A")

    // MARK: Categories

    /// Category colours survive only where a market has no artwork of its
    /// own (`MarketArt`'s stand-in) — never as interface colour.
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
