import SwiftUI
import Observation
import PulseCore

/// One topic's markets, busiest first, at order-book prices: what a Home
/// tab (Politics, Crypto…) or a league circle (NBA, EPL…) opens.
@MainActor
@Observable
final class CategoryFeedModel {
    enum State: Equatable { case loading, loaded, failed(String) }

    private(set) var events: [Event] = []
    private(set) var state: State = .loading
    let slug: String?

    private let gamma: GammaService
    private let clob: ClobService

    init(slug: String?, gamma: GammaService, clob: ClobService) {
        self.slug = slug
        self.gamma = gamma
        self.clob = clob
    }

    func load() async {
        do {
            let fetched = try await gamma.events(limit: 40, sort: .volume24hr, tagSlug: slug)
            let open = fetched.filter { !$0.isSideListing && !$0.isSettled() && !$0.openMarkets.isEmpty }
            let prices = await clob.quotes(tokenIds: open.flatMap(\.displayedTokenIds))
            let next = open.map { $0.withLivePrices(prices) }
            if next != events { withAnimation(Motion.standard) { events = next } }
            state = .loaded
        } catch {
            guard events.isEmpty else { return }
            var offline = false
            if case .offline? = error as? APIError { offline = true }
            state = .failed(offline ? "You're offline." : "Couldn't load markets. Pull to refresh.")
        }
    }

    func refreshPrices() async {
        guard !events.isEmpty else { return }
        let prices = await clob.quotes(tokenIds: events.flatMap(\.displayedTokenIds))
        guard !prices.isEmpty else { return }
        let next = events.map { $0.withLivePrices(prices) }
        if next != events { events = next }
    }
}

/// The list itself: games as scoreboards with prices, everything else as
/// feed rows with Yes and No.
struct CategoryFeed: View {
    @Environment(AppEnvironment.self) private var environment
    let slug: String?
    let onOpen: (MarketRoute) -> Void
    /// Room for a floating bar at the bottom.
    var bottomPadding: CGFloat = Layout.Size.tabBarClearance + Layout.Space.l

    @State private var model: CategoryFeedModel?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let model {
                    Observing { rows(model) }
                } else {
                    skeleton
                }
            }
            .padding(.bottom, bottomPadding)
        }
        .refreshable { await model?.load() }
        .task(id: slug) {
            let next = CategoryFeedModel(slug: slug, gamma: environment.gamma, clob: environment.clob)
            model = next
            await next.load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { return }
                await next.refreshPrices()
            }
        }
    }

    @ViewBuilder
    private func rows(_ model: CategoryFeedModel) -> some View {
        switch model.state {
        case .loading where model.events.isEmpty:
            skeleton
        case .failed(let message) where model.events.isEmpty:
            StateView.error(message) { Task { await model.load() } }
                .padding(.top, Layout.Space.xxl)
        default:
            if model.events.isEmpty {
                StateView(icon: "tray", title: "Nothing open here",
                          message: "New markets in this topic show up here.", mood: .zzz)
                    .padding(.top, Layout.Space.xxl)
            }
            ForEach(Array(model.events.enumerated()), id: \.element.id) { index, event in
                if index > 0 {
                    Rectangle().fill(Brand.hairline.opacity(0.6)).frame(height: 0.5)
                        .padding(.horizontal, event.gameSides.isEmpty ? Layout.gutter : 0)
                }
                if !event.gameSides.isEmpty {
                    LiveGameBlock(
                        event: event,
                        onOpen: { onOpen(MarketRoute(event: event, market: event.primaryMarket)) },
                        onBuy: { side in
                            Haptics.selection(enabled: environment.settings.hapticsEnabled)
                            onOpen(MarketRoute(event: event, market: side.market,
                                               autoOpenOutcome: side.buysFirstOutcome))
                        }
                    )
                } else {
                    Button {
                        onOpen(MarketRoute(event: event, market: event.primaryMarket))
                    } label: {
                        EventRow(event: event) { market, yes in
                            Haptics.selection(enabled: environment.settings.hapticsEnabled)
                            onOpen(MarketRoute(event: event, market: market, autoOpenOutcome: yes))
                        }
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.horizontal, Layout.gutter)
                }
            }
        }
    }

    private var skeleton: some View {
        VStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { index in
                if index > 0 { DottedRule() }
                EventRowSkeleton(theme: Palette.Tabs.fallback)
            }
        }
        .padding(.horizontal, Layout.gutter)
        .accessibilityHidden(true)
    }
}

/// A league circle's page: its markets under its name.
struct CategoryPage: View {
    let title: String
    let slug: String
    @State private var route: MarketRoute?

    var body: some View {
        CategoryFeed(slug: slug, onOpen: { route = $0 }, bottomPadding: Layout.Space.xl)
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .marketZoomScope("category")
            .navigationDestination(item: $route) { route in
                MarketDetailView(event: route.event, initialMarket: route.market,
                                 autoOpenOutcome: route.autoOpenOutcome)
                .marketZoomDestination(fallback: route.event.id)
            }
    }
}
