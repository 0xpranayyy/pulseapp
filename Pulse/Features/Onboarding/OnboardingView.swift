import SwiftUI
import PulseCore

/// First-run onboarding.
///
/// Built on the pattern the best language apps use to get people from
/// install to their first small win before asking anything of them:
///
/// * **One question per screen**, with big answers you tap rather than read.
/// * **A progress bar**, not page dots: it says how much is left, so the
///   flow feels short.
/// * **Personal before abstract.** "What are you into?" comes second, and it
///   is not decoration: Home leads with those categories afterwards.
/// * **Do it, don't read it.** The price lesson is a slider you drag, and
///   the next screen asks you to make a call and answers right away — a
///   small win, celebrated, before any account exists.
/// * **Honest last.** The final screen says plainly that money can be lost.
///   Nothing persuades there.
///
/// No account is needed for any of it, and Skip is always one tap away.
struct OnboardingView: View {
    @HotReloadObserver private var hotReload
    let onFinish: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var step: Step = .welcome
    /// Which way the last move went, so pages slide the right way back.
    @State private var forward = true
    @State private var interests: Set<String> = []
    /// The lesson's example price, in dollars.
    @State private var price = 0.35
    /// The call made on the "first call" step: true for Yes.
    @State private var call: Bool?

    enum Step: Int, CaseIterable {
        case welcome, interests, price, firstCall, honest
    }

    private var haptics: Bool { environment.settings.hapticsEnabled }

    var body: some View {
        ZStack {
            BrandStage()

            VStack(spacing: 0) {
                topBar
                page
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                controls
            }
        }
        // The brand stage is always dark, so the flow is too, whatever the
        // system setting: white type and glass over ultraviolet.
        .environment(\.colorScheme, .dark)
        .animation(reduceMotion ? nil : Motion.phase, value: step)
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: Layout.Space.m) {
            CircleIconButton(
                systemName: "chevron.left",
                tint: .white,
                accessibilityLabel: "Back"
            ) { move(by: -1) }
            .opacity(step == .welcome ? 0 : 1)
            .disabled(step == .welcome)

            ProgressRail(progress: Double(step.rawValue) / Double(Step.allCases.count - 1))
                .opacity(step == .welcome ? 0 : 1)

            Button("Skip") { finish() }
                .buttonStyle(.text(.white.opacity(0.8), font: Typography.subheadlineMedium))
                .opacity(step == .honest ? 0 : 1)
                .disabled(step == .honest)
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
    }

    // MARK: Pages

    @ViewBuilder
    private var page: some View {
        Group {
            switch step {
            case .welcome: WelcomePage()
            case .interests: InterestsPage(selection: $interests, haptics: haptics)
            case .price: PricePage(price: $price, haptics: haptics)
            case .firstCall: FirstCallPage(price: price, call: $call, haptics: haptics)
            case .honest: HonestPage()
            }
        }
        .id(step)
        .transition(reduceMotion ? .opacity : .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
        ))
        .padding(.horizontal, Layout.gutter)
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: Layout.Space.m) {
            Button {
                if step == .honest {
                    finish()
                } else {
                    move(by: 1)
                }
            } label: {
                Text(primaryTitle)
                    .contentTransition(.opacity)
            }
            .buttonStyle(.prominent(.white, ink: Color(hex: "120A2E")))
            .disabled(!canContinue)

            Text(footnote)
                .font(Typography.caption)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                // Reserved whether or not it is filled, so the button does
                // not shift between steps.
                .frame(minHeight: 16)
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.m)
        .padding(.bottom, Layout.Space.s)
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: "Get started"
        case .interests: interests.isEmpty ? "Pick at least one" : "Continue"
        case .price: "Got it"
        case .firstCall: call == nil ? "Make a call" : "Continue"
        case .honest: "Start browsing"
        }
    }

    private var footnote: String {
        switch step {
        case .welcome: "Takes about a minute. No account needed."
        case .interests: interests.isEmpty ? " " : "\(interests.count) picked · Home leads with these"
        case .firstCall: "Just practice. Nothing is bought."
        case .honest: "You can browse every market without an account."
        case .price: " "
        }
    }

    private var canContinue: Bool {
        switch step {
        case .interests: !interests.isEmpty
        case .firstCall: call != nil
        default: true
        }
    }

    private func move(by delta: Int) {
        guard let next = Step(rawValue: step.rawValue + delta) else { return }
        forward = delta > 0
        if delta > 0 { Haptics.selection(enabled: haptics) }
        saveInterests()
        step = next
    }

    private func finish() {
        saveInterests()
        Haptics.success(enabled: haptics)
        onFinish()
    }

    /// Kept in the order categories appear in Explore, not the order tapped.
    private func saveInterests() {
        environment.settings.interests = ExploreViewModel.Category.interests
            .map(\.id)
            .filter { interests.contains($0) }
    }
}

// MARK: - Progress rail

/// A thick, rounded progress bar that fills with light.
private struct ProgressRail: View {
    let progress: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule()
                    .fill(LinearGradient(colors: [.white, Color(hex: "C9BEFF")],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(14, geometry.size.width * progress))
                    .shadow(color: Color(hex: "8A76FF").opacity(0.8), radius: 8)
            }
        }
        .frame(height: 10)
        .animation(Motion.expressive, value: progress)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int((progress * 100).rounded())) percent")
    }
}

// MARK: - Page scaffolding

/// Headline and body, set large and left-aligned, the way an editorial page
/// opens: one clear statement, then the detail.
private struct PageHeading: View {
    let eyebrow: String?
    let title: String
    let message: String

    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            if let eyebrow {
                Text(eyebrow.uppercased())
                    .overlineStyle()
                    .foregroundStyle(Color(hex: "C9BEFF"))
                    .reveal(shown, delay: 0)
            }
            Text(title)
                .font(Typography.hero)
                .tracking(Typography.heroTracking)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .reveal(shown, delay: 0.06)
            Text(message)
                .font(BrandFont.ui(.regular, size: 17, relativeTo: .body))
                .foregroundStyle(.white.opacity(0.78))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .reveal(shown, delay: 0.12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { shown = true }
    }
}

private extension View {
    /// Fades and lifts an element into place after a short delay. The delays
    /// are under a fifth of a second apart: a sense of order, not a
    /// performance to sit through.
    func reveal(_ shown: Bool, delay: Double) -> some View {
        modifier(Reveal(shown: shown, delay: delay))
    }
}

private struct Reveal: ViewModifier {
    let shown: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .blur(radius: shown || reduceMotion ? 0 : 6)
            .animation(reduceMotion ? nil : Motion.standard.delay(delay), value: shown)
    }
}

// MARK: - 1 · Welcome

private struct WelcomePage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.xl) {
            Spacer(minLength: Layout.Space.xxl)
            PulseWordmark(size: 52)
            Spacer(minLength: Layout.Space.xl)
            PageHeading(
                eyebrow: nil,
                title: "Trade what you think will happen.",
                message: "Elections, sport, crypto, the news. Every price is set by people putting money behind what they believe."
            )
        }
    }
}

// MARK: - 2 · Interests

private struct InterestsPage: View {
    @Binding var selection: Set<String>
    let haptics: Bool

    private let columns = [GridItem(.flexible(), spacing: Layout.Space.m),
                           GridItem(.flexible(), spacing: Layout.Space.m)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                PageHeading(
                    eyebrow: "Step 1 of 4",
                    title: "What are you into?",
                    message: "Pick a few. Home will lead with them."
                )
                LazyVGrid(columns: columns, spacing: Layout.Space.m) {
                    ForEach(ExploreViewModel.Category.interests) { category in
                        InterestTile(
                            category: category,
                            isSelected: selection.contains(category.id)
                        ) {
                            if selection.contains(category.id) {
                                selection.remove(category.id)
                            } else {
                                selection.insert(category.id)
                            }
                            Haptics.selection(enabled: haptics)
                        }
                    }
                }
            }
            .padding(.top, Layout.Space.xl)
            .padding(.bottom, Layout.Space.l)
        }
        .scrollIndicators(.hidden)
    }
}

/// A big answer you tap. Selected, it fills with the category's colour and
/// a check springs in.
private struct InterestTile: View {
    let category: ExploreViewModel.Category
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Layout.Space.m) {
                Image(systemName: category.icon)
                    .font(.system(size: 20, weight: .semibold))
                    .symbolEffect(.bounce, value: isSelected)
                    .frame(width: 28)
                Text(category.title)
                    .font(Typography.headline)
                Spacer(minLength: 0)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .opacity(isSelected ? 1 : 0)
                    .scaleEffect(isSelected ? 1 : 0.4)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, Layout.Space.l)
            .frame(minHeight: 64)
            .contentShape(RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .glassEffect(
            isSelected
                ? .regular.tint(Brand.fill(category.marketCategory).opacity(0.85)).interactive()
                : .regular.interactive(),
            in: .rect(cornerRadius: Layout.Radius.medium)
        )
        .animation(Motion.expressive, value: isSelected)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : [.isButton])
    }
}

// MARK: - 3 · Price is probability

/// Drag the price and watch what a share costs and pays.
private struct PricePage: View {
    @Binding var price: Double
    let haptics: Bool

    private var cents: Int { Int((price * 100).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.xl) {
            PageHeading(
                eyebrow: "Step 2 of 4",
                title: "Price is probability.",
                message: "\(cents)¢ means the market puts it at \(cents)%. Drag to see what a share costs, and what it pays."
            )
            .padding(.top, Layout.Space.xl)

            VStack(alignment: .leading, spacing: Layout.Space.l) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Will it rain tomorrow?")
                        .font(Typography.headline)
                    Spacer()
                    Text("Example")
                        .font(Typography.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }

                Text("\(cents)%")
                    .font(Typography.probabilityHero)
                    .tracking(Typography.heroTracking)
                    .contentTransition(.numericText(value: price))
                    .animation(Motion.value, value: cents)

                PriceDial(price: $price, haptics: haptics)

                HStack(spacing: Layout.Space.l) {
                    figure("Yes costs", Format.cents(price))
                    figure("Pays if right", "$1.00")
                    figure("Gain", Format.cents(1 - price), tint: Color(hex: "4ADE80"))
                }
            }
            .foregroundStyle(.white)
            .padding(Layout.Space.l)
            .glassEffect(.regular, in: .rect(cornerRadius: Layout.Radius.large))
        }
    }

    private func figure(_ label: String, _ value: String, tint: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .overlineStyle()
                .foregroundStyle(.white.opacity(0.6))
            Text(value)
                .font(Typography.currency)
                .foregroundStyle(tint)
                .contentTransition(.numericText())
                .animation(Motion.value, value: value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The tug from the app, made draggable: the knot is the price.
private struct PriceDial: View {
    @Binding var price: Double
    let haptics: Bool

    var body: some View {
        GeometryReader { geometry in
            TugBar(probability: price, size: .header)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let raw = value.location.x / max(1, geometry.size.width)
                            let snapped = (min(0.95, max(0.05, raw)) * 100).rounded() / 100
                            if snapped != price {
                                price = snapped
                                if Int(snapped * 100) % 5 == 0 { Haptics.selection(enabled: haptics) }
                            }
                        }
                )
        }
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel("Example price")
        .accessibilityValue(Format.cents(price))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: price = min(0.95, price + 0.05)
            case .decrement: price = max(0.05, price - 0.05)
            @unknown default: break
            }
        }
    }
}

// MARK: - 4 · First call

/// Make a call and get an answer straight away: the small win.
private struct FirstCallPage: View {
    let price: Double
    @Binding var call: Bool?
    let haptics: Bool

    @State private var celebrate = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.xl) {
            PageHeading(
                eyebrow: "Step 3 of 4",
                title: "Make your first call.",
                message: "Same example. Tap the side you'd back."
            )
            .padding(.top, Layout.Space.xl)

            VStack(alignment: .leading, spacing: Layout.Space.l) {
                Text("Will it rain tomorrow?")
                    .font(Typography.title3)
                TugBar(probability: price, size: .card)
                OutcomePills(yesLabel: "Yes", noLabel: "No", yesProbability: price) { isYes in
                    withAnimation(Motion.expressive) { call = isYes }
                    celebrate += 1
                    Haptics.success(enabled: haptics)
                }
            }
            .foregroundStyle(.white)
            .padding(Layout.Space.l)
            .glassEffect(.regular, in: .rect(cornerRadius: Layout.Radius.large))

            if let call {
                feedback(isYes: call)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private func feedback(isYes: Bool) -> some View {
        let cost = isYes ? price : 1 - price
        return HStack(alignment: .top, spacing: Layout.Space.m) {
            Image(systemName: "sparkles")
                .font(.system(size: 22, weight: .semibold))
                .symbolEffect(.bounce, value: celebrate)
            VStack(alignment: .leading, spacing: Layout.Space.xs) {
                Text("Nice call.")
                    .font(Typography.title2)
                    .tracking(Typography.displayTracking)
                Text("You'd pay \(Format.cents(cost)) a share. If \(isYes ? "it rains" : "it stays dry"), each one pays $1.00 — \(Format.cents(1 - cost)) more than it cost. If not, it pays nothing.")
                    .font(Typography.callout)
                    .opacity(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .padding(Layout.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(isYes ? Brand.yes.opacity(0.6) : Brand.no.opacity(0.6)),
                     in: .rect(cornerRadius: Layout.Radius.large))
    }
}

// MARK: - 5 · Honest

private struct HonestPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.xl) {
            PageHeading(
                eyebrow: "Step 4 of 4",
                title: "One honest thing.",
                message: "This is real money, and it can be lost."
            )
            .padding(.top, Layout.Space.xl)

            VStack(alignment: .leading, spacing: 0) {
                point("arrow.down.to.line", "A position can go to zero.")
                Divider().overlay(.white.opacity(0.12))
                point("person.2", "Prices are other traders' opinions, not a forecast.")
                Divider().overlay(.white.opacity(0.12))
                point("text.badge.xmark", "Nothing in Pulse is financial advice.")
            }
            .padding(.horizontal, Layout.Space.l)
            .glassEffect(.regular, in: .rect(cornerRadius: Layout.Radius.large))
        }
    }

    private func point(_ icon: String, _ text: String) -> some View {
        HStack(spacing: Layout.Space.m) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color(hex: "C9BEFF"))
                .frame(width: 28)
            Text(text)
                .font(Typography.bodyMedium)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, Layout.Space.l)
    }
}
