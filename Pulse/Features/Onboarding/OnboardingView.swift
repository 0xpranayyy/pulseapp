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
/// * **Real from the first second.** The welcome's hero is the Pulse mark
///   split at the live odds of a market trading on Polymarket right now,
///   turning to the next every few seconds (`LiveOddsHero`). Existing
///   traders get a direct path from there: past the lessons, never past the
///   risks.
/// * **Personal before abstract.** "What are you into?" comes early, and it
///   is not decoration: Home leads with those categories afterwards.
/// * **Do it, don't read it.** One lesson page: drag the price and the mark
///   splits with it, then make a call and see, in dollars, what it would
///   mean either way — a small win before any account exists.
/// * **Honest, and never skipped.** Skip jumps to the risks rather than past
///   them; that button says "I understand", not "Let's go".
/// * **Ready to trade at the end.** The last two steps are the account:
///   new to Polymarket or already trading there, then sign-in (and linking
///   for existing traders) without leaving the flow, and a live checklist of
///   setup that ends on the account's real cash and positions, with Add
///   funds if it's empty. "Just look around" is always one tap away.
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
    /// Today's moments for the welcome: a live game, a market ending today,
    /// a game tonight. Empty until loaded, and empty for good if loading
    /// fails: nothing stands in for real data.
    @State private var stories: [WelcomeStory] = []
    /// The picture of the story on screen, for the welcome's backdrop.
    @State private var storyPicture: URL?
    /// New to Polymarket, or already trading there.
    @State private var path: AccountPath?
    @State private var showsSignIn = false
    @State private var showsLink = false
    @State private var showsDeposit = false
    /// The link sheet closed without linking: offer a Pulse wallet instead.
    @State private var linkAbandoned = false
    @State private var heartbeatPlayed = false

    enum Step: Int, CaseIterable {
        case welcome, interests, lesson, honest, account, ready
    }

    enum AccountPath { case new, existing }

    private var signedIn: Bool { environment.auth.state.address != nil }
    private var onDark: Bool { step == .welcome }

    private var haptics: Bool { environment.settings.hapticsEnabled }
    private var progress: Double { Double(step.rawValue) / Double(Step.allCases.count - 1) }

    var body: some View {
        ZStack {
            Ground.page
                .ignoresSafeArea()
            // The welcome is dark: today's story on screen, its picture
            // blurred into the background.
            if step == .welcome {
                PictureBackdrop(url: storyPicture)
                    .transition(.opacity)
            }

            VStack(spacing: 0) {
                topBar
                page
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                controls
            }
        }
        .foregroundStyle(onDark ? Color.white : Ground.ink)
        // Drawn in fixed colours whatever the system says: dark for the
        // welcome's stories, light for the rest. PulseApp follows with the
        // status bar.
        .environment(\.colorScheme, onDark ? .dark : .light)
        .onChange(of: step, initial: true) { _, _ in environment.onboardingIsDark = onDark }
        .animation(reduceMotion ? nil : Motion.phase, value: step)
        .task { await loadLiveMarkets() }
        .sheet(isPresented: $showsSignIn) { SignInView() }
        .sheet(isPresented: $showsLink, onDismiss: {
            if !environment.session.isLinked { linkAbandoned = true }
        }) {
            LinkAccountView(onLinked: {
                showsLink = false
                move(to: .ready)
            })
        }
        .sheet(isPresented: $showsDeposit) {
            if let address = environment.session.address {
                DepositSheet(address: address)
            }
        }
        // Signing in from the account step carries straight on.
        .onChange(of: environment.auth.state.address) { _, address in
            guard step == .account, address != nil else { return }
            Task {
                // Let the sign-in sheet close first.
                try? await Task.sleep(for: .seconds(0.5))
                continueFromAccount()
            }
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: Layout.Space.m) {
            if step == .welcome {
                // The heartbeat is felt once, on the mark's first beat.
                PulseWordmark(size: 24, ink: .white) { beat in
                    guard beat == 1, !heartbeatPlayed else { return }
                    heartbeatPlayed = true
                    Haptics.heartbeat(enabled: haptics)
                }
                .frame(height: Layout.Size.iconButton)
                .transition(.opacity)
                Spacer()
            } else {
            CircleIconButton(
                systemName: "chevron.left",
                tint: Ground.ink,
                accessibilityLabel: "Back"
            ) { move(to: Step(rawValue: step.rawValue - 1)) }
            .opacity(step == .welcome || step == .ready ? 0 : 1)
            .disabled(step == .welcome || step == .ready)
            .accessibilityHidden(step == .welcome || step == .ready)

            ProgressRail(progress: progress)
                .transition(.opacity)
            }

            // Skip goes to the risks, not past them.
            Button("Skip") { move(to: .honest) }
                .buttonStyle(.text(Ground.inkSecondary, font: Typography.subheadlineMedium))
                .opacity(step.rawValue >= Step.honest.rawValue ? 0 : 1)
                .disabled(step.rawValue >= Step.honest.rawValue)
                .accessibilityHidden(step.rawValue >= Step.honest.rawValue)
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
                WelcomePage(stories: stories, picture: $storyPicture, haptics: haptics)
            case .interests:
                InterestsPage(selection: $interests, haptics: haptics)
            case .lesson:
                LessonPage(price: $price, call: $call, stake: $stake, haptics: haptics)
            case .honest:
                HonestPage()
            case .account:
                AccountPage(path: $path, signedIn: signedIn, linkAbandoned: linkAbandoned,
                            haptics: haptics, lookAround: finish, useNewWallet: useNewWallet)
            case .ready:
                ReadyPage(path: path ?? .new, addFunds: { showsDeposit = true })
            }
        }
        .id(step)
        // A short push, not a full-width slide: the new page comes in from
        // 48pt away as the old one leaves faster and a shorter way, so the
        // two never cross as a double image and nothing renders off screen.
        .transition(reduceMotion ? .opacity : .asymmetric(
            insertion: .offset(x: forward ? 48 : -48)
                .combined(with: .opacity.animation(.easeOut(duration: 0.3).delay(0.06))),
            removal: .offset(x: forward ? -24 : 24)
                .combined(with: .opacity.animation(.easeIn(duration: 0.16)))
        ))
        .padding(.horizontal, Layout.gutter)
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: Layout.Space.m) {
            Button {
                switch step {
                case .account: continueFromAccount()
                case .ready: finish()
                default: move(to: Step(rawValue: step.rawValue + 1))
                }
            } label: {
                Text(primaryTitle)
                    .contentTransition(.interpolate)
                    .animation(Motion.quick, value: primaryTitle)
            }
            // The darkest thing on the page: "go".
            .buttonStyle(.primary)
            .disabled(!canContinue)

            Group {
                if step == .welcome {
                    // Existing traders skip the lessons, never the risks.
                    Button("I already trade on Polymarket") {
                        path = .existing
                        move(to: .honest)
                    }
                    .buttonStyle(.text(.white, font: Typography.subheadlineMedium))
                } else {
                    Text(footnote)
                        .font(Typography.caption)
                        .foregroundStyle(Ground.inkSecondary)
                        .multilineTextAlignment(.center)
                        .contentTransition(.opacity)
                        .animation(Motion.quick, value: footnote)
                }
            }
            // The same height on every step, so the button never shifts.
            .frame(height: 22)
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.m)
        .padding(.bottom, Layout.Space.s)
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: "Get started"
        case .interests: interests.isEmpty ? "Pick at least one" : "Continue"
        case .lesson: call == nil ? "Make a call first" : "Continue"
        case .honest: "I understand"
        case .account:
            switch path {
            case nil: "Choose one"
            case .new: signedIn ? "Continue" : "Create my account"
            case .existing: signedIn ? "Link my account" : "Sign in to link"
            }
        case .ready: environment.session.canTrade ? "Start trading" : "Continue"
        }
    }

    private var footnote: String {
        switch step {
        case .welcome: " "
        case .interests: interests.isEmpty ? " " : "\(interests.count) picked. Home will lead with \(interests.count == 1 ? "it" : "these")."
        case .lesson: "Practice only. Nothing is bought."
        case .honest: "Next, your account. Browsing never needs one."
        case .account: path == .existing ? "You'll sign in to Pulse, then link your Polymarket account." : "Apple, Google or email. No password, no seed phrase."
        case .ready: environment.session.canTrade ? "Your account is ready." : "Setup carries on in the background if you go ahead."
        }
    }

    private var canContinue: Bool {
        switch step {
        case .interests: !interests.isEmpty
        case .lesson: call != nil
        case .account: path != nil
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

    /// The account step's button: sign in first, then link or go on.
    private func continueFromAccount() {
        guard let path, step == .account else { return }
        let session = environment.session
        session.awaitingLink = path == .existing && !session.isLinked
        if !signedIn {
            showsSignIn = true
        } else if path == .existing && !session.isLinked {
            linkAbandoned = false
            showsLink = true
        } else {
            move(to: .ready)
        }
    }

    /// An existing trader who'd rather start fresh.
    private func useNewWallet() {
        path = .new
        linkAbandoned = false
        Task { await environment.session.cancelLink() }
        move(to: .ready)
    }

    private func finish() {
        // Chose "already on Polymarket" but didn't link: a Pulse wallet
        // instead, so a signed-in account is never left without one.
        if environment.session.awaitingLink { Task { await environment.session.cancelLink() } }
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

    /// Today's featured markets still in play, priced from the book, for
    /// the welcome's hero.
    private func loadLiveMarkets() async {
        guard stories.isEmpty else { return }
        let busiest = (try? await environment.gamma.events(limit: 80, sort: .volume24hr)) ?? []
        let picks = HomeFeed.welcomeStories(busiest)
        guard !picks.isEmpty else { return }
        let prices = await environment.clob.quotes(tokenIds: picks.flatMap(\.event.displayedTokenIds))
        withAnimation(Motion.standard) {
            stories = picks.map { WelcomeStory(kind: $0.kind, event: $0.event.withLivePrices(prices)) }
        }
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
            .offset(y: shown || reduceMotion ? 0 : 12)
            // No blur: it renders every revealed element offscreen for each
            // frame, which is where the first page used to drop frames.
            .animation(reduceMotion ? nil : .smooth(duration: 0.45).delay(delay), value: shown)
    }
}

// MARK: - 1 · Welcome

private struct WelcomePage: View {
    let stories: [WelcomeStory]
    @Binding var picture: URL?
    let haptics: Bool

    /// Seconds each story stays.
    private static let dwell: Double = 5

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0
    @State private var fill: CGFloat = 0
    @State private var shown = false

    private var current: WelcomeStory? { stories.isEmpty ? nil : stories[index % stories.count] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if stories.count > 1 {
                StoryBars(count: stories.count, index: index, fill: fill)
                    .padding(.top, Layout.Space.s)
            }

            Spacer(minLength: Layout.Space.l)

            if let current {
                StoryCard(story: current)
                    .id(current.id)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .offset(y: 14).combined(with: .opacity),
                        removal: .opacity.animation(.easeIn(duration: 0.15))))
                    .contentShape(Rectangle())
                    .onTapGesture { location in step(location.x < 90 ? -1 : 1) }
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(stories.count > 1 ? "Shows the next market trading today" : "")
                    .accessibilityAction(named: "Next") { step(1) }
            } else {
                PulseMark(size: 96)
                    .frame(maxWidth: .infinity)
                    .reveal(shown, delay: 0)
            }

            Spacer(minLength: Layout.Space.xl)

            Text("Trade what happens next.")
                .font(Typography.hero)
                .tracking(Typography.heroTracking)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .reveal(shown, delay: 0.1)
            Text("Sport, politics, crypto, the news. Every price is the chance people are paying for.")
                .font(Typography.body)
                .foregroundStyle(.white.opacity(0.7))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Layout.Space.s)
                .padding(.bottom, Layout.Space.l)
                .reveal(shown, delay: 0.16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : Motion.standard, value: index)
        .onAppear { shown = true }
        .onChange(of: current?.id, initial: true) { _, _ in picture = current?.event.imageURL }
        // One timer for the whole carousel: each story fills its bar, then
        // the next one comes up. Reduce Motion leaves it on a tap.
        .task(id: "\(index)-\(stories.count)") {
            guard stories.count > 1, !reduceMotion else { fill = 1; return }
            fill = 0
            withAnimation(.linear(duration: Self.dwell)) { fill = 1 }
            try? await Task.sleep(for: .seconds(Self.dwell))
            guard !Task.isCancelled else { return }
            index = (index + 1) % stories.count
        }
    }

    private func step(_ delta: Int) {
        guard stories.count > 1 else { return }
        Haptics.selection(enabled: haptics)
        index = (index + delta + stories.count) % stories.count
    }
}

/// Thin bars across the top, one per story, filling as it plays.
private struct StoryBars: View {
    let count: Int
    let index: Int
    let fill: CGFloat

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { i in
                GeometryReader { geometry in
                    Capsule().fill(.white.opacity(0.22))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white)
                                .frame(width: geometry.size.width * (i < index ? 1 : i == index ? fill : 0))
                        }
                }
                .frame(height: 3)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One moment of today: a game with its score, or a question with its
/// chance. Always the real market, priced live.
private struct StoryCard: View {
    let story: WelcomeStory

    private var event: Event { story.event }
    private var lead: (label: String?, probability: Double)? { LiveOddsHero.lead(event) }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            kicker
            if story.kind == .live || story.kind == .tonight, sides.count == 2 {
                VStack(spacing: Layout.Space.xs) {
                    ForEach(Array(sides.enumerated()), id: \.offset) { i, side in
                        HStack(alignment: .firstTextBaseline) {
                            Text(side.label)
                                .font(Typography.hero)
                                .tracking(Typography.heroTracking)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Spacer(minLength: Layout.Space.m)
                            if let scores = event.scores, story.kind == .live {
                                Text(scores[i])
                                    .font(Typography.probabilityHero)
                                    .contentTransition(.numericText())
                            } else {
                                Text(Format.probability(side.probability))
                                    .font(Typography.title2)
                            }
                        }
                        .foregroundStyle(.white.opacity(i == leaderIndex ? 1 : 0.62))
                    }
                }
            } else {
                Text(event.displayTitle)
                    .font(Typography.hero)
                    .tracking(Typography.heroTracking)
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let lead {
                VStack(spacing: Layout.Space.s) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(lead.label ?? "Chance")
                            .font(Typography.subheadline)
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                        Spacer()
                        Text(Format.probability(lead.probability))
                            .font(Typography.title2)
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                    }
                    GeometryReader { geometry in
                        Capsule().fill(.white.opacity(0.12))
                            .overlay(alignment: .leading) {
                                Capsule().fill(Brand.markLilac)
                                    .frame(width: max(4, geometry.size.width * lead.probability))
                            }
                    }
                    .frame(height: 3)
                }
            }
        }
    }

    private var sides: [GameSide] { event.gameSides.filter { $0.kind != .draw } }
    private var leaderIndex: Int? {
        guard sides.count == 2 else { return nil }
        if story.kind == .live, let scores = event.scores, let a = Int(scores[0]), let b = Int(scores[1]), a != b {
            return a > b ? 0 : 1
        }
        return sides[0].probability >= sides[1].probability ? 0 : 1
    }

    @ViewBuilder private var kicker: some View {
        HStack(spacing: Layout.Space.s) {
            switch story.kind {
            case .live:
                Circle().fill(Brand.no).frame(width: 7, height: 7)
                Text(["Live", event.gameClock].compactMap { $0 }.joined(separator: " · "))
            case .endingToday:
                Image(systemName: "clock")
                Text(event.resolvedEndDate.map { "Ends at \($0.formatted(date: .omitted, time: .shortened)) today" } ?? "Ends today")
            case .tonight:
                Image(systemName: "moon")
                Text((PolyDate.parse(event.startTime) ?? PolyDate.parse(event.startDate))
                    .map { "Tonight · \($0.formatted(date: .omitted, time: .shortened))" } ?? "Tonight")
            case .trending:
                Image(systemName: "chart.line.uptrend.xyaxis")
                Text("Trending · \(Format.compactCurrency(event.volume24h)) today")
            }
        }
        .font(Typography.subheadlineMedium)
        .foregroundStyle(.white.opacity(0.85))
    }
}

/// "Live on Polymarket", with a dot that keeps pulsing.
private struct LiveLabel: View {
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Layout.Space.s) {
            Circle()
                .fill(Brand.accent)
                .frame(width: 7, height: 7)
                .background(
                    // The repeating animation covers the ring's scale and
                    // fade only, so it never drags the ring along when the
                    // label itself moves into place.
                    Circle()
                        .fill(Brand.accent.opacity(0.4))
                        .animation(pulse ? .easeOut(duration: 1.6).repeatForever(autoreverses: false) : nil) {
                            $0.scaleEffect(pulse && !reduceMotion ? 2.6 : 1)
                                .opacity(pulse && !reduceMotion ? 0 : 1)
                        }
                )
            Text("Live on Polymarket")
                .font(Typography.subheadlineMedium)
                .foregroundStyle(Ground.inkSecondary)
        }
        .padding(.horizontal, Layout.Space.m)
        .frame(height: 32)
        .background(Capsule().fill(Ground.panel))
        .onAppear { pulse = true }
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
                    eyebrow: "Step 1 of 5",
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

/// A big answer you tap: the category's icon at the top, its name at the
/// foot. Unselected, a grey tile; selected, it fills with ink, the icon
/// fills in and a check lands in the corner.
private struct InterestTile: View {
    let category: ExploreViewModel.Category
    let isSelected: Bool
    let action: () -> Void

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous)
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Image(systemName: category.icon)
                        .font(.system(size: 24, weight: .medium))
                        .symbolVariant(isSelected ? .fill : .none)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: isSelected)
                        .frame(height: 28)
                    Spacer(minLength: 0)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20, weight: .medium))
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                }
                Spacer(minLength: Layout.Space.m)
                Text(category.title)
                    .font(Typography.headline)
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color.white : Ground.ink)
            .padding(Layout.Space.l)
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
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

/// Price is probability, learned by doing: drag the odds and watch the
/// mark split with them, then back a side and see in dollars what it would
/// mean either way. One page, so the lesson and the first win are the same
/// moment.
private struct LessonPage: View {
    @Binding var price: Double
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
                    eyebrow: "Step 2 of 5",
                    title: "Price is probability.",
                    message: "A Yes share at \(Format.cents(price)) means traders put the chance at about \(Int((price * 100).rounded()))%. Drag to try another, then back a side."
                )

                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Will it rain tomorrow?")
                            .font(Typography.headline)
                        Spacer()
                        Text("Example")
                            .font(Typography.captionMedium)
                            .foregroundStyle(Ground.inkSecondary)
                    }

                    // The mark is the price: its ink side is the chance.
                    HStack(spacing: Layout.Space.l) {
                        PulseMark(size: 76, ink: Ground.ink, split: CGFloat(price))
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(Int((price * 100).rounded()))%")
                                .font(Typography.probabilityHero)
                                .tracking(Typography.heroTracking)
                                .contentTransition(.numericText(value: price))
                                .animation(Motion.value, value: price)
                            Text("chance of rain")
                                .font(Typography.subheadlineMedium)
                                .foregroundStyle(Ground.inkSecondary)
                        }
                    }

                    PriceDial(price: $price, haptics: haptics)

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

// MARK: - 4 · Honest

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
                    eyebrow: "Step 3 of 5",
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

// MARK: - 5 · Account

/// New to Polymarket, or already trading there: two big answers, then
/// sign-in (and, for existing traders, linking) without leaving the flow.
private struct AccountPage: View {
    @Binding var path: OnboardingView.AccountPath?
    let signedIn: Bool
    let linkAbandoned: Bool
    let haptics: Bool
    let lookAround: () -> Void
    let useNewWallet: () -> Void

    @State private var shown = false

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                PageHeading(
                    eyebrow: "Step 4 of 5",
                    title: "Make it yours.",
                    message: "Sign in once and Pulse sets up everything trading needs. No password, no seed phrase."
                )

                VStack(spacing: Layout.Space.m) {
                    choice(.new, mark: true, icon: nil,
                           title: "I'm new to Polymarket",
                           detail: "Pulse creates your trading wallet. Free, and ready in under a minute.")
                        .reveal(shown, delay: 0.16)
                    choice(.existing, mark: false, icon: "link",
                           title: "I already trade on Polymarket",
                           detail: "Link your account to bring its balance, positions and open orders.")
                        .reveal(shown, delay: 0.22)
                }

                if signedIn {
                    Label("Signed in", systemImage: "checkmark.circle.fill")
                        .font(Typography.subheadlineMedium)
                        .foregroundStyle(Brand.yesInk)
                        .transition(.opacity)
                }

                if linkAbandoned && path == .existing {
                    VStack(alignment: .leading, spacing: Layout.Space.s) {
                        Text("Not linked yet. You can link from your account any time.")
                            .font(Typography.subheadline)
                            .foregroundStyle(Ground.inkSecondary)
                        Button("Use a new Pulse wallet instead", action: useNewWallet)
                            .buttonStyle(.text(Ground.ink, font: Typography.subheadlineMedium))
                    }
                    .transition(.opacity)
                }

                Button("Not now, just look around", action: lookAround)
                    .buttonStyle(.text(Ground.inkSecondary, font: Typography.subheadlineMedium))
                    .frame(maxWidth: .infinity)
                    .reveal(shown, delay: 0.28)
            }
            .animation(Motion.standard, value: signedIn)
            .animation(Motion.standard, value: linkAbandoned)
        }
        .onAppear { shown = true }
    }

    private func choice(_ value: OnboardingView.AccountPath, mark: Bool, icon: String?,
                        title: String, detail: String) -> some View {
        let selected = path == value
        return Button {
            guard !selected else { return }
            Haptics.selection(enabled: haptics)
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { path = value }
        } label: {
            HStack(alignment: .center, spacing: Layout.Space.l) {
                Group {
                    if mark {
                        PulseMark(size: 36, beat: selected ? 1 : 0)
                    } else if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(Ground.ink)
                    }
                }
                .frame(width: 44, height: 44)
                .background(Circle().fill(Ground.page))

                VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                    Text(title)
                        .font(Typography.headline)
                        .foregroundStyle(Ground.ink)
                    Text(detail)
                        .font(Typography.subheadline)
                        .foregroundStyle(Ground.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                ZStack {
                    Circle().strokeBorder(selected ? Ground.ink : Ground.faint, lineWidth: 1.5)
                    if selected {
                        Circle().fill(Ground.ink).padding(5)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: 22, height: 22)
            }
            .padding(Layout.Space.l)
            .background(
                RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous)
                    .fill(Ground.panel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous)
                    .strokeBorder(Ground.ink.opacity(selected ? 1 : 0), lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - 6 · Ready

/// Setup, as it happens: each step ticks off as the session moves through
/// it, then the account itself, with its real cash and positions.
private struct ReadyPage: View {
    let path: OnboardingView.AccountPath
    let addFunds: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var shown = false
    @State private var celebrated = false

    private var session: SessionStore { environment.session }

    /// How far setup has got: each checklist row is done below it.
    private var phase: Int {
        if environment.auth.state.address == nil { return 0 }
        switch session.state {
        case .signedOut, .connecting: return 1
        case .settingUp(.creatingWallet): return 1
        case .settingUp(.approving), .settingUp(.enablingInstantTrading): return 2
        case .settingUp(.connectingExchange): return 3
        case .walletOnly: return session.account == nil ? 1 : 2
        case .ready: return session.availableBalance == nil ? 4 : 5
        }
    }

    private var rows: [String] {
        [
            "Signed in",
            session.isLinked ? "Polymarket account linked" : "Trading wallet created",
            session.isLinked ? "Trading enabled" : "Trading approved",
            "Connected to the exchange",
            "Balance and positions loaded",
        ]
    }

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                PageHeading(
                    eyebrow: "Step 5 of 5",
                    title: phase >= 4 ? "You're in." : "Setting up.",
                    message: phase >= 4
                        ? "Your account is connected and ready to trade."
                        : "A few seconds. Pulse is doing what polymarket.com does when you sign up."
                )

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, title in
                        if index > 0 { DottedRule().padding(.leading, 28 + Layout.Space.m) }
                        row(title, index: index)
                            .reveal(shown, delay: 0.1 + Double(index) * 0.05)
                    }
                }
                .padding(.horizontal, Layout.Space.l)
                .surfaceCard(fill: Ground.panel, radius: Layout.Radius.large)

                if let error = session.lastError {
                    VStack(alignment: .leading, spacing: Layout.Space.s) {
                        InlineNotice(message: error, kind: .error)
                        Button("Try again") { Task { await session.retrySetup() } }
                            .buttonStyle(.text(Ground.ink, font: Typography.subheadlineMedium))
                    }
                    .transition(.opacity)
                }

                if phase >= 4 { summary.transition(.opacity.combined(with: .move(edge: .bottom))) }
            }
            .animation(Motion.standard, value: phase)
            .animation(Motion.standard, value: session.lastError)
        }
        .onAppear { shown = true }
        .onChange(of: phase) { _, value in
            guard value >= 4, !celebrated else { return }
            celebrated = true
            Haptics.success(enabled: environment.settings.hapticsEnabled)
        }
    }

    private func row(_ title: String, index: Int) -> some View {
        let done = phase > index
        let active = phase == index
        let failed = active && session.lastError != nil
        return HStack(spacing: Layout.Space.m) {
            ZStack {
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Ground.ink)
                        .transition(.scale.combined(with: .opacity))
                } else if failed {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(Brand.noInk)
                } else if active {
                    ProgressView().controlSize(.small).tint(Ground.ink)
                } else {
                    Image(systemName: "circle")
                        .foregroundStyle(Ground.faint)
                }
            }
            .font(.system(size: 20, weight: .regular))
            .frame(width: 28, height: 28)
            Text(title)
                .font(Typography.bodyMedium)
                .foregroundStyle(done || active ? Ground.ink : Ground.inkSecondary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, Layout.Space.m)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: done)
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Done" : failed ? "Failed" : active ? "In progress" : "Waiting")
    }

    /// The account: the mark split between cash and positions, the two
    /// figures, and Add funds when it's empty.
    private var summary: some View {
        let cash = session.availableBalance ?? 0
        let positions = session.portfolioValue ?? 0
        return VStack(alignment: .leading, spacing: Layout.Space.l) {
            HStack(spacing: Layout.Space.l) {
                PulseMark(size: 52, beat: 1, split: AccountSplit.share(cash: cash, positions: positions))
                VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                    Text(Format.currency(cash + positions))
                        .font(Typography.display.monospacedDigit())
                        .tracking(Typography.displayTracking)
                        .foregroundStyle(Ground.ink)
                        .contentTransition(.numericText())
                    Text("\(Format.currency(cash)) cash · \(Format.currency(positions)) in positions")
                        .font(Typography.subheadline.monospacedDigit())
                        .foregroundStyle(Ground.inkSecondary)
                }
            }
            if cash + positions < 0.01 {
                VStack(alignment: .leading, spacing: Layout.Space.s) {
                    Button(action: addFunds) { Label("Add funds", systemImage: "plus") }
                        .buttonStyle(.clearGlass(height: 48, font: Typography.buttonSmall))
                    Text("Send pUSD on Polygon to your address. You can also do this later from Portfolio.")
                        .font(Typography.caption)
                        .foregroundStyle(Ground.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(Layout.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(fill: Ground.panel, radius: Layout.Radius.large)
    }
}
