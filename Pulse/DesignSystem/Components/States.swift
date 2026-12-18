import SwiftUI
import PulseCore

// MARK: - Loading

/// A shimmering placeholder block, tinted to the field it sits on.
struct SkeletonBlock: View {
    var width: CGFloat?
    var height: CGFloat
    var cornerRadius: CGFloat = Layout.Radius.small
    var ink: Color = Palette.ink

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(ink.opacity(0.08))
            .frame(width: width, height: height)
            .overlay {
                if !reduceMotion {
                    GeometryReader { geometry in
                        LinearGradient(
                            colors: [.clear, ink.opacity(0.07), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: geometry.size.width * 0.6)
                        .offset(x: phase * geometry.size.width * 1.6)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(Motion.shimmer) { phase = 1 }
            }
            .accessibilityHidden(true)
    }
}

/// Placeholder shaped like `EventRow`, so the layout does not jump when real
/// data lands.
struct EventRowSkeleton: View {
    var theme: Palette.Theme = Palette.brand

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(alignment: .center, spacing: Layout.Space.m) {
                SkeletonBlock(width: Layout.Size.rowArt, height: Layout.Size.rowArt, cornerRadius: Layout.Radius.art)
                VStack(alignment: .leading, spacing: Layout.Space.s) {
                    SkeletonBlock(height: 15)
                    SkeletonBlock(width: 140, height: 11)
                }
                Spacer(minLength: Layout.Space.s)
                SkeletonBlock(width: 52, height: 24)
            }
            SkeletonBlock(height: 14, cornerRadius: Layout.Radius.pill)
            HStack(spacing: Layout.Space.s) {
                SkeletonBlock(height: 44, cornerRadius: Layout.Radius.pill)
                SkeletonBlock(height: 44, cornerRadius: Layout.Radius.pill)
            }
        }
        .padding(Layout.Space.l)
        .surfaceCard()
    }
}

// MARK: - Mood glyph

/// How an outcome feels, as one symbol in a soft disc.
///
/// The mascot this replaces carried the feeling of a state so the words
/// could stay plain; a symbol with the right motion does the same job
/// without asking a dense trading app to host a character. Each mood has
/// one meaning and one movement, and holds still under Reduce Motion.
enum Mood {
    /// Nothing matched.
    case hmm
    /// Something failed.
    case oops
    /// Closed, or nothing happening.
    case zzz
    /// It worked.
    case yay
    /// Welcome; signed out.
    case hello

    var symbol: String {
        switch self {
        case .hmm: "magnifyingglass"
        case .oops: "exclamationmark.triangle.fill"
        case .zzz: "moon.zzz.fill"
        case .yay: "checkmark.seal.fill"
        case .hello: "hand.wave.fill"
        }
    }

    var tint: Color {
        switch self {
        case .hmm, .hello: Brand.accent
        case .oops: Palette.caution
        case .zzz: Brand.inkTertiary
        case .yay: Brand.yesInk
        }
    }
}

struct MoodGlyph: View {
    let mood: Mood
    var size: CGFloat = 88

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        Image(systemName: mood.symbol)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(mood.tint)
            .symbolRenderingMode(.hierarchical)
            .modifier(MoodMotion(mood: mood, active: appeared && !reduceMotion))
            .frame(width: size, height: size)
            .background(Circle().fill(mood.tint.opacity(0.12)))
            .overlay(Circle().strokeBorder(mood.tint.opacity(0.18), lineWidth: 1))
            .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
            .opacity(appeared || reduceMotion ? 1 : 0)
            .onAppear { withAnimation(Motion.expressive) { appeared = true } }
            .accessibilityHidden(true)
    }
}

private struct MoodMotion: ViewModifier {
    let mood: Mood
    let active: Bool

    func body(content: Content) -> some View {
        switch mood {
        case .oops: content.symbolEffect(.wiggle, value: active)
        case .zzz: content.symbolEffect(.breathe, options: .repeating, isActive: active)
        case .hello: content.symbolEffect(.wiggle.byLayer, value: active)
        case .yay, .hmm: content.symbolEffect(.bounce, value: active)
        }
    }
}

// MARK: - Empty and error states

/// A state view for "nothing here", "that failed" and "nothing matched".
///
/// The mood carries the feeling so the words can stay plain. Every state
/// offers an action or a reason. A dead end with no way forward is a bug,
/// not a design.
struct StateView: View {
    let icon: String
    let title: String
    let message: String
    var ink: Color = Brand.ink
    var actionTitle: String?
    var action: (() -> Void)?
    /// The outcome's feeling. Nil shows `icon` quietly instead, for states
    /// that are informational rather than an outcome ("sign in to see this").
    var mood: Mood? = nil

    var body: some View {
        VStack(spacing: Layout.Space.m) {
            if let mood {
                MoodGlyph(mood: mood)
                    .padding(.bottom, Layout.Space.xs)
            } else {
                Image(systemName: icon)
                    .font(.system(size: 34, weight: .regular))
                    .foregroundStyle(Brand.inkTertiary)
                    .padding(.bottom, Layout.Space.xs)
            }

            Text(title)
                .font(Typography.title2)
                .tracking(Typography.displayTracking)
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)

            Text(message)
                .font(Typography.callout)
                .foregroundStyle(Brand.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.prominent(Brand.accent, ink: Brand.onAccent, height: 48, fullWidth: false,
                                            font: Typography.buttonSmall))
                    .padding(.top, Layout.Space.s)
            }
        }
        .frame(maxWidth: 330)
        .padding(Layout.Space.xl)
        .frame(maxWidth: .infinity)
    }
}

extension StateView {
    static func error(
        _ message: String,
        ink: Color = Brand.ink,
        retry: @escaping () -> Void
    ) -> StateView {
        StateView(
            icon: "exclamationmark.triangle",
            title: "Something went wrong",
            message: message,
            ink: ink,
            actionTitle: "Try again",
            action: retry,
            mood: .oops
        )
    }

    static func noResults(query: String, ink: Color = Brand.ink) -> StateView {
        StateView(
            icon: "magnifyingglass",
            title: "No markets found",
            message: "Nothing matched \"\(query)\". Try a shorter or more general search.",
            ink: ink,
            mood: .hmm
        )
    }
}

// MARK: - Inline notice

/// A small message card that sits in the flow of a screen: a refresh that
/// failed while older data is still showing, a cancel that didn't go
/// through. The full-screen `StateView` is for when there is nothing else
/// to show; this is for when there is.
struct InlineNotice: View {
    enum Kind { case caution, error, info }

    let message: String
    var kind: Kind = .caution
    var actionTitle: String?
    var action: (() -> Void)?

    private var icon: String {
        switch kind {
        case .caution: "exclamationmark.triangle.fill"
        case .error: "exclamationmark.circle.fill"
        case .info: "info.circle.fill"
        }
    }

    private var tint: Color {
        switch kind {
        case .caution: Palette.caution
        case .error: Palette.danger
        case .info: Brand.inkTertiary
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: Layout.Space.s) {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(message)
                .font(Typography.footnote)
                .foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.text(Brand.accent))
            }
        }
        .padding(.horizontal, Layout.Space.m)
        .padding(.vertical, Layout.Space.xs)
        .frame(minHeight: Layout.Size.minimumTapTarget)
        .surfaceCard(radius: Layout.Radius.medium)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Stat tiles

/// A labelled figure.
struct StatTile: View {
    let label: String
    let value: String
    var caption: String?
    var ink: Color = Palette.ink
    var tint: Color?
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(label.uppercased())
                .overlineStyle()
                .foregroundStyle(Brand.inkTertiary)
                .lineLimit(1)

            Text(value)
                .font(Typography.currency)
                .foregroundStyle(tint ?? ink)
                .numericValue(value)
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            if let caption {
                Text(caption)
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

/// A section heading with an optional trailing action.
struct SectionHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var ink: Color = Palette.ink
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Typography.title2)
                    .tracking(Typography.displayTracking)
                    .foregroundStyle(ink)
                if let subtitle {
                    Text(subtitle)
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                }
            }
            Spacer()
            trailing()
        }
        .accessibilityAddTraits(.isHeader)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, ink: Color = Palette.ink) {
        self.init(title: title, subtitle: subtitle, ink: ink) { EmptyView() }
    }
}

// MARK: - Risk disclosure

/// A plain statement of what a prediction market is.
///
/// Shown before the first trade and in Settings. Deliberately unglamorous and
/// never paired with projected returns: this is the one place in the app that
/// must not persuade.
struct RiskNotice: View {
    var compact: Bool = false
    var ink: Color = Palette.ink

    var body: some View {
        HStack(alignment: .top, spacing: Layout.Space.s) {
            Image(systemName: "info.circle")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Brand.inkTertiary)
            Text(compact ? Self.shortText : Self.fullText)
                .font(Typography.caption)
                .foregroundStyle(Brand.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Layout.Space.m)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                .fill(Brand.cardSunken)
        )
    }

    static let shortText =
        "Prediction markets carry risk. Positions can lose their full value."

    static let fullText = """
        Prediction markets carry risk. A position can lose its entire value, \
        and prices are set by other traders rather than by any forecast. \
        Nothing here is financial advice, and availability depends on your \
        jurisdiction and account eligibility.
        """
}
