import SwiftUI
import PulseCore

// MARK: - Glass button

/// The app's action button: a capsule of Liquid Glass.
///
/// Apple's rule for glass is that it belongs to controls, which float above
/// content, so every action in Pulse is glass and nothing that merely
/// displays information is. A `tint` makes it *prominent* glass — Buy Yes,
/// Buy No, the one primary action on a screen — and no tint leaves it clear
/// for secondary actions. Tint is meaning, never decoration: green is Yes,
/// red is No, ink is "go", and a screen has at most one of each.
///
/// Clear buttons are interactive glass, so their press is the system's own:
/// the capsule swells slightly under the finger and its highlight follows
/// the touch.
///
/// Prominent buttons are solid colour. Tinted glass takes its tone from
/// what is behind it, and on a phone, over a dark picture or under the
/// scroll edge's fade, a green Buy read as a grey, disabled one. A colour
/// that means Yes or No has to look the same everywhere, so it is
/// painted, and pressing it dips it slightly.
struct PulseButtonStyle: ButtonStyle {
    /// Prominent glass in this colour; nil for clear glass.
    var tint: Color?
    var ink: Color = .white
    /// A hairline round a tinted button, for pale tints on a busy page.
    var edge: Color?
    var height: CGFloat = 54
    var fullWidth: Bool = true
    var font: Font = Typography.button

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.pulseButtonIsLoading) private var isLoading
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Busy is not unavailable: a button showing its spinner keeps its glass.
    private var isActive: Bool { isEnabled || isLoading }

    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .font(font)
            .foregroundStyle(isActive ? ink : Brand.inkTertiary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, fullWidth ? Layout.Space.l : 20)
            .padding(.vertical, Layout.Space.s)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            // A minimum, not a fixed height, so large Dynamic Type sizes
            // grow the button instead of clipping its label.
            .frame(minHeight: height)
            .contentShape(Capsule())

        let pressed = configuration.isPressed
        return Group {
            if isActive, let tint {
                label
                    .background(Capsule().fill(tint))
                    .overlay {
                        if let edge { Capsule().strokeBorder(edge.opacity(0.28), lineWidth: 0.5) }
                    }
                    .brightness(pressed ? -0.06 : 0)
                    .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
                    .animation(pressed ? Motion.press : Motion.release, value: pressed)
            } else if isActive {
                label.glassEffect(glass, in: .capsule)
            } else {
                // Unavailable is a solid grey pill with a readable label.
                // Faded glass let whatever scrolled beneath show through it.
                label.background(Capsule().fill(Brand.cardSunken))
            }
        }
        .animation(Motion.quick, value: isActive)
    }

    private var glass: Glass {
        let base = Glass.regular.interactive(isEnabled)
        guard let tint else { return base }
        return base.tint(tint)
    }
}

private struct PulseButtonIsLoadingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var pulseButtonIsLoading: Bool {
        get { self[PulseButtonIsLoadingKey.self] }
        set { self[PulseButtonIsLoadingKey.self] = newValue }
    }
}

extension View {
    /// Marks a button as working: pair with `.disabled(busy)`, which still
    /// blocks taps, while the button keeps its full colour.
    func buttonLoading(_ isLoading: Bool) -> some View {
        environment(\.pulseButtonIsLoading, isLoading)
    }
}

extension ButtonStyle where Self == PulseButtonStyle {
    /// Glass tinted in `tint`.
    static func prominent(
        _ tint: Color,
        ink: Color = .white,
        height: CGFloat = 54,
        fullWidth: Bool = true,
        font: Font = Typography.button
    ) -> PulseButtonStyle {
        PulseButtonStyle(tint: tint, ink: ink, height: height, fullWidth: fullWidth, font: font)
    }

    /// Clear glass, for secondary actions.
    static func clearGlass(
        ink: Color = Brand.ink,
        height: CGFloat = 54,
        fullWidth: Bool = true,
        font: Font = Typography.button
    ) -> PulseButtonStyle {
        PulseButtonStyle(tint: nil, ink: ink, height: height, fullWidth: fullWidth, font: font)
    }

    /// Buy Yes.
    static var buyYes: PulseButtonStyle { .prominent(Brand.yes) }
    /// Buy No.
    static var buyNo: PulseButtonStyle { .prominent(Brand.no) }
    /// Buy Yes on a market page: a green wash with green words, so the
    /// pair sits quietly in the dock until the price, in ink, is read.
    static var washYes: PulseButtonStyle { PulseButtonStyle(tint: Brand.yesTint, ink: Brand.yesInk, edge: Brand.yesInk) }
    /// Buy No, the same in red.
    static var washNo: PulseButtonStyle { PulseButtonStyle(tint: Brand.noTint, ink: Brand.noInk, edge: Brand.noInk) }
    /// The one primary action on a screen.
    static var primary: PulseButtonStyle { .prominent(Brand.accent, ink: Brand.onAccent) }
}

// MARK: - Surfaces

private struct SurfaceCard: ViewModifier {
    var fill: Color
    var radius: CGFloat
    var clips: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .clipShape(clips ? AnyShape(shape) : AnyShape(Rectangle().inset(by: -1000)))
            .background(shape.fill(fill))
    }
}

extension View {
    /// A grouped panel: a soft grey tone, no border and no shadow. For
    /// forms and summaries, where grouping is the point; lists of rows sit
    /// on the page instead, divided by `DottedRule`.
    ///
    /// Content is never glass. Glass is the layer of controls floating
    /// above content; drawing cards in it too would leave nothing for the
    /// controls to float *over*, and stacked glass turns to fog. `clips`
    /// keeps a coloured band inside the rounded corners.
    func surfaceCard(
        fill: Color = Brand.card,
        radius: CGFloat = Layout.Radius.card,
        clips: Bool = false
    ) -> some View {
        modifier(SurfaceCard(fill: fill, radius: radius, clips: clips))
    }
}

// MARK: - Price tick

/// A probability that glows green or red for a moment when it moves.
///
/// Tabular figures (see `Typography`), so the digits never jitter as the
/// number changes, and it rolls rather than jumps.
struct PriceTick: View {
    let probability: Double
    var font: Font = Typography.probability
    var ink: Color = Brand.ink
    /// The figure to show, when it isn't simply `probability` rounded: the
    /// far side of a two-sided line, which must add up to 100% with its pair.
    var text: String? = nil

    @State private var flash: Color?

    var body: some View {
        Text(text ?? Format.probability(probability))
            .font(font)
            .foregroundStyle(ink)
            .contentTransition(.numericText(value: probability))
            .padding(.horizontal, Layout.Space.s)
            .padding(.vertical, Layout.Space.xxs)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(flash ?? .clear))
            // The flash reaches past the figure; the figure itself lines up
            // with the words under it.
            .padding(.horizontal, -Layout.Space.s)
            .animation(Motion.value, value: probability)
            .onChange(of: probability) { old, new in
                guard old != new else { return }
                flash = new > old ? Brand.yesTint : Brand.noTint
                withAnimation(.easeOut(duration: 0.9).delay(0.45)) { flash = nil }
            }
    }
}

/// "▲ 6" / "▼ 3": a change in percentage points.
struct ChangeChip: View {
    /// Change as a fraction (0.06 = 6 points).
    let change: Double
    var suffix: String? = nil
    /// A small capsule behind it, for chips sitting on artwork or colour.
    var filled: Bool = false

    private var points: Int { (change * 100).whole }
    private var rising: Bool { points >= 0 }

    var body: some View {
        let text = "\(rising ? "▲" : "▼") \(abs(points))" + (suffix.map { " \($0)" } ?? "")
        Text(text)
            .font(Typography.captionMedium.monospacedDigit())
            .foregroundStyle(filled ? .white : (rising ? Brand.yesInk : Brand.noInk))
            .padding(.horizontal, filled ? 9 : 0)
            .padding(.vertical, filled ? 3 : 0)
            .frame(minHeight: filled ? 24 : nil)
            .background(filled ? Capsule().fill(rising ? Brand.yes : Brand.no) : nil)
            .accessibilityLabel("\(rising ? "Up" : "Down") \(abs(points)) points" + (suffix.map { " \($0)" } ?? ""))
    }
}

