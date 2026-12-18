/// Onboarding's grounds: one solid pastel per step.
///
/// Solid rather than a gradient: a flat, quiet colour makes the type and
/// the few controls the whole picture, and changing colour from one step
/// to the next marks progress without decoration. Onboarding always draws
/// light, so these have no dark form.
///
/// Chosen to sit with the brand: lavender (ultraviolet, softened) to open,
/// then peach, sky and butter for the three lessons, and a calm oat for
/// the risks. None is green or red, which mean Yes and No. Every one keeps
/// `inkHex`, secondary ink and the light ultraviolet accent at 4.5:1 or
/// better (see `PastelTests`).
public enum Pastel {
    /// Welcome, interests, price, first call, before you trade.
    public static let hex: [String] = ["ECE8FF", "FFE8DA", "E1ECFF", "FFF1C7", "F1EDE6"]
    /// Text on a pastel: a violet-black that belongs to the brand.
    public static let inkHex = "17132B"
    /// Secondary text is `inkHex` at this opacity.
    public static let secondaryOpacity = 0.66
}
