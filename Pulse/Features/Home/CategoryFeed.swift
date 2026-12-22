import SwiftUI
import Observation
import PulseCore

/// One topic's markets, busiest first, at order-book prices: what a Home
/// tab (Politics, Crypto…) or a league circle (NBA, EPL…) opens.
@MainActor
@Observable
final class CategoryFeedModel {
    enum State: Equatable { case loading, loaded, failed(ScreenProblem) }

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

    @ObservationIgnored private var revision = 0

    func load(rowsOnly: Bool = false) async {
        revision += 1
        let current = revision
        if events.isEmpty && state != .loaded { state = .loading }
        do {
            let fetched = try await gamma.events(limit: 40, sort: .volume24hr, tagSlug: slug)
            guard !Task.isCancelled, revision == current else { return }
            let open = fetched.filter { !$0.isSideListing && !$0.isSettled() && !$0.openMarkets.isEmpty }
            if events.isEmpty {
                events = open
                state = .loaded
            }
            if rowsOnly { return }
            let prices = await clob.quotes(tokenIds: open.flatMap(\.displayedTokenIds))
            guard !Task.isCancelled, revision == current else { return }
            let next = open.map { $0.withLivePrices(prices) }
            if next != events { events = next }
            state = .loaded
        } catch {
            guard !Task.isCancelled, revision == current, events.isEmpty else { return }
            if case .cancelled? = error as? APIError { return }
            state = .failed(ScreenProblem(error, fallback: "Couldn't load these markets. Pull down to try again."))
        }
    }

    func refreshPrices() async {
        guard !events.isEmpty else { return }
        let current = revision
        let prices = await clob.quotes(tokenIds: events.flatMap(\.displayedTokenIds))
        guard !Task.isCancelled, current == revision, !prices.isEmpty else { return }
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

    var cached: CategoryFeedModel?
    @State private var local: CategoryFeedModel?
    private var model: CategoryFeedModel? { cached ?? local }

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
            let next = model ?? CategoryFeedModel(slug: slug, gamma: environment.gamma, clob: environment.clob)
            if cached == nil { local = next }
            if cached != nil && next.state == .loaded {
                await next.refreshPrices()
            } else if cached == nil || next.state == .loading {
                await next.load()
            }
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { return }
                ticks += 1
                if ticks.isMultiple(of: 6) { await next.load() }
                else { await next.refreshPrices() }
            }
        }
    }

    @ViewBuilder
    private func rows(_ model: CategoryFeedModel) -> some View {
        switch model.state {
        case .loading where model.events.isEmpty:
            skeleton
        case .failed(let problem) where model.events.isEmpty:
            StateView.problem(problem) { Task { await model.load() } }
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
                        onOpen: { market in onOpen(MarketRoute(event: event, market: market)) },
                        onBuy: { side in
                            Haptics.selection(enabled: environment.settings.hapticsEnabled)
                            onOpen(MarketRoute(event: event, market: side.market,
                                               autoOpenOutcome: side.buysFirstOutcome))
                        }
                    )
                } else {
                    EventRow(event: event, onOpen: { selected in
                        onOpen(MarketRoute(event: event, market: selected))
                    }) { market, yes in
                        Haptics.selection(enabled: environment.settings.hapticsEnabled)
                        onOpen(MarketRoute(event: event, market: market, autoOpenOutcome: yes))
                    }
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
