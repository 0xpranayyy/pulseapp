import SwiftUI
import Network
import PulseCore
#if canImport(UIKit)
import UIKit
#endif

@main
@MainActor
struct PulseApp: App {
    @State private var environment: AppEnvironment

    init() {
        // Debug builds only: the stress and offline modes put a stub in
        // front of the network, which has to happen before any service
        // creates its session.
        StressData.install()
        HangWatch.install()
        _environment = State(initialValue: AppEnvironment())
        // Artwork goes through `ImagePipeline` on `NetworkCache.session`;
        // anything else that reaches for URLSession.shared gets the same
        // properly sized cache.
        NetworkCache.installSharedCache()
        // Debug Simulator builds only; does nothing anywhere else.
        HotReload.install()
        Self.setNavigationTitlesInAllo()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment)
                // System, Light or Dark, from Profile. Every colour in
                // `Brand` resolves for both. Onboarding sets its own: dark
                // for the welcome, light after, status bar included.
                .preferredColorScheme(environment.settings.hasOnboarded
                                      ? environment.settings.appearance.colorScheme
                                      : (environment.onboardingIsDark ? .dark : .light))
                .tint(Brand.ink)
                .task { await environment.session.restore() }
                // The session follows Privy wherever sign-in or sign-out
                // happens. Without this, a successful sign-in left every
                // screen showing "signed out" until the next launch.
                .onChange(of: environment.auth.state.address) { _, _ in
                    Task { await environment.session.adoptWallet() }
                }
        }
    }

    /// Native navigation bars, set in Allo.
    ///
    /// Only the title fonts are touched. Setting a whole
    /// `UINavigationBarAppearance` would also replace the bar's background
    /// and switch off its Liquid Glass and scroll-edge effect, which are
    /// the reason to use the system bar at all.
    private static func setNavigationTitlesInAllo() {
        #if canImport(UIKit)
        let bar = UINavigationBar.appearance()
        if let large = UIFont(name: BrandFont.Display.semibold.rawValue, size: 34) {
            bar.largeTitleTextAttributes = [
                .font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large),
                .kern: Typography.displayTracking
            ]
        }
        if let inline = UIFont(name: BrandFont.UI.semibold.rawValue, size: 17) {
            bar.titleTextAttributes = [
                .font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: inline)
            ]
        }
        #endif
    }
}

// MARK: - Root

/// The app's tabs.
enum AppTab: Hashable, CaseIterable {
    case home, portfolio, live, activity, explore
}

/// The app shell: the system tab bar, in Liquid Glass, icons only.
///
/// The system bar rather than a drawn one, because that is what Liquid Glass
/// is for: it floats over content, refracts whatever scrolls beneath it,
/// shrinks as the user scrolls down a feed, and adapts to light, dark and
/// Reduce Transparency without any code here. Its own selection — a pill of
/// glass behind the current tab — is the only marker, so every icon stays
/// ink and no tab needs a coloured state.
///
/// No labels: five icons a thumb learns in a day, with Home as the Pulse
/// mark itself. Search sits in the row with the others rather than apart,
/// so the bar reads as one calm line. A tab whose label is only an image
/// gets no title in the bar; each image still carries its name for
/// VoiceOver.
struct RootView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @State private var selection: AppTab = ScreenshotRoute.tab ?? .home
    @State private var chrome = AppChrome()
    @State private var heldPositions = HeldPositionWatcher()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    /// The opening plays once per cold launch. Screenshot runs skip it,
    /// except `splash`, which holds on its settled frame, and `opening`,
    /// which plays it over Home for the recording.
    @State private var showsSplash = ScreenshotRoute.current == nil
        || ScreenshotRoute.is("splash") || ScreenshotRoute.is("opening")
    /// The app settles to full size as the opening clears.
    @State private var settled = ScreenshotRoute.current != nil && !ScreenshotRoute.is("opening")

    #if DEBUG
    /// The market the screenshot of sending a side uses.
    @State private var sideDemo: SideMatch?
    #endif

    /// A sheet the account opened.
    @State private var drawerSheet: AccountDestination? = Self.initialSheet

    private static var initialSheet: AccountDestination? {
        switch ScreenshotRoute.current {
        case "profile", "profile-lower", "delete": .settings
        case "watchlist": .watchlist
        case "signin": .signIn
        case "keysafety": .keySafety
        case "legal": .legal
        case "link", "link-key", "link-phrase", "link-phrase-full": .link
        case "avatars": .avatars
        case "withdrawn", "withdraw": .withdrawn
        case "goals": .goals
        case "side-friends", "side-result", "side-lost": .friends
        default: nil
        }
    }

    var body: some View {
        shell
            #if DEBUG
            .fullScreenCover(isPresented: .constant(ScreenshotRoute.is("logos"))) { LogoCheck() }
            .fullScreenCover(isPresented: .constant((ScreenshotRoute.current ?? "").hasPrefix("unlock")
                                                    || (ScreenshotRoute.current ?? "").hasPrefix("recap"))) {
                let route = ScreenshotRoute.current ?? ""
                if route.hasPrefix("unlock") {
                    StickerUnlockView(sticker: .trophy, autoOpen: route == "unlock-open") {}
                } else {
                    RecapView(year: Calendar.current.component(.year, from: Date()),
                              startPage: Int(route.dropFirst("recap-".count)).map { $0 - 1 } ?? 0) {}
                }
            }
            #endif
            .sheet(isPresented: .constant((ScreenshotRoute.current ?? "").hasPrefix("share-") || ScreenshotRoute.is("redeem-preview"))) {
                if (ScreenshotRoute.current ?? "").hasPrefix("share-") { PulseSharePage(moment: .bought, market: "Will Bitcoin reach $100,000 this year?", outcome: "Yes", price: 0.35, shares: 28.57, imageURL: URL(string: "https://polymarket-upload.s3.us-east-2.amazonaws.com/BTC+fullsize.png")) } else { RedemptionReceipt(market: "Will Bitcoin reach $100,000 this year?", outcome: "Yes", shares: 28.57) }
            }
            .environment(\.isOpening, showsSplash)
            // A friend's link, over whatever was open. It waits for the
            // opening and for onboarding to be done.
            .overlay {
                if let link = environment.sides.incoming, !showsSplash, environment.settings.hasOnboarded {
                    OtherSideView(link: link) {
                        withAnimation(Motion.standard) { environment.sides.incoming = nil }
                    }
                    .id(link)
                    .environment(\.oddsFormat, environment.settings.oddsFormat)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(Motion.standard, value: environment.sides.incoming)
            .onOpenURL { url in
                guard environment.sides.open(url) else { return }
                // Close what would sit over it, but never a screen where
                // money may be moving: the link waits behind those.
                chrome.showsAccount = false
                if drawerSheet == .friends { drawerSheet = nil }
            }
            .task(id: scenePhase) {
                if scenePhase == .active { await environment.sides.resolvePending() }
            }
            #if DEBUG
            .task {
                guard let route = ScreenshotRoute.current, route.hasPrefix("side-") else { return }
                sideDemo = route == "side-send" ? await environment.sides.prepare(route) : nil
                if route != "side-send" { _ = await environment.sides.prepare(route) }
            }
            .sheet(item: $sideDemo) { SendSideView(match: $0) }
            #endif
            .scaleEffect(settled ? 1 : 0.965)
            // While the app settles in, its edges must show the canvas,
            // not the window's black.
            .background(Brand.canvas.ignoresSafeArea())
            .overlay {
                if showsSplash {
                    SplashView(
                        hapticsEnabled: environment.settings.hapticsEnabled,
                        holds: ScreenshotRoute.is("splash"),
                        onOpen: {
                            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.75)) {
                                settled = true
                            }
                        },
                        onFinished: {
                            showsSplash = false
                            TabBarMotion.wave()
                        }
                    )
                    .zIndex(2)
                }
            }
            // While the opening shows the phone's own appearance over an app
            // held in another, the status bar would be the wrong ink for a
            // second; hide it until the two agree.
            .statusBarHidden(showsSplash && SplashView.systemColorScheme.map { $0 != colorScheme } == true)
    }

    /// The tabs, with the account as a sheet over them. Leaving the account
    /// for one of its places closes it first, then opens the place.
    private var shell: some View {
        tabs
        .sheet(isPresented: Binding(get: { chrome.showsAccount }, set: { chrome.showsAccount = $0 })) {
            AccountSheet(
                open: { destination in leaveAccount { drawerSheet = destination } },
                goTo: { tab in leaveAccount { selection = tab } },
                deposit: { leaveAccount { chrome.showsDeposit = true } }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $drawerSheet) { destination in
            switch destination {
            case .settings: ProfileView(isSheet: true)
            case .watchlist:
                NavigationStack {
                    WatchlistView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button { drawerSheet = nil } label: { Image(systemName: "xmark") }
                                    .accessibilityLabel("Close")
                            }
                        }
                }
            case .goals:
                NavigationStack {
                    GoalsView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button { drawerSheet = nil } label: { Image(systemName: "xmark") }
                                    .accessibilityLabel("Close")
                            }
                        }
                }
            case .friends:
                NavigationStack {
                    FriendsView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button { drawerSheet = nil } label: { Image(systemName: "xmark") }
                                    .accessibilityLabel("Close")
                            }
                        }
                }
            case .keySafety: KeySafetyView()
            case .legal: LegalView()
            case .signIn: SignInView()
            case .link: LinkAccountView()
            case .avatars: AvatarPicker()
            case .withdrawn: WithdrawView()
            }
        }
        .fullScreenCover(item: Binding(get: { chrome.combo }, set: { chrome.combo = $0 })) { start in
            ComboFlow(start: start)
                .environment(chrome)
                .environment(\.oddsFormat, environment.settings.oddsFormat)
        }
        .sheet(isPresented: Binding(get: { chrome.showsDeposit }, set: { chrome.showsDeposit = $0 })) {
            if let address = environment.session.address {
                DepositSheet(address: address)
                    .presentationDetents([.large])
            } else {
                SignInView()
            }
        }
        .task {
            if ScreenshotRoute.opensCombo { chrome.combo = .pick }
            if ScreenshotRoute.is("drawer") || ScreenshotRoute.is("account") {
                try? await Task.sleep(for: .seconds(1))
                chrome.openAccount()
            }
        }
    }

    /// Closes the account, then does what was picked there once the sheet
    /// has gone, so two sheets never fight over the screen.
    private func leaveAccount(_ then: @escaping () -> Void) {
        chrome.showsAccount = false
        Task {
            try? await Task.sleep(for: .seconds(0.35))
            then()
        }
    }

    private var tabs: some View {
        TabView(selection: selectionBinding) {
            Tab(value: AppTab.home) {
                HomeView()
            } label: {
                Label("Home", image: "PulseMark")
            }
            Tab(value: AppTab.portfolio) {
                PortfolioView()
            } label: {
                tabIcon("briefcase", "Portfolio")
            }
            Tab(value: AppTab.live) {
                LiveView()
            } label: {
                tabIcon("dot.radiowaves.left.and.right", "Live")
            }
            Tab(value: AppTab.activity) {
                ActivityView()
            } label: {
                tabIcon("clock", "Activity")
            }
            // B · Search is the system's own orb, apart from the four tabs.
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.explore, role: .orb) {
                ExploreView()
            }
        }
        // D · what you hold rides above the tabs, except over Portfolio,
        // where it would cover the same position it repeats.
        .heldAccessory(!chrome.isCovered && selection != .portfolio ? heldPositions.top : nil,
                       perp: !chrome.isCovered && selection != .portfolio ? environment.perpsAccount.mostAtRisk : nil,
                       hasCombo: !chrome.isCovered && !environment.comboDraft.draft.legs.isEmpty,
                       openCombo: { chrome.combo = environment.comboDraft.draft.isReady ? .review : .pick },
                       openPerp: { chrome.perp = $0 }) {
            if selection != .portfolio { selection = .portfolio }
        }
        .task(id: environment.session.address) {
            await heldPositions.follow(address: environment.session.address,
                                       data: environment.data, clob: environment.clob)
        }
        .task(id: FollowKey(address: environment.session.address, isActive: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            await environment.perpsAccount.follow()
        }
        .sheet(item: Binding(get: { chrome.perp.map(PerpRoute.init) }, set: { chrome.perp = $0?.id })) { route in
            PerpPositionView(id: route.id)
        }
        .overlay(alignment: .top) {
            if let alarm = environment.perpsAccount.alarm, chrome.perp == nil {
                PerpAlarm(position: alarm) {
                    chrome.perp = alarm.id
                    environment.perpsAccount.alarm = nil
                } dismiss: {
                    environment.perpsAccount.alarm = nil
                }
                .padding(.top, Layout.Space.xs)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(Motion.standard, value: environment.perpsAccount.alarm?.id)
        .overlay(alignment: .top) {
            let reports = environment.crashReports
            if reports.shouldAsk, environment.settings.hasOnboarded, environment.perpsAccount.alarm == nil {
                CrashNote(send: { reports.send() }, dismiss: { reports.discard() })
                    .padding(.top, Layout.Space.xs)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(Motion.standard, value: environment.crashReports.shouldAsk)
        .adaptiveTabStyle()
        // Line icons in both states: the glass pill marks the selection, so
        // a filled variant would say it twice.
        .environment(\.symbolVariants, .none)
        .tabBarMinimizeBehavior(.onScrollDown)
        .sensoryFeedback(.selection, trigger: selection) { _, _ in
            environment.settings.hapticsEnabled
        }
        // Each icon answers its tap with a small effect of its own.
        .onChange(of: selection) { _, tab in TabBarMotion.play(tab) }
        // The audit run steps through the tabs so its frames catch each effect.
        .task {
            guard ScreenshotRoute.is("tabmotion") else { return }
            for tab in [AppTab.portfolio, .live, .activity, .explore, .home] {
                try? await Task.sleep(for: .seconds(1.5))
                selection = tab
            }
        }
        .onChange(of: chrome.requestedTab) { _, tab in
            guard let tab else { return }
            selection = tab
            chrome.requestedTab = nil
        }
        .overlay(alignment: .top) {
            if let since = chrome.offlineSince, environment.settings.hasOnboarded {
                OfflineBanner(since: since)
                    .padding(.top, Layout.Space.xs)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .environment(chrome)
        .environment(\.oddsFormat, environment.settings.oddsFormat)
        .overlay {
            if !environment.settings.hasOnboarded {
                OnboardingView {
                    withAnimation(Motion.standard) {
                        environment.settings.hasOnboarded = true
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 1.03)))
                .zIndex(1)
            }
        }
    }

    /// A line icon. The bar asks for the filled variant of every symbol;
    /// asking on the image itself is what keeps it a line.
    private func tabIcon(_ symbol: String, _ name: String) -> some View {
        Label(name, systemImage: symbol)
            .environment(\.symbolVariants, .none)
    }

    /// Notices a tap on the tab that is already showing, so that screen can
    /// scroll back to its top.
    private var selectionBinding: Binding<AppTab> {
        Binding(
            get: { selection },
            set: { tab in
                if tab == selection {
                    chrome.reselect(tab)
                    TabBarMotion.play(tab)
                }
                selection = tab
            }
        )
    }
}

/// A perps market, by its number.
struct PerpRoute: Identifiable, Hashable { let id: Int }

/// Starts the perps follower again for a new account or a return to the app.
private struct FollowKey: Hashable {
    let address: String?
    let isActive: Bool
}

/// State the app shell shares with its screens.
@Observable
@MainActor
final class AppChrome {
    /// Bumped when the user taps the tab they're already on; that tab's
    /// screen scrolls back to the top, as in every iOS app.
    private(set) var reselections: [AppTab: Int] = [:]
    func reselect(_ tab: AppTab) { reselections[tab, default: 0] += 1 }

    /// The account sheet, opened from the capsule on Home and Live.
    var showsAccount = false
    /// The Deposit sheet, from the account.
    var showsDeposit = ScreenshotRoute.is("deposit")

    func openAccount() { showsAccount = true }

    /// The combo being built, over whatever screen asked for it.
    var combo: ComboFlow.Start?

    /// The perps position being managed, over whatever screen asked.
    var perp: Int?

    /// Screens on top that hide the tab bar, such as a market.
    private(set) var covers: Set<UUID> = []
    var isCovered: Bool { !covers.isEmpty }
    func cover(_ id: UUID) { if !covers.contains(id) { covers.insert(id) } }
    func uncover(_ id: UUID) { if covers.contains(id) { covers.remove(id) } }

    /// A tab a screen asked to show, such as Search from an empty Portfolio.
    var requestedTab: AppTab?
    func go(to tab: AppTab) { requestedTab = tab }

    /// No network, and since when: the banner says how old the prices are.
    private(set) var offlineSince: Date?
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                if online {
                    withAnimation(Motion.standard) { self.offlineSince = nil }
                } else if self.offlineSince == nil {
                    withAnimation(Motion.standard) { self.offlineSince = Date() }
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "pulse.network"))
    }
}

/// "You're offline · prices from 9:38": a quiet line under the status bar
/// while there's no network. Screens keep what they last loaded.
struct OfflineBanner: View {
    let since: Date

    var body: some View {
        HStack(spacing: Layout.Space.s) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 12, weight: .medium))
            Text("You’re offline · prices from \(since.formatted(date: .omitted, time: .shortened))")
                .font(Typography.footnote.monospacedDigit())
        }
        .foregroundStyle(Brand.ink)
        .padding(.horizontal, Layout.Space.l)
        .frame(minHeight: 34)
        .glassEffect(.regular, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Hides the tab bar while this screen is showing: a market brings its
    /// own floating Buy bar, and two glass bars stacked at the bottom edge
    /// would compete.
    func hidesAppChrome() -> some View {
        modifier(CoversAppChrome())
    }

    /// iPad gets the sidebar; iPhone keeps the plain tab bar, the layout
    /// that sets the Search tab apart as its own orb.
    @ViewBuilder
    func adaptiveTabStyle() -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            tabViewStyle(.sidebarAdaptable)
        } else {
            self
        }
    }
}

private extension TabRole {
    /// The tab drawn apart from the others. iOS 26 does this for the search
    /// role; from iOS 27 it takes the prominent role.
    static var orb: TabRole {
        if #available(iOS 27.0, *) { return .prominent }
        return .search
    }
}

/// Hides the tab bar and the strip above it while this screen is up, and
/// brings both back as the screen starts to leave, not once it has gone:
/// left to itself the bar pops in half a second after the page has moved.
private struct CoversAppChrome: ViewModifier {
    @Environment(AppChrome.self) private var chrome: AppChrome?
    @State private var id = UUID()
    /// On its way out, with nothing underneath that hides the bar too.
    @State private var isLeaving = false

    func body(content: Content) -> some View {
        content
            .toolbarVisibility(isLeaving ? .visible : .hidden, for: .tabBar)
            .background(LeavingWatcher(onReturn: returns, onLeave: leaves).accessibilityHidden(true))
            .onAppear { chrome?.cover(id) }
            .onDisappear { chrome?.uncover(id) }
    }

    /// Shown, or a swipe back was let go and the page stays.
    private func returns() {
        chrome?.cover(id)
        if isLeaving { withAnimation(Motion.standard) { isLeaving = false } }
    }

    private func leaves() {
        withAnimation(Motion.standard) {
            chrome?.uncover(id)
            isLeaving = chrome?.isCovered != true
        }
    }
}

/// Says when the page it sits in starts to be popped. SwiftUI only reports
/// a page gone once its animation is over.
private struct LeavingWatcher: UIViewControllerRepresentable {
    let onReturn: () -> Void
    let onLeave: () -> Void

    func makeUIViewController(context: Context) -> Watcher { Watcher() }

    func updateUIViewController(_ watcher: Watcher, context: Context) {
        watcher.onReturn = onReturn
        watcher.onLeave = onLeave
    }

    final class Watcher: UIViewController {
        var onReturn: () -> Void = {}
        var onLeave: () -> Void = {}

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            // A turn later: this can run inside SwiftUI's own update.
            Task { onReturn() }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            // Covered by another page or a full-screen sheet is not leaving.
            guard isBeingPopped else { return }
            guard let swipe = transitionCoordinator, swipe.isInteractive else {
                Task { onLeave() }
                return
            }
            // A swipe still under the finger may yet be let go, so wait for
            // the finger to lift.
            swipe.notifyWhenInteractionChanges { [weak self] swipe in
                guard !swipe.isCancelled else { return }
                Task { self?.onLeave() }
            }
        }

        private var isBeingPopped: Bool {
            var page: UIViewController = self
            while let parent = page.parent, !(parent is UINavigationController) { page = parent }
            guard let stack = page.parent as? UINavigationController else { return false }
            return page.isMovingFromParent || !stack.viewControllers.contains(page)
        }
    }
}

// MARK: - Screen scaffolding

/// The screen background: the canvas, edge to edge.
///
/// `market` is accepted for the call sites that pass one, but a market no
/// longer tints its whole screen: its colour lives in the glow at the top,
/// so the chart and the order book sit on a calm canvas instead of
/// competing with a saturated field.
struct ColourField: View {
    var market: String?

    var body: some View {
        Brand.canvas.ignoresSafeArea()
    }
}

extension View {
    /// A tab's root: a native large title in Allo, the canvas behind, and
    /// the system's glass navigation bar with its soft scroll-edge fade.
    func tabScreen(_ title: String) -> some View {
        self
            .background(ColourField())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
            .scrollEdgeEffectStyle(.soft, for: .top)
    }
}
