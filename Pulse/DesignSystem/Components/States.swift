import SwiftUI
import PulseCore

// MARK: - Loading

/// A shimmering placeholder block, tinted to the field it sits on.
struct SkeletonBlock: View {
    var width: CGFloat?
    /// Nil lets the caller size it, e.g. with an aspect ratio.
    var height: CGFloat?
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
                        // Scoped to the sheen alone. A repeating animation
                        // started with withAnimation in onAppear also
                        // animates the block's own position whenever the
                        // layout around it changes: placeholders drift.
                        .animation(Motion.shimmer, value: phase)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onAppear {
                guard !reduceMotion else { return }
                phase = 1
            }
            .accessibilityHidden(true)
    }
}

/// Placeholder shaped like a feed row, so the layout does not jump when
/// real data lands.
struct EventRowSkeleton: View {
    var theme: Palette.Theme = Palette.brand

    var body: some View {
        // The quiet row's shape: picture, two lines, one number.
        HStack(alignment: .center, spacing: Layout.Space.m) {
            SkeletonBlock(width: 44, height: 44, cornerRadius: 12)
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                SkeletonBlock(height: 15)
                SkeletonBlock(width: 140, height: 11)
            }
            Spacer(minLength: Layout.Space.s)
            SkeletonBlock(width: 44, height: 20)
        }
        .padding(.vertical, Layout.Space.m)
    }
}

// MARK: - Mood glyph

/// How an outcome feels, said by the Pulse mark itself.
///
/// The mark is a market split at its odds, so it answers the way a market
/// would: the split swings towards the ink side when an order goes through,
/// drops back and shakes when something fails, sits level at 50/50 and
/// breathes when nothing is happening, and leans, unsure, when nothing
/// matched. The same mark sits on the Home tab and opens the app, so a
/// state screen is never a stranger's icon. Each mood has one meaning and
/// one movement, and holds still under Reduce Motion.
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
    /// Nothing starred yet.
    case star

    /// Pip's pose for the mood.
    var pip: PipPose {
        switch self {
        case .hmm: .thinking
        case .oops: .oops
        case .zzz: .sleeping
        case .yay: .celebrate
        case .hello: .hello
        case .star: .starry
        }
    }

    /// Where the split settles: the resting mark is 0.62; higher is a
    /// win, lower a loss, 0.5 undecided.
    var split: CGFloat {
        switch self {
        case .yay: 0.84
        case .hello, .star: PulseMark.restingSplit
        case .hmm: 0.5
        case .zzz: 0.5
        case .oops: 0.3
        }
    }
}

struct MoodGlyph: View {
    let mood: Mood
    var size: CGFloat = 88

    @Environment(AppEnvironment.self) private var environment: AppEnvironment?

    var body: some View {
        if environment?.settings.showsPip ?? true {
            // Pip is drawn with room around him; a little larger keeps his
            // body the size the mark was.
            PipView(pose: mood.pip, size: size * 1.35)
                .frame(width: size, height: size)
        } else {
            MarkMoodGlyph(mood: mood, size: size)
        }
    }
}

/// The plain Pulse mark acting out a mood, for people who turned Pip off.
private struct MarkMoodGlyph: View {
    let mood: Mood
    var size: CGFloat = 88

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var beat = 0
    @State private var breathe = false

    var body: some View {
        // Read once, outside the animator's Sendable closures.
        let amplitude: Double = mood == .oops && !reduceMotion ? 1 : 0
        return PulseMark(size: size * 0.78, ink: Brand.ink, beat: beat,
                         split: appeared ? mood.split : PulseMark.restingSplit)
            .rotationEffect(.degrees(mood == .hmm && appeared && !reduceMotion ? -9 : 0), anchor: .bottom)
            .scaleEffect(x: 1, y: breathe ? 1.045 : 1, anchor: .bottom)
            .animation(breathe ? .easeInOut(duration: 2.6).repeatForever(autoreverses: true) : nil, value: breathe)
            // A failure shakes its head once, like a wrong password field.
            .keyframeAnimator(initialValue: 0.0, trigger: appeared) { content, x in
                content.offset(x: x)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(0, duration: 0.25)
                    CubicKeyframe(-7 * amplitude, duration: 0.07)
                    CubicKeyframe(6 * amplitude, duration: 0.08)
                    CubicKeyframe(-4 * amplitude, duration: 0.08)
                    CubicKeyframe(2 * amplitude, duration: 0.08)
                    CubicKeyframe(0, duration: 0.1)
                }
            }
            .frame(width: size, height: size)
            .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
            .opacity(appeared || reduceMotion ? 1 : 0)
            .onAppear {
                withAnimation(Motion.expressive) { appeared = true }
                guard !reduceMotion else { return }
                switch mood {
                case .yay, .hello:
                    Task {
                        try? await Task.sleep(for: .milliseconds(320))
                        beat += 1
                    }
                case .zzz, .star:
                    breathe = true
                case .oops, .hmm:
                    break
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Empty and error states

/// A state view for "nothing here", "that failed" and "nothing matched".
///
/// The mood carries the feeling so the words can stay plain. Every state
/// offers an action or a reason. A dead end with no way forward is a bug,
/// not a design.
/// Content replacing other content (placeholders to rows, rows to an
/// error) rises a few points into place as it fades in, instead of
/// snapping. The container animates the swap with
/// `.animation(Motion.standard, value: phase)`.
struct SwapIn: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(reduceMotion
            ? .opacity
            : .asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity))
    }
}

extension View {
    func swapsIn() -> some View { modifier(SwapIn()) }
}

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
                    .font(.system(size: 34, weight: .medium))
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

/// What went wrong, worded for the person: a heading, one sentence on what
/// to do, and an icon that says which kind of problem it is. Built from the
/// error itself, so "you're offline", "Polymarket is down" and "Pulse
/// couldn't read the reply" never collapse into one vague message.
struct ScreenProblem: Equatable {
    let title: String
    let message: String
    let icon: String
    /// Not the app going wrong (offline, nothing connected yet): calm, not alarmed.
    let isCalm: Bool

    init(title: String, message: String, icon: String, isCalm: Bool = false) {
        self.title = title
        self.message = message
        self.icon = icon
        self.isCalm = isCalm
    }

    init(_ error: Error, fallback: String) {
        guard let api = error as? APIError else {
            self.init(title: "Something went wrong", message: fallback, icon: "exclamationmark.triangle")
            return
        }
        let icon: String
        switch api {
        case .offline: icon = "wifi.slash"
        case .timedOut: icon = "clock.badge.exclamationmark"
        case .unreachable, .transport: icon = "antenna.radiowaves.left.and.right.slash"
        case .http(let status, _) where status >= 500: icon = "exclamationmark.icloud"
        case .decoding: icon = "doc.badge.ellipsis"
        case .unauthorized: icon = "key"
        case .rateLimited: icon = "hourglass"
        default: icon = "exclamationmark.triangle"
        }
        // The heading already says "You’re offline"; the line under it says
        // what to do rather than repeating it.
        self.init(title: api.userTitle,
                  message: api == .offline ? "Connect to Wi-Fi or mobile data, then try again." : api.userMessage,
                  icon: icon, isCalm: api == .offline)
    }
}

extension StateView {
    static func problem(
        _ problem: ScreenProblem,
        ink: Color = Brand.ink,
        actionTitle: String = "Try again",
        retry: (() -> Void)?
    ) -> StateView {
        StateView(
            icon: problem.icon,
            title: problem.title,
            message: problem.message,
            ink: ink,
            actionTitle: retry == nil ? nil : actionTitle,
            action: retry,
            mood: problem.isCalm ? nil : .oops
        )
    }

    static func error(
        _ message: String,
        ink: Color = Brand.ink,
        retry: @escaping () -> Void
    ) -> StateView {
        // Being offline isn't the app going wrong: say what it is, calmly.
        if message.hasPrefix("You’re offline") {
            return StateView(
                icon: "wifi.slash",
                title: "You’re offline",
                message: "Markets load again when you’re back online.",
                ink: ink,
                actionTitle: "Try again",
                action: retry,
                mood: .zzz
            )
        }
        return StateView(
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
        case .caution: "exclamationmark.triangle"
        case .error: "exclamationmark.circle"
        case .info: "info.circle"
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
                    .buttonStyle(.text(Brand.ink))
            }
        }
        .padding(.horizontal, Layout.Space.m)
        .padding(.vertical, Layout.Space.xs)
        .frame(minHeight: Layout.Size.minimumTapTarget)
        // A soft grey strip; only the small icon carries the warning colour.
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                .fill(Brand.card)
        )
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
        VStack(alignment: alignment, spacing: Layout.Space.xxs) {
            Text(label)
                .font(Typography.footnote)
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
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text(title)
                    .font(Typography.title3)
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
                .fill(Brand.card)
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
