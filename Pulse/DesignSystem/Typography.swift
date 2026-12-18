import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The app's typeface: **Allo**, in two optical cuts.
///
/// * **Allo Display** (optical size 32) — titles and hero figures, 22pt and
///   up. Tighter spacing and finer detail, drawn to be seen large.
/// * **Allo Text** (optical size 14) — UI, body, labels and every number in
///   a list.
///
/// One family, with hierarchy carried by scale and weight rather than by a
/// second face: a big confident figure, a quiet label, nothing in between
/// that competes. Allo is OFL-1.1, bundled as static instances cut from the
/// upstream variable font by `Supporting/fonts/build_fonts.sh`.
///
/// **Numbers never jitter.** Allo's default figures are proportional, so
/// every numeric token below switches on its `tnum` feature with
/// `.monospacedDigit()`: a price ticking from 61¢ to 64¢ keeps its width,
/// and columns of money line up. Text tokens keep proportional figures,
/// which read better in prose.
///
/// Every style goes through `relativeTo:` so Dynamic Type still scales.
public enum BrandFont {
    // No Bold: SemiBold is the heaviest weight Pulse uses.
    public enum Display: String {
        case medium = "AlloDisplay-Medium"
        case semibold = "AlloDisplay-SemiBold"
    }

    public enum UI: String {
        case regular = "AlloText-Regular"
        case medium = "AlloText-Medium"
        case semibold = "AlloText-SemiBold"
    }

    public static func display(
        _ weight: Display,
        size: CGFloat,
        relativeTo style: Font.TextStyle = .title
    ) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: style)
    }

    public static func ui(
        _ weight: UI,
        size: CGFloat,
        relativeTo style: Font.TextStyle = .body
    ) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: style)
    }

    /// True when both cuts registered. A missing font falls back to San
    /// Francisco silently, so this backs a debug assertion at launch.
    public static var isAvailable: Bool {
        #if canImport(UIKit)
        return UIFont(name: Display.semibold.rawValue, size: 12) != nil
            && UIFont(name: UI.semibold.rawValue, size: 12) != nil
        #else
        return false
        #endif
    }
}

/// The type scale: seven sizes, one family.
///
/// | Size | Cut | For |
/// |---|---|---|
/// | 64 | Display | the one figure a screen is about: a probability, an amount |
/// | 34 | Display | screen and page headlines |
/// | 22 | Display | the question on a market, card titles |
/// | 20 | Text | the probability in a row |
/// | 16 | Text | titles, rows, buttons, body |
/// | 14 | Text | secondary lines, metadata, labels |
/// | 12 | Text | captions, chips, the smallest print |
///
/// Weight tops out at SemiBold, and only titles, buttons and figures use
/// it; everything else is Medium or Regular. Hierarchy comes from size and
/// from colour — ink, secondary, tertiary — not from heavier type. The
/// token names below are roles; several share a size on purpose, so a
/// screen can say what a line *is* while the scale stays this small.
/// Every style goes through `relativeTo:`, so Dynamic Type scales all of it.
public enum Typography {

    // MARK: Sizes

    public enum Size {
        public static let figure: CGFloat = 64
        public static let headline: CGFloat = 34
        public static let heading: CGFloat = 22
        public static let lead: CGFloat = 20
        public static let body: CGFloat = 16
        public static let secondary: CGFloat = 14
        public static let caption: CGFloat = 12
    }

    // MARK: Display — Allo Display

    /// Onboarding and sign-in headlines.
    public static let hero = BrandFont.display(.semibold, size: Size.headline, relativeTo: .largeTitle)
    /// Screen titles.
    public static let display = BrandFont.display(.semibold, size: Size.headline, relativeTo: .largeTitle)
    /// The question on a market, a sheet's title.
    public static let title = BrandFont.display(.semibold, size: Size.heading, relativeTo: .title)
    /// Card titles.
    public static let title2 = BrandFont.display(.semibold, size: Size.heading, relativeTo: .title2)

    // MARK: Text — Allo Text

    /// Row and card titles.
    public static let title3 = BrandFont.ui(.semibold, size: Size.body, relativeTo: .title3)
    public static let headline = BrandFont.ui(.semibold, size: Size.body, relativeTo: .headline)
    /// Long reading: descriptions, rules, legal text.
    public static let body = BrandFont.ui(.regular, size: Size.body, relativeTo: .body)
    /// The default for interface text.
    public static let bodyMedium = BrandFont.ui(.medium, size: Size.body, relativeTo: .body)
    public static let callout = BrandFont.ui(.regular, size: Size.secondary, relativeTo: .callout)
    public static let subheadline = BrandFont.ui(.regular, size: Size.secondary, relativeTo: .subheadline)
    public static let subheadlineMedium = BrandFont.ui(.medium, size: Size.secondary, relativeTo: .subheadline)
    public static let footnote = BrandFont.ui(.regular, size: Size.secondary, relativeTo: .footnote)
    /// Small text needs a little weight to hold up on glass.
    public static let caption = BrandFont.ui(.medium, size: Size.caption, relativeTo: .caption)
    public static let captionMedium = BrandFont.ui(.semibold, size: Size.caption, relativeTo: .caption)

    /// Field and section labels: sentence case, never spaced capitals. Use
    /// `.overlineStyle()` so every label reads as one voice.
    public static let overline = BrandFont.ui(.medium, size: Size.secondary, relativeTo: .footnote)
    /// Kept at zero: sentence-case labels need no extra spacing.
    public static let overlineTracking: CGFloat = 0

    public static let button = BrandFont.ui(.semibold, size: Size.body, relativeTo: .headline)
    public static let buttonSmall = BrandFont.ui(.semibold, size: Size.secondary, relativeTo: .subheadline)

    // MARK: Numerals — tabular, so nothing jitters

    /// The probability on a market screen.
    public static let probabilityHero = BrandFont.display(.semibold, size: Size.figure, relativeTo: .largeTitle).monospacedDigit()
    public static let probabilityLarge = BrandFont.display(.semibold, size: Size.headline, relativeTo: .largeTitle).monospacedDigit()
    /// Probability in a feed row.
    public static let probability = BrandFont.ui(.semibold, size: Size.lead, relativeTo: .title3).monospacedDigit()
    public static let probabilitySmall = BrandFont.ui(.semibold, size: Size.secondary, relativeTo: .subheadline).monospacedDigit()

    public static let currencyLarge = BrandFont.display(.semibold, size: Size.figure, relativeTo: .largeTitle).monospacedDigit()
    /// The amount being traded: the one figure a trade sheet is about.
    public static let amountHero = BrandFont.display(.semibold, size: Size.figure, relativeTo: .largeTitle).monospacedDigit()
    public static let currency = BrandFont.ui(.semibold, size: Size.body, relativeTo: .headline).monospacedDigit()
    public static let currencySmall = BrandFont.ui(.medium, size: Size.secondary, relativeTo: .footnote).monospacedDigit()

    /// Order-book rows and other dense columns.
    public static let tabular = BrandFont.ui(.regular, size: Size.secondary, relativeTo: .footnote).monospacedDigit()
    public static let tabularMedium = BrandFont.ui(.medium, size: Size.secondary, relativeTo: .footnote).monospacedDigit()

    /// Tracking for display sizes. Large type set at its default spacing
    /// looks loose; pulling it in is what makes a headline feel designed.
    public static let displayTracking: CGFloat = -0.6
    public static let heroTracking: CGFloat = -1.6
}

// MARK: - Layout

public enum Layout {

    /// Every gap and inset in the app comes from here. `xxs` is only for
    /// lines of text stacked in one block; `xxxl` only for the space above
    /// an empty or error state.
    public enum Space {
        public static let xxs: CGFloat = 2
        public static let xs: CGFloat = 4
        public static let s: CGFloat = 8
        public static let m: CGFloat = 12
        public static let l: CGFloat = 16
        public static let xl: CGFloat = 24
        public static let xxl: CGFloat = 32
        public static let xxxl: CGFloat = 64
    }

    /// Radii follow iOS 26's rounder geometry, and nest: an inner radius is
    /// the outer one less the padding between them, so corners stay
    /// concentric the way Liquid Glass shapes do.
    public enum Radius {
        public static let small: CGFloat = 12
        public static let medium: CGFloat = 20
        /// Cards.
        public static let card: CGFloat = 26
        public static let large: CGFloat = 30
        /// Hero artwork and sheets.
        public static let xlarge: CGFloat = 36
        /// Market artwork in rows and cards.
        public static let art: CGFloat = 14
        public static let pill: CGFloat = 999
    }

    public enum Size {
        public static let minimumTapTarget: CGFloat = 44
        public static let iconButton: CGFloat = 44
        /// Market artwork in rows, cards and the trade sheet.
        public static let rowArt: CGFloat = 48
        /// Room below the last row. The system tab bar insets scroll views
        /// itself, so this is breathing room, not clearance.
        public static let tabBarClearance: CGFloat = 32
    }

    public static let gutter: CGFloat = 20
}

// MARK: - Motion

/// Apple's spring vocabulary, named for what each is for.
///
/// Springs, not curves, everywhere something moves in response to a touch:
/// a spring keeps the velocity of the gesture that started it, so an
/// interrupted animation turns smoothly instead of restarting.
public enum Motion {
    /// Layout changes and most transitions.
    public static let standard = Animation.smooth(duration: 0.35)
    /// Selection, toggles, small state changes.
    public static let quick = Animation.snappy(duration: 0.24)
    /// Brand moments — onboarding, a confirmed order — where motion is the point.
    public static let expressive = Animation.bouncy(duration: 0.55, extraBounce: 0.08)
    /// Numbers rolling to a new value.
    public static let value = Animation.smooth(duration: 0.3)
    public static let shimmer = Animation.linear(duration: 1.2).repeatForever(autoreverses: false)
    /// Moving between steps of a flow (edit → review → done).
    public static let phase = Animation.smooth(duration: 0.42)
    /// A press going down: immediate. Its release springs back with `release`.
    public static let press = Animation.snappy(duration: 0.12)
    /// A press letting go: a touch of overshoot, so a tap feels physical.
    public static let release = Animation.spring(response: 0.32, dampingFraction: 0.58)
}

// MARK: - Shared text treatments

extension View {
    /// The field and section label: Allo Text Medium 13, sentence case.
    /// Callers pick the colour.
    func overlineStyle() -> some View {
        font(Typography.overline).tracking(Typography.overlineTracking)
    }

    /// A number that rolls to its new value instead of jumping.
    ///
    /// `.contentTransition(.numericText())` only plays inside an animation;
    /// this pairs it with one, keyed to the value, so every call site gets
    /// the roll without remembering to drive it.
    func numericValue(_ value: Double) -> some View {
        contentTransition(.numericText(value: value))
            .animation(Motion.value, value: value)
    }

    /// The same roll for an optional or preformatted value. Without a plain
    /// number the digits can't know which way to roll, so they just roll.
    func numericValue<Value: Equatable>(_ value: Value) -> some View {
        contentTransition(.numericText())
            .animation(Motion.value, value: value)
    }
}
