import SwiftUI
import PulseCore
#if canImport(UIKit)
import UIKit
#endif

@main
@MainActor
struct PulseApp: App {
    @State private var environment = AppEnvironment()

    init() {
        // AsyncImage uses URLSession.shared and offers no way to pass
        // another, so market artwork only gets a usable cache if the shared
        // one is replaced. Must happen before the first image is requested.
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
                // `Brand` resolves for both. Onboarding is always light
                // (it sits on pastels), status bar included.
                .preferredColorScheme(environment.settings.hasOnboarded
                                      ? environment.settings.appearance.colorScheme
                                      : .light)
                .tint(Brand.accent)
                .task { await environment.session.restore() }
                // Wallet apps return to Pulse through the `pulse://` scheme
                // after the user approves a WalletConnect request.
                .onOpenURL { url in environment.walletConnection.handle(url: url) }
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
        if let large = UIFont(name: BrandFont.Display.bold.rawValue, size: 34) {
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
    case home, portfolio, activity, profile, explore
}

/// The app shell: the system tab bar, in Liquid Glass.
///
/// The system bar rather than a drawn one, because that is what Liquid Glass
/// is for: it floats over content, refracts whatever scrolls beneath it,
/// shrinks to a single control as the user scrolls down a feed, and adapts
/// to light, dark and Reduce Transparency without any code here. Explore is
/// the search tab, so it sits apart at the trailing edge and its search
/// field rises into the bar where a thumb can reach it — the iOS 26
/// convention for search.
struct RootView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @State private var selection: AppTab = .home
    @State private var chrome = AppChrome()

    var body: some View {
        TabView(selection: selectionBinding) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
                HomeView()
            }
            Tab("Portfolio", systemImage: "chart.pie", value: AppTab.portfolio) {
                PortfolioView()
            }
            Tab("Activity", systemImage: "list.bullet.rectangle.portrait", value: AppTab.activity) {
                ActivityView()
            }
            Tab("Profile", systemImage: "person.crop.circle", value: AppTab.profile) {
                ProfileView()
            }
            Tab("Explore", systemImage: "magnifyingglass", value: AppTab.explore, role: .search) {
                ExploreView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sensoryFeedback(.selection, trigger: selection) { _, _ in
            environment.settings.hapticsEnabled
        }
        .environment(chrome)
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

    /// Notices a tap on the tab that is already showing, so that screen can
    /// scroll back to its top.
    private var selectionBinding: Binding<AppTab> {
        Binding(
            get: { selection },
            set: { tab in
                if tab == selection { chrome.reselect(tab) }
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

/// Standard scrolling content on the canvas. The system tab bar insets the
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
