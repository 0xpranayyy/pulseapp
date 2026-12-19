import SwiftUI
import PulseCore

/// The markets someone has starred, newest star first, with live odds.
@MainActor
@Observable
final class WatchlistViewModel {
    private(set) var events: [Event] = []
    private(set) var isLoading = false
    private(set) var failed = false

    private let gamma: GammaService
    private let clob: ClobService
    /// Events fetched once and kept, so unstarring and re-starring, or the
    /// page opening again, never waits on the network twice.
    private var cache: [String: Event] = [:]

    init(gamma: GammaService, clob: ClobService) {
        self.gamma = gamma
        self.clob = clob
    }

    /// The events for these ids, in this order. Only ids not seen before
    /// are fetched; a removed star simply drops its row.
    func load(ids: [String]) async {
        let missing = ids.filter { cache[$0] == nil }
        if !missing.isEmpty {
            if events.isEmpty { isLoading = true }
            await withTaskGroup(of: Event?.self) { group in
                for id in missing {
                    group.addTask { [gamma] in try? await gamma.event(id: id) }
                }
                for await event in group {
                    if let event { cache[event.id] = event }
                }
            }
        }
        let next = ids.compactMap { cache[$0] }
        failed = next.isEmpty && !ids.isEmpty
        if next != events { withAnimation(Motion.standard) { events = next } }
        isLoading = false
    }

    /// Odds straight from the order book.
    func refreshPrices() async {
        let prices = await clob.quotes(tokenIds: events.prefix(60).flatMap(\.displayedTokenIds))
        guard !prices.isEmpty, !Task.isCancelled else { return }
        let next = events.map { $0.withLivePrices(prices) }
        for event in next { cache[event.id] = event }
        if next != events { withAnimation(Motion.value) { events = next } }
    }
}

struct WatchlistView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: WatchlistViewModel?
    @State private var route: MarketRoute?

    private var ids: [String] { environment.watchlist.orderedIds }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let model, !ids.isEmpty, !model.events.isEmpty || model.isLoading {
                    Text(summary)
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                        .contentTransition(.numericText())
                        .padding(.bottom, Layout.Space.xs)
                }
                content
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.s)
            .padding(.bottom, Layout.Size.tabBarClearance)
        }
        .refreshable { await model?.load(ids: ids); await model?.refreshPrices() }
        .background(ColourField())
        .navigationTitle("Watchlist")
        .navigationBarTitleDisplayMode(.large)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .marketZoomScope("watchlist")
        .navigationDestination(item: $route) { route in
            MarketDetailView(event: route.event, initialMarket: route.market, autoOpenOutcome: route.autoOpenOutcome)
                .marketZoomDestination(fallback: route.event.id)
        }
        .task {
            // The screenshot run stars a few busy markets so the page has rows.
            if ScreenshotRoute.is("watchlist"), environment.watchlist.count == 0 {
                let events = (try? await environment.gamma.events(limit: 5, sort: .volume24hr, tagSlug: nil)) ?? []
                for event in events.reversed() { environment.watchlist.toggle(event.id) }
            }
            if model == nil { model = WatchlistViewModel(gamma: environment.gamma, clob: environment.clob) }
            await model?.load(ids: ids)
            await model?.refreshPrices()
        }
        .task(id: model == nil) {
            // Odds every 10 seconds while the page is on screen and no
            // market is open over it.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, route == nil else { continue }
                await model?.refreshPrices()
            }
        }
        .onChange(of: ids) { _, ids in Task { await model?.load(ids: ids) } }
    }

    private var summary: String {
        let count = model?.events.count ?? ids.count
        return count == 1 ? "1 market · newest first" : "\(count) markets · newest first"
    }

    @ViewBuilder
    private var content: some View {
        if ids.isEmpty {
            StateView(
                icon: "star",
                title: "Nothing starred yet",
                message: "Tap the star on any market to keep it here.",
                mood: .zzz
            )
            .padding(.top, Layout.Space.xxxl)
        } else if let model, model.failed {
            StateView.error("Couldn't load your watchlist.") {
                Task { await model.load(ids: ids) }
            }
            .padding(.top, Layout.Space.xxxl)
        } else if model == nil || model?.isLoading == true {
            // The shape of the rows, as many as there are stars.
            ForEach(0..<min(max(ids.count, 1), 6), id: \.self) { index in
                if index > 0 { DottedRule() }
                EventRowSkeleton()
            }
        } else if let model {
            ForEach(model.events) { event in
                if event.id != model.events.first?.id { DottedRule() }
                Button {
                    route = MarketRoute(event: event, market: event.primaryMarket)
                } label: {
                    EventRow(event: event) { market, isYes in
                        route = MarketRoute(event: event, market: market, autoOpenOutcome: isYes)
                    }
                }
                .buttonStyle(PressableStyle())
                .contextMenu {
                    Button(role: .destructive) {
                        unstar(event)
                    } label: {
                        Label("Remove from watchlist", systemImage: "star.slash")
                    }
                }
                .transition(.asymmetric(
                    insertion: .opacity,
                    removal: .move(edge: .leading).combined(with: .opacity)
                ))
            }
        }
    }

    private func unstar(_ event: Event) {
        withAnimation(Motion.standard) { environment.watchlist.toggle(event.id) }
        Haptics.toggle(false, enabled: environment.settings.hapticsEnabled)
    }
}
