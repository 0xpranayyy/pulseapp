import SwiftUI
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
                // `Brand` resolves for both. Onboarding is always light,
                // status bar included.
                .preferredColorScheme(environment.settings.hasOnboarded
                                      ? environment.settings.appearance.colorScheme
                                      : .light)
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
    @Environment(\.colorScheme) private var colorScheme

    /// The opening plays once per cold launch. Screenshot runs skip it,
    /// except `splash`, which holds on its settled frame, and `opening`,
    /// which plays it over Home for the recording.
    @State private var showsSplash = ScreenshotRoute.current == nil
        || ScreenshotRoute.is("splash") || ScreenshotRoute.is("opening")
    /// The app settles to full size as the opening clears.
    @State private var settled = ScreenshotRoute.current != nil && !ScreenshotRoute.is("opening")

    /// A sheet the drawer opened.
    @State private var drawerSheet: DrawerDestination? = Self.initialSheet

    private static var initialSheet: DrawerDestination? {
        switch ScreenshotRoute.current {
        case "profile": .settings
        case "watchlist": .watchlist
        case "signin": .signIn
        case "keysafety": .keySafety
        case "legal": .legal
        default: nil
        }
    }

    var body: some View {
        shell
            .environment(\.isOpening, showsSplash)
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

    /// The app, with the account drawer behind it: the app slides aside and
    /// rounds its corners, and a tap or a swipe back closes it.
    private var shell: some View {
        GeometryReader { geo in
            let width = min(330, geo.size.width * 0.82)
            let open = chrome.showsDrawer
            ZStack(alignment: .leading) {
                if open || drawerShown {
                    AccountDrawer(
                        open: { destination in
                            chrome.closeDrawer()
                            drawerSheet = destination
                        },
                        goTo: { tab in
                            chrome.closeDrawer()
                            selection = tab
                        },
                        deposit: {
                            chrome.closeDrawer()
                            chrome.showsDeposit = true
                        }
                    )
                    .padding(.top, geo.safeAreaInsets.top)
                    .padding(.bottom, geo.safeAreaInsets.bottom)
                    .frame(width: width)
                    .offset(x: open ? 0 : -width * 0.25)
                    .opacity(open ? 1 : 0)
                }

                tabs
                    .clipShape(RoundedRectangle(cornerRadius: open ? 44 : 0, style: .continuous))
                    .shadow(color: .black.opacity(open ? 0.12 : 0), radius: 24, x: -4)
                    .offset(x: open ? width : 0)
                    .overlay {
                        if open {
                            Color.black.opacity(0.001)
                                .onTapGesture { chrome.closeDrawer() }
                                .gesture(DragGesture(minimumDistance: 12).onEnded { value in
                                    if value.translation.width < -40 { chrome.closeDrawer() }
                                })
                                .offset(x: width)
                                .accessibilityLabel("Close account drawer")
                                .accessibilityAddTraits(.isButton)
                        }
                    }
            }
            .ignoresSafeArea()
            .onChange(of: open) { _, isOpen in
                if isOpen { drawerShown = true } else {
                    Task {
                        try? await Task.sleep(for: .seconds(0.45))
                        if !chrome.showsDrawer { drawerShown = false }
                    }
                }
            }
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
            case .keySafety: KeySafetyView()
            case .legal: LegalView()
            case .signIn: SignInView()
            }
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
            if ScreenshotRoute.is("drawer") {
                try? await Task.sleep(for: .seconds(1))
                chrome.openDrawer()
            }
        }
    }

    /// Keeps the drawer drawn while it slides shut.
    @State private var drawerShown = false

    private var tabs: some View {
        TabView(selection: selectionBinding) {
            Tab(value: AppTab.home) {
                HomeView()
            } label: {
                Image("PulseMark", label: Text("Home"))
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
            Tab(value: AppTab.explore) {
                ExploreView()
            } label: {
                tabIcon("magnifyingglass", "Search")
            }
        }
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
        Image(systemName: symbol)
            .environment(\.symbolVariants, .none)
            .accessibilityLabel(name)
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

/// State the app shell shares with its screens.
@Observable
@MainActor
final class AppChrome {
    /// Bumped when the user taps the tab they're already on; that tab's
    /// screen scrolls back to the top, as in every iOS app.
    private(set) var reselections: [AppTab: Int] = [:]
    func reselect(_ tab: AppTab) { reselections[tab, default: 0] += 1 }

    /// The account drawer, opened from the avatar on Home and Live.
    var showsDrawer = false
    /// The Deposit sheet, from the pill on Home and Live or the drawer.
    var showsDeposit = false

    func openDrawer() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { showsDrawer = true }
    }

    func closeDrawer() {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.9)) { showsDrawer = false }
    }
}

extension View {
    /// Hides the tab bar while this screen is showing: a market brings its
    /// own floating Buy bar, and two glass bars stacked at the bottom edge
    /// would compete.
    func hidesAppChrome() -> some View {
        toolbar(.hidden, for: .tabBar)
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

/// Standard scrolling content on the page. The system tab bar insets the
/// scroll view itself; the bottom padding is breathing room.
struct FieldScroll<Content: View>: View {
    var spacing: CGFloat = Layout.Space.m
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: spacing) {
                content()
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.s)
            .padding(.bottom, Layout.Size.tabBarClearance)
        }
        .scrollDismissesKeyboard(.immediately)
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
