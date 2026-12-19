import SwiftUI
import UIKit
import PulseCore

/// First-run onboarding.
///
/// Built on the pattern the best language apps use to get people from
/// install to a first small win before asking anything of them:
///
/// * **One idea per screen**, with big answers you tap rather than read.
/// * **A progress bar**, not page dots: it says how much is left, so the
///   flow feels short.
/// * **Real from the first second.** The welcome shows markets trading on
///   Polymarket right now, not an illustration of one.
/// * **Personal before abstract.** "What are you into?" comes early, and it
///   is not decoration: Home leads with those categories afterwards.
/// * **Do it, don't read it.** The price lesson is a bar you drag, and the
///   next screen has you make a call and shows, in dollars, what it would
///   mean either way — a small win before any account exists.
/// * **Honest last, and never skipped.** Skip jumps to the risks rather
///   than past them; the last button says "I understand", not "Let's go".
///
/// **Look.** Quiet, like the rest of Pulse: black type on a white page,
/// the mark at the start, grey panels where something needs grouping, and
/// colour only where it means Yes or No. Progress is the rail at the top;
/// nothing decorative competes with the type. Only the controls are glass.
/// Always light, whatever the system setting.
///
/// **Feel.** Haptics are choreographed with what is on screen: a heartbeat
/// with the wordmark's first beat, detents under the finger on the price
/// bar, a celebration for the first call, and a rising swell at the end.
/// Each is in the shared vocabulary (`Haptics`) and respects the Profile
/// setting.
struct OnboardingView: View {
    @HotReloadObserver private var hotReload
    let onFinish: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var step: Step = ScreenshotRoute.onboardingStep.flatMap(Step.init(rawValue:)) ?? .welcome
    /// Which way the last move went, so pages slide the right way back.
    @State private var forward = true
    @State private var interests: Set<String> = []
    /// The lesson's example price, in dollars.
    @State private var price = 0.35
    /// The call made on the "first call" step: true for Yes.
    @State private var call: Bool?
    /// The practice stake on the "first call" step, in dollars.
    @State private var stake = 10.0
    /// Markets trading now, for the welcome. Empty until loaded, and empty
    /// for good if loading fails: nothing stands in for real data.
    @State private var liveEvents: [Event] = []

    enum Step: Int, CaseIterable {
        case welcome, interests, price, firstCall, honest
    }

    private var haptics: Bool { environment.settings.hapticsEnabled }
    private var progress: Double { Double(step.rawValue) / Double(Step.allCases.count - 1) }

    var body: some View {
        ZStack {
            Ground.page
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                page
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                controls
            }
        }
        .foregroundStyle(Ground.ink)
        // A first impression is drawn light whatever the system says
        // (PulseApp also lightens the status bar while it shows).
        .environment(\.colorScheme, .light)
        .animation(reduceMotion ? nil : Motion.phase, value: step)
        .task { await loadLiveMarkets() }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: Layout.Space.m) {
            CircleIconButton(
                systemName: "chevron.left",
                tint: Ground.ink,
                accessibilityLabel: "Back"
            ) { move(to: Step(rawValue: step.rawValue - 1)) }
            .opacity(step == .welcome ? 0 : 1)
            .disabled(step == .welcome)
            .accessibilityHidden(step == .welcome)

            ProgressRail(progress: progress)
                .opacity(step == .welcome ? 0 : 1)
                .accessibilityHidden(step == .welcome)

            // Skip goes to the risks, not past them.
            Button("Skip") { move(to: .honest) }
                .buttonStyle(.text(Ground.inkSecondary, font: Typography.subheadlineMedium))
                .opacity(step == .honest ? 0 : 1)
                .disabled(step == .honest)
                .accessibilityHidden(step == .honest)
                .accessibilityHint("Goes to the last step")
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
        .animation(Motion.standard, value: step)
    }

    // MARK: Pages

    @ViewBuilder
    private var page: some View {
        Group {
            switch step {
            case .welcome:
                WelcomePage(events: liveEvents, haptics: haptics)
            case .interests:
                InterestsPage(selection: $interests, haptics: haptics)
            case .price:
                PricePage(price: $price, haptics: haptics)
            case .firstCall:
                FirstCallPage(price: price, call: $call, stake: $stake, haptics: haptics)
            case .honest:
                HonestPage()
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
                    move(to: Step(rawValue: step.rawValue + 1))
                }
            } label: {
                Text(primaryTitle)
                    .contentTransition(.interpolate)
                    .animation(Motion.quick, value: primaryTitle)
            }
            // The darkest thing on the page: "go".
            .buttonStyle(.primary)
            .disabled(!canContinue)

            Text(footnote)
                .font(Typography.caption)
                .foregroundStyle(Ground.inkSecondary)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .animation(Motion.quick, value: footnote)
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
        case .price: "Next"
        case .firstCall: call == nil ? "Make a call first" : "Continue"
        case .honest: "I understand"
        }
    }

    private var footnote: String {
        switch step {
        case .welcome: "About a minute. No account needed to look around."
        case .interests: interests.isEmpty ? " " : "\(interests.count) picked. Home will lead with \(interests.count == 1 ? "it" : "these")."
        case .price: " "
        case .firstCall: "Practice only. Nothing is bought."
        case .honest: "Browsing every market needs no account."
        }
    }

    private var canContinue: Bool {
        switch step {
        case .interests: !interests.isEmpty
        case .firstCall: call != nil
        default: true
        }
    }

    private func move(to next: Step?) {
        guard let next, next != step else { return }
        forward = next.rawValue > step.rawValue
        if forward {
            Haptics.step(progress: Double(next.rawValue) / Double(Step.allCases.count - 1), enabled: haptics)
        } else {
            Haptics.back(enabled: haptics)
        }
        saveInterests()
        step = next
        // VoiceOver starts the new page from its top.
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    private func finish() {
        saveInterests()
        Haptics.arrive(enabled: haptics)
        onFinish()
    }

    /// Kept in the order categories appear in Explore, not the order tapped.
    private func saveInterests() {
        environment.settings.interests = ExploreViewModel.Category.interests
            .map(\.id)
            .filter { interests.contains($0) }
    }

    /// The most-traded open markets with a live price, for the welcome.
    private func loadLiveMarkets() async {
        guard liveEvents.isEmpty else { return }
        let events = (try? await environment.gamma.events(limit: 24, sort: .volume24hr)) ?? []
        let usable = events.filter { event in
            guard let p = event.primaryMarket?.yesProbability else { return false }
            // A question still in play reads better than a foregone one.
            return p >= 0.03 && p <= 0.97
        }
        withAnimation(Motion.standard) { liveEvents = Array(usable.prefix(12)) }
    }
}

// MARK: - Ground

/// Onboarding's colours: the white page, the ink on it, and the grey of a
/// panel. Always the light values, since the flow is always light.
private enum Ground {
    static let page = Color.white
    static let panel = Color(hex: "F5F5F7")
    static let ink = Color(hex: "111113")
    static let inkSecondary = Color(hex: "5C5C64")
    /// Rules, ticks and unselected fills: structure, never text.
    static let faint = ink.opacity(0.08)
}

// MARK: - Progress rail

/// A rounded progress bar that fills with ink.
private struct ProgressRail: View {
    let progress: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Ground.faint)
                Capsule()
                    .fill(Brand.accent)
                    .frame(width: max(8, geometry.size.width * progress))
            }
        }
        .frame(height: 8)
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

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            if let eyebrow {
                Text(eyebrow)
                    .overlineStyle()
                    .foregroundStyle(Brand.accent)
                    .reveal(shown, delay: 0)
            }
            Text(title)
                .font(Typography.hero)
                .tracking(Typography.heroTracking)
                .foregroundStyle(Ground.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .reveal(shown, delay: 0.06)
            Text(message)
                .font(Typography.body)
                .foregroundStyle(Ground.inkSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .reveal(shown, delay: 0.12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { shown = true }
    }
}

/// A page's content in a scroll view that only scrolls when it has to:
/// at large Dynamic Type sizes or on a small phone, nothing is clipped.
private struct PageScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            content()
                .padding(.top, Layout.Space.xl)
                .padding(.bottom, Layout.Space.l)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }
}

private extension View {
    /// Fades and lifts an element into place after a short delay. The delays
    /// are under a fifth of a second apart: a sense of order, not a
    /// performance to sit through.
    func reveal(_ shown: Bool, delay: Double) -> some View {
        modifier(Reveal(shown: shown, delay: delay))
    }

    /// The panel a lesson sits in: content, so a solid grey tone, no glass.
    func lessonCard() -> some View {
        self
            .padding(Layout.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceCard(fill: Ground.panel, radius: Layout.Radius.large)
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
    let events: [Event]
    let haptics: Bool

    @State private var heartbeatPlayed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: Layout.Space.l)

            // The heartbeat is felt once, on the mark's first beat.
            PulseWordmark(size: 52, ink: Ground.ink) { beat in
                guard beat == 1, !heartbeatPlayed else { return }
                heartbeatPlayed = true
                Haptics.heartbeat(enabled: haptics)
            }

            Spacer(minLength: Layout.Space.xl)

            if !events.isEmpty {
                LiveMarkets(events: events)
                    .transition(.opacity)
                Spacer(minLength: Layout.Space.xl)
            }

            PageHeading(
                eyebrow: nil,
                title: "Trade what you think will happen.",
                message: "Elections, sport, crypto, the news. Every price is set by people putting money behind what they believe."
            )
            .padding(.bottom, Layout.Space.l)
        }
    }
}

/// Markets trading right now, drifting past in two rows.
///
/// Content, not controls, so the chips are solid grey, not glass. Under
/// Reduce Motion the rows hold still and scroll by hand.
private struct LiveMarkets: View {
    let events: [Event]

    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var rows: ([Event], [Event]) {
        let first = events.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
        let second = events.enumerated().filter { !$0.offset.isMultiple(of: 2) }.map(\.element)
        return (first, second)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(spacing: Layout.Space.s) {
                // Live in ink: green is kept for Yes.
                Circle()
                    .fill(Brand.accent)
                    .frame(width: 7, height: 7)
                    .background(
                        Circle()
                            .fill(Brand.accent.opacity(0.4))
                            .scaleEffect(pulse && !reduceMotion ? 2.6 : 1)
                            .opacity(pulse && !reduceMotion ? 0 : 1)
                            .animation(pulse ? .easeOut(duration: 1.6).repeatForever(autoreverses: false) : nil, value: pulse)
                    )
                Text("Live on Polymarket")
                    .overlineStyle()
                    .foregroundStyle(Ground.inkSecondary)
            }
            .onAppear { pulse = true }

            VStack(spacing: Layout.Space.s) {
                Marquee(speed: 22) { chips(rows.0) }
                Marquee(speed: 16, reversed: true) { chips(rows.1) }
            }
            // Bleeds to the screen edges, fading out at both.
            .padding(.horizontal, -Layout.gutter)
            .mask(
                LinearGradient(
                    stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                            .init(color: .black, location: 0.92), .init(color: .clear, location: 1)],
                    startPoint: .leading, endPoint: .trailing
                )
                .padding(.horizontal, -Layout.gutter)
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Live on Polymarket")
        .accessibilityValue(events.prefix(3).map(spokenSummary).joined(separator: ". "))
    }

    private func chips(_ events: [Event]) -> some View {
        HStack(spacing: Layout.Space.s) {
            ForEach(events, id: \.id) { event in
                MarketChip(event: event)
            }
        }
    }

    private func spokenSummary(_ event: Event) -> String {
        let market = event.primaryMarket
        let name = event.isMultiOutcome ? "\(market?.displayTitle ?? ""), \(event.displayTitle)" : event.displayTitle
        return "\(name), \(Format.probability(market?.yesProbability))"
    }
}

private struct MarketChip: View {
    let event: Event

    var body: some View {
        let market = event.primaryMarket
        HStack(spacing: Layout.Space.s) {
            Circle()
                .fill(Ground.inkSecondary)
                .frame(width: 6, height: 6)
            if event.isMultiOutcome, let leader = market?.displayTitle {
                // The front-runner, then the question it leads.
                Text(leader)
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Ground.ink)
                    .lineLimit(1)
                Text(event.displayTitle)
                    .font(Typography.subheadline)
                    .foregroundStyle(Ground.inkSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: 150, alignment: .leading)
            } else {
                Text(event.displayTitle)
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Ground.ink)
                    .lineLimit(1)
                    .frame(maxWidth: 210, alignment: .leading)
            }
            Text(Format.probability(market?.yesProbability))
                .font(Typography.probabilitySmall)
                .foregroundStyle(Ground.ink)
        }
        .padding(.horizontal, Layout.Space.m)
        .frame(height: 38)
        .background(Capsule().fill(Ground.panel))
        .fixedSize()
    }
}

/// Content drifting sideways forever: two copies side by side, the pair
/// shifted by exactly one copy's width so the seam never shows.
private struct Marquee<Content: View>: View {
    /// Points per second.
    var speed: Double
    var reversed = false
    @ViewBuilder let content: () -> Content

    @State private var copyWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let gap = Layout.Space.s

    var body: some View {
        if reduceMotion {
            ScrollView(.horizontal) {
                content().padding(.horizontal, Layout.gutter)
            }
            .scrollIndicators(.hidden)
        } else {
            TimelineView(.animation(paused: copyWidth == 0)) { timeline in
                let travel = copyWidth > 0
                    ? CGFloat((timeline.date.timeIntervalSinceReferenceDate * speed)
                        .truncatingRemainder(dividingBy: Double(copyWidth)))
                    : 0
                HStack(spacing: gap) {
                    content()
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                            copyWidth = width + gap
                        }
                    content()
                }
                .fixedSize()
                .offset(x: reversed ? travel - copyWidth : -travel)
            }
            // minWidth 0 makes the frame take the width it is offered. With
            // maxWidth alone it took the row's full, several-screens width,
            // and the whole welcome page grew to match: the mark and heading
            // slid off-screen and the button ran past both edges.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            .allowsHitTesting(false)
        }
    }
}

// MARK: - 2 · Interests

private struct InterestsPage: View {
    @Binding var selection: Set<String>
    let haptics: Bool

    @State private var shown = false

    private let columns = [GridItem(.flexible(), spacing: Layout.Space.m),
                           GridItem(.flexible(), spacing: Layout.Space.m)]

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                PageHeading(
                    eyebrow: "Step 1 of 4",
                    title: "What are you into?",
                    message: "Pick as many as you like. Home will lead with them."
                )
                LazyVGrid(columns: columns, spacing: Layout.Space.m) {
                    ForEach(Array(ExploreViewModel.Category.interests.enumerated()), id: \.element.id) { index, category in
                        InterestTile(
                            category: category,
                            isSelected: selection.contains(category.id)
                        ) {
                            let isOn = !selection.contains(category.id)
                            withAnimation(Motion.expressive) {
                                if isOn {
                                    selection.insert(category.id)
                                } else {
                                    selection.remove(category.id)
                                }
                            }
                            Haptics.toggle(isOn, enabled: haptics)
                        }
                        // The tiles arrive in reading order, just after the
                        // heading.
                        .reveal(shown, delay: 0.16 + Double(index) * 0.03)
                    }
                }
            }
        }
        .onAppear { shown = true }
    }
}

/// A big answer you tap. Unselected, a white tile with the category's icon
/// in its colour; selected, it fills with the category's deep shade and the
/// empty ring becomes a check.
private struct InterestTile: View {
    let category: ExploreViewModel.Category
    let isSelected: Bool
    let action: () -> Void

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Layout.Space.m) {
                Image(systemName: category.icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(isSelected ? .white : Ground.ink)
                    .symbolEffect(.bounce, value: isSelected)
                    .frame(width: 28)
                Text(category.title)
                    .font(Typography.headline)
                    .foregroundStyle(isSelected ? .white : Ground.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isSelected ? .white : Ground.ink.opacity(0.25))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, Layout.Space.l)
            .frame(minHeight: 64)
            .background(shape.fill(isSelected ? Ground.ink : Ground.panel))
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle())
        .animation(Motion.expressive, value: isSelected)
        .accessibilityLabel(category.title)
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
        PageScroll {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                PageHeading(
                    eyebrow: "Step 2 of 4",
                    title: "Price is probability.",
                    message: "A Yes share at \(cents)¢ means traders put the chance at about \(cents)%. Drag the bar to try another price."
                )

                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Will it rain tomorrow?")
                            .font(Typography.headline)
                        Spacer()
                        Text("Example")
                            .overlineStyle()
                            .foregroundStyle(Ground.inkSecondary)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: Layout.Space.s) {
                        Text("\(cents)%")
                            .font(Typography.probabilityHero)
                            .tracking(Typography.heroTracking)
                            .contentTransition(.numericText(value: price))
                            .animation(Motion.value, value: cents)
                        Text("chance of rain")
                            .font(Typography.subheadlineMedium)
                            .foregroundStyle(Ground.inkSecondary)
                    }

                    PriceDial(price: $price, haptics: haptics)

                    DottedRule()

                    HStack(alignment: .top, spacing: Layout.Space.m) {
                        figure("A Yes share", Format.cents(price))
                        figure("Pays if it rains", "$1.00")
                        figure("Profit a share", Format.cents(1 - price), tint: Brand.yesInk)
                    }
                }
                .lessonCard()

                Label("Yes and No add up to about $1, since one of them pays out. Fees aren't shown here.",
                      systemImage: "info.circle")
                    .font(Typography.footnote)
                    .foregroundStyle(Ground.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func figure(_ label: String, _ value: String, tint: Color = Ground.ink) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xxs) {
            Text(label)
                .overlineStyle()
                .foregroundStyle(Ground.inkSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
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
///
/// Felt as well as seen: a light detent at every cent (rate-limited so a
/// fast drag is texture, not buzz), a firm one at every ten cents, and a
/// stop at either end of the travel.
private struct PriceDial: View {
    @Binding var price: Double
    let haptics: Bool

    @State private var isDragging = false

    private let range = 0.05...0.95
    private let knot: CGFloat = 28

    var body: some View {
        VStack(spacing: Layout.Space.s) {
            GeometryReader { geometry in
                let width = geometry.size.width
                let x = width * price

                ZStack(alignment: .leading) {
                    // Yes on the left, No on the right, split at the price.
                    HStack(spacing: Layout.Space.xxs) {
                        Capsule().fill(Brand.yes).frame(width: max(0, x - 1.5))
                        Capsule().fill(Brand.no)
                    }
                    .frame(height: 12)

                    // Marks at every ten cents: where the firm detents are.
                    ForEach(1..<10, id: \.self) { mark in
                        Capsule()
                            .fill(Ground.ink.opacity(mark == 5 ? 0.35 : 0.16))
                            .frame(width: 2, height: mark == 5 ? 10 : 6)
                            .offset(x: width * Double(mark) / 10 - 1, y: 15)
                    }

                    Circle()
                        .fill(.white)
                        .frame(width: knot, height: knot)
                        .overlay(Circle().strokeBorder(Ground.ink.opacity(0.12), lineWidth: 1))
                        .shadow(color: Ground.ink.opacity(0.22), radius: isDragging ? 8 : 4, y: 2)
                        .scaleEffect(isDragging ? 1.18 : 1)
                        .offset(x: x - knot / 2)
                        .animation(Motion.quick, value: isDragging)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isDragging {
                                isDragging = true
                                Haptics.selection(enabled: haptics)
                            }
                            set(value.location.x / max(1, width))
                        }
                        .onEnded { _ in isDragging = false }
                )
            }
            .frame(height: 48)

            HStack {
                Text("Yes \(Format.cents(price))")
                    .foregroundStyle(Brand.yesInk)
                Spacer()
                Text("No \(Format.cents(1 - price))")
                    .foregroundStyle(Brand.noInk)
            }
            .font(Typography.subheadlineMedium.monospacedDigit())
            .contentTransition(.numericText())
            .animation(Motion.value, value: price)
        }
        .accessibilityElement()
        .accessibilityLabel("Example price")
        .accessibilityValue("Yes \(Format.cents(price)), No \(Format.cents(1 - price))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(price + 0.05)
            case .decrement: set(price - 0.05)
            @unknown default: break
            }
        }
    }

    /// Snaps to the cent, clamps to the travel, and plays the detent for
    /// whatever mark was reached or crossed.
    private func set(_ raw: Double) {
        let clamped = min(range.upperBound, max(range.lowerBound, raw))
        let next = (clamped * 100).rounded() / 100
        guard next != price else { return }

        let old = Int((price * 100).rounded())
        let new = Int((next * 100).rounded())
        price = next

        if new == Int((range.lowerBound * 100).rounded()) || new == Int((range.upperBound * 100).rounded()) {
            Haptics.detent(.stop, enabled: haptics)
        } else if old / 10 != new / 10 || new % 10 == 0 {
            Haptics.detent(.major, enabled: haptics)
        } else {
            Haptics.detent(.minor, enabled: haptics)
        }
    }
}

// MARK: - 4 · First call

/// Make a call and see straight away, in dollars, what it would mean.
private struct FirstCallPage: View {
    let price: Double
    @Binding var call: Bool?
    @Binding var stake: Double
    let haptics: Bool

    /// Bumped on the first call only: the celebration is for making one,
    /// not for changing your mind.
    @State private var burst = 0

    private let stakes: [Double] = [5, 10, 25, 50]

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                PageHeading(
                    eyebrow: "Step 3 of 4",
                    title: "Make your first call.",
                    message: "Same question, at \(Format.cents(price)). Back the side you believe."
                )

                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    Text("Will it rain tomorrow?")
                        .font(Typography.title3)
                    TugBar(probability: price, size: .card)
                    GlassEffectContainer(spacing: Layout.Space.s) {
                        HStack(spacing: Layout.Space.s) {
                            side(isYes: true)
                            side(isYes: false)
                        }
                    }
                }
                .lessonCard()

                if let call {
                    outcome(isYes: call)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .overlay(alignment: .top) { Burst(trigger: burst, tint: call ? Brand.yes : Brand.no) }
                }
            }
        }
    }

    private func side(isYes: Bool) -> some View {
        let chosen = call == isYes
        let other = call != nil && !chosen
        let cost = isYes ? price : 1 - price
        return Button {
            let first = call == nil
            withAnimation(Motion.expressive) { call = isYes }
            if first {
                burst += 1
                Haptics.celebrate(enabled: haptics)
            } else if !chosen {
                Haptics.toggle(true, enabled: haptics)
            }
        } label: {
            HStack(spacing: Layout.Space.s) {
                if chosen {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .medium))
                        .transition(.scale.combined(with: .opacity))
                }
                Text(isYes ? "Yes" : "No")
                Text(Format.cents(cost))
                    .monospacedDigit()
                    .opacity(0.85)
            }
        }
        .buttonStyle(other
            ? PulseButtonStyle.clearGlass(ink: Ground.ink, height: 52, font: Typography.button)
            : PulseButtonStyle.prominent(isYes ? Brand.yes : Brand.no, height: 52, font: Typography.button))
        .accessibilityLabel("Back \(isYes ? "Yes" : "No") at \(Format.cents(cost))")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// What the call would mean, in dollars, both ways.
    private func outcome(isYes: Bool) -> some View {
        let cost = isYes ? price : 1 - price
        let shares = stake / cost
        let payout = shares
        let profit = payout - stake
        let wins = isYes ? "it rains" : "it stays dry"
        let loses = isYes ? "it stays dry" : "it rains"
        let tint = isYes ? Brand.yes : Brand.no
        let shape = RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous)

        return VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(spacing: Layout.Space.s) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(tint)
                    .symbolEffect(.bounce, value: burst)
                Text("You'd back \(isYes ? "Yes" : "No").")
                    .font(Typography.title2)
                    .tracking(Typography.displayTracking)
                    .contentTransition(.interpolate)
            }

            HStack(spacing: Layout.Space.s) {
                ForEach(stakes, id: \.self) { amount in
                    let selected = amount == stake
                    Button {
                        withAnimation(Motion.quick) { stake = amount }
                        Haptics.selection(enabled: haptics)
                    } label: {
                        Text("$\(Int(amount))")
                            .font(Typography.subheadlineMedium.monospacedDigit())
                            .foregroundStyle(selected ? .white : Ground.ink)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Capsule().fill(selected ? Ground.ink : Ground.faint))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Stake \(Int(amount)) dollars")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }

            VStack(alignment: .leading, spacing: Layout.Space.s) {
                line("\(Format.currency(stake)) buys", "\(Format.shares(shares)) shares at \(Format.cents(cost))")
                line("If \(wins)", "you'd get \(Format.currency(payout))",
                     detail: Format.currency(profit, showSign: true), ink: Brand.yesInk, wash: Brand.yes)
                line("If \(loses)", "you'd get nothing",
                     detail: "−\(Format.currency(stake))", ink: Brand.noInk, wash: Brand.no)
            }

            Text("Before fees. Real prices move as people trade.")
                .font(Typography.caption)
                .foregroundStyle(Ground.inkSecondary)
        }
        .padding(Layout.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Grey, edged in the side you backed.
        .background(shape.fill(Ground.panel))
        .overlay(shape.strokeBorder(tint.opacity(0.5), lineWidth: 1.5))
        .animation(Motion.standard, value: isYes)
        .accessibilityElement(children: .contain)
    }

    private func line(_ label: String, _ value: String, detail: String? = nil,
                      ink: Color = Ground.ink, wash: Color = .clear) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(Typography.subheadline)
                .foregroundStyle(Ground.inkSecondary)
            Spacer(minLength: Layout.Space.s)
            Text(value)
                .font(Typography.subheadlineMedium.monospacedDigit())
                .contentTransition(.numericText())
            if let detail {
                Text(detail)
                    .font(Typography.subheadlineMedium.monospacedDigit())
                    .foregroundStyle(ink)
                    .padding(.horizontal, Layout.Space.s)
                    .padding(.vertical, Layout.Space.xxs)
                    .background(Capsule().fill(wash.opacity(0.12)))
                    .contentTransition(.numericText())
            }
        }
        .animation(Motion.value, value: stake)
        .accessibilityElement(children: .combine)
    }
}

/// A short burst of confetti in the call's colour, once per trigger.
///
/// Drawn in one `Canvas` from a seeded pattern, so every particle's path is
/// fixed and the burst costs one view. Nothing under Reduce Motion.
private struct Burst: View {
    let trigger: Int
    let tint: Color

    @State private var start: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let lifetime: TimeInterval = 1.3
    private let count = 26

    var body: some View {
        // A zero-size anchor keeps the view (and its onChange) alive while
        // nothing is drawn.
        ZStack(alignment: .top) {
            Color.clear.frame(width: 0, height: 0)
            if let start, !reduceMotion {
                TimelineView(.animation) { timeline in
                    let t = timeline.date.timeIntervalSince(start)
                    Canvas { context, size in
                        guard t < lifetime else { return }
                        let colours: [Color] = [tint, Ground.ink, Color(hex: "8A8A90"), Color(hex: "D4D4D9")]
                        for i in 0..<count {
                            let seed = Double(i) * 12.9898
                            let angle = -Double.pi / 2 + (fract(sin(seed) * 437.585) - 0.5) * 2.2
                            let speed = 260 + fract(sin(seed * 1.7) * 921.3) * 260
                            let x = size.width * (0.2 + 0.6 * fract(sin(seed * 2.3) * 143.7))
                                + cos(angle) * speed * t
                            let y = size.height * 0.5 + sin(angle) * speed * t + 620 * t * t
                            let spin = Angle.radians(t * (6 + Double(i % 5) * 2))
                            var particle = context
                            particle.opacity = max(0, 1 - t / lifetime)
                            particle.translateBy(x: x, y: y)
                            particle.rotate(by: spin)
                            let square = i % 3 == 0
                            let rect = CGRect(x: -3, y: -5, width: square ? 6 : 4, height: square ? 6 : 10)
                            particle.fill(Path(roundedRect: rect, cornerRadius: 1.5),
                                          with: .color(colours[i % colours.count]))
                        }
                    }
                }
                .frame(height: 320)
                .offset(y: -160)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .onChange(of: trigger) { _, _ in
            start = Date()
            Task {
                try? await Task.sleep(for: .seconds(lifetime + 0.1))
                start = nil
            }
        }
    }

    private func fract(_ x: Double) -> Double { x - x.rounded(.down) }
}

// MARK: - 5 · Honest

private struct HonestPage: View {
    @State private var shown = false

    private let points: [(icon: String, title: String, detail: String)] = [
        ("arrow.down.to.line", "You can lose what you put in.",
         "A share pays $1 if it's right and nothing if it's wrong."),
        ("person.2", "Prices are opinions.",
         "They're what traders are paying, not a forecast or a promise."),
        ("globe", "Not everyone can trade.",
         "Polymarket decides who's eligible, based on where you live."),
        ("info.circle", "Pulse is independent.",
         "It isn't Polymarket, and nothing in it is financial advice.")
    ]

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                PageHeading(
                    eyebrow: "Step 4 of 4",
                    title: "Before you trade.",
                    message: "This is real money. Four things worth knowing."
                )

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                        if index > 0 {
                            DottedRule()
                                .padding(.leading, 28 + Layout.Space.l)
                        }
                        row(point.icon, point.title, point.detail)
                            .reveal(shown, delay: 0.16 + Double(index) * 0.06)
                    }
                }
                .padding(.horizontal, Layout.Space.l)
                .surfaceCard(fill: Ground.panel, radius: Layout.Radius.large)
            }
        }
        .onAppear { shown = true }
    }

    private func row(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: Layout.Space.m) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Brand.accent)
                .frame(width: 28, height: 22)
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text(title)
                    .font(Typography.headline)
                    .foregroundStyle(Ground.ink)
                Text(detail)
                    .font(Typography.subheadline)
                    .foregroundStyle(Ground.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Layout.Space.l)
        .accessibilityElement(children: .combine)
    }
}
