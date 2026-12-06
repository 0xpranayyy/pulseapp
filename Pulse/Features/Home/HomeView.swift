import SwiftUI
import Observation
import PulseCore

@MainActor
@Observable
final class HomeViewModel {
    enum LoadState: Equatable {
        case idle, loading, loaded, failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var trending: [Event] = []
    private(set) var featured: [Event] = []
    private(set) var closingSoon: [Event] = []
    private(set) var watchlistEvents: [Event] = []
    /// The last refresh got nothing back while older markets are showing.
    private(set) var refreshFailed = false
    private(set) var lastUpdated: Date?

    private let gamma: GammaService
    private var loadTask: Task<Void, Never>?

    init(gamma: GammaService) {
        self.gamma = gamma
    }

    /// Loads the four feed sections concurrently. A section that fails leaves
    /// the others intact — one slow category should not blank the home screen.
    func load(watchlistIds: Set<String>, force: Bool = false) async {
        if case .loaded = state, !force { return }
        loadTask?.cancel()

        state = trending.isEmpty ? .loading : state

        let task = Task {
            // Three independent fetches in flight at once. Child tasks rather
            // than `async let` so each result is read explicitly and a single
            // slow section cannot hold the others back.
            let trendingTask = Task { try? await gamma.events(limit: 20, sort: .volume24hr) }
            let featuredTask = Task { try? await gamma.events(limit: 8, sort: .liquidity) }
            let closingTask = Task { try? await gamma.events(limit: 10, sort: .endDate) }

            let t = await trendingTask.value
            let f = await featuredTask.value
            let c = await closingTask.value

            guard !Task.isCancelled else { return }

            if let t { trending = t }
            if let f { featured = f }
            if let c {
                // Ending soon is only interesting while it is still open.
                closingSoon = c.filter { event in
                    guard let end = event.resolvedEndDate else { return false }
                    return end > Date()
                }
            }

            refreshFailed = t == nil && f == nil && c == nil && !trending.isEmpty
            if t != nil || f != nil || c != nil { lastUpdated = Date() }
            if trending.isEmpty && featured.isEmpty {
                state = .failed("Couldn't load markets. Pull to refresh.")
            } else {
                state = .loaded
            }

            await loadWatchlist(ids: watchlistIds)
        }
        loadTask = task
        await task.value
    }

    func loadWatchlist(ids: Set<String>) async {
        guard !ids.isEmpty else {
            watchlistEvents = []
            return
        }
        // Prefer events already in hand to avoid refetching.
        let cached = (trending + featured + closingSoon).filter { ids.contains($0.id) }
        var byId = Dictionary(cached.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        let missing = ids.subtracting(byId.keys)
        if !missing.isEmpty {
            await withTaskGroup(of: Event?.self) { group in
                for id in missing.prefix(20) {
                    group.addTask { [gamma] in try? await gamma.event(id: id) }
                }
                for await event in group {
                    if let event { byId[event.id] = event }
                }
            }
        }
        watchlistEvents = ids.compactMap { byId[$0] }
    }
}

// MARK: - View

struct HomeView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?
    @State private var model: HomeViewModel?
    @State private var route: MarketRoute?

    /// The cream canvas, shared with every other tab. Colour belongs to the
    /// cards here — each market's category — not to the room.
    private var theme: Palette.Theme { Palette.Tabs.fallback }

    var body: some View {
        NavigationStack {
            ZStack {
                ColourField()

                if let model {
                    content(model)
                } else {
                    ProgressView().tint(theme.onField)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $route) { route in
                MarketDetailView(
                    event: route.event,
                    initialMarket: route.market,
                    autoOpenOutcome: route.autoOpenOutcome
                )
            }
        }
        .task {
            if model == nil { model = HomeViewModel(gamma: environment.gamma) }
            await model?.load(watchlistIds: environment.watchlist.eventIds)
        }
    }

    @ViewBuilder
    private func content(_ model: HomeViewModel) -> some View {
        switch model.state {
        case .loading where model.trending.isEmpty:
            VStack(spacing: 0) {
                header
                FieldScroll {
                    ForEach(0..<4, id: \.self) { _ in EventRowSkeleton(theme: theme) }
                }
            }

        case .failed(let message) where model.trending.isEmpty:
            VStack(spacing: 0) {
                header
                ScrollView {
                    StateView.error(message, ink: theme.onField) {
                        Task {
                            await model.load(
                                watchlistIds: environment.watchlist.eventIds, force: true
                            )
                        }
                    }
                    .padding(.top, 60)
                }
                .refreshable {
                    await model.load(watchlistIds: environment.watchlist.eventIds, force: true)
                }
            }

        default:
            feed(model)
        }
    }

    /// No LIVE badge here, on purpose: this feed is a fetched snapshot, not
    /// the socket. The badge appears where prices actually stream.
    private var header: some View {
        FieldHeader(title: "Markets", subtitle: nil, ink: theme.onField) {
            Pip(pose: .peek, size: 64, shadow: nil)
                .offset(y: -2)
                .frame(width: 48, height: 48)
                .clipShape(Circle())
                .background(Circle().fill(Brand.card))
                .background(Circle().fill(Brand.cardShadow).offset(y: 4))
        }
    }

    private func feed(_ model: HomeViewModel) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Layout.Space.xl, pinnedViews: []) {
                header
                    .id(Self.topID)

                if model.refreshFailed {
                    InlineNotice(
                        message: model.lastUpdated.map {
                            "Couldn't refresh · updated \(Format.relative($0).lowercased())"
                        } ?? "Couldn't refresh markets.",
                        actionTitle: "Retry"
                    ) {
                        Task { await model.load(watchlistIds: environment.watchlist.eventIds, force: true) }
                    }
                    .padding(.horizontal, Layout.gutter)
                }

                if !model.featured.isEmpty {
                    section("Featured", nil) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            // Top-aligned and stretched to the tallest card:
                            // centred cards of different heights looked like
                            // a ragged row.
                            HStack(alignment: .top, spacing: Layout.Space.m) {
                                ForEach(model.featured) { event in
                                    Button { open(event) } label: {
                                        FeaturedEventCard(event: event) { market, isYes in
                                            route = MarketRoute(event: event, market: market, autoOpenOutcome: isYes)
                                        }
                                    }
                                    .buttonStyle(PressableStyle())
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, Layout.gutter)
                            // Room for the cards' hard shadows.
                            .padding(.bottom, Layout.chunkyDepth)
                        }
                        .scrollClipDisabled()
                    }
                }

                if !model.watchlistEvents.isEmpty {
                    section("Watchlist", nil) { rows(model.watchlistEvents) }
                }

                if !model.trending.isEmpty {
                    section("Trending", "Most traded in 24 hours") { rows(model.trending) }
                }

                if !model.closingSoon.isEmpty {
                    section("Closing soon", nil) { rows(model.closingSoon) }
                }

                RiskNotice(compact: true, ink: theme.onField)
                    .padding(.horizontal, Layout.gutter)
            }
            .padding(.bottom, Layout.Size.tabBarClearance)
        }
        .refreshable {
            await model.load(watchlistIds: environment.watchlist.eventIds, force: true)
        }
        .onChange(of: chrome?.reselections[.home]) { _, _ in
            withAnimation(Motion.standard) { proxy.scrollTo(Self.topID, anchor: .top) }
        }
        }
    }

    private static let topID = "home.top"

    @ViewBuilder
    private func section<Content: View>(
        _ title: String,
        _ subtitle: String?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            SectionHeader(title: title, subtitle: subtitle, ink: theme.onField)
                .padding(.horizontal, Layout.gutter)
            content()
        }
    }

    private func rows(_ events: [Event]) -> some View {
        VStack(spacing: Layout.Space.m) {
            ForEach(events) { event in
                Button { open(event) } label: {
                    EventRow(event: event, showsActions: false)
                }
                .buttonStyle(PressableStyle())
                .contextMenu {
                    Button {
                        environment.watchlist.toggle(event.id)
                        Haptics.selection(enabled: environment.settings.hapticsEnabled)
                    } label: {
                        Label(
                            environment.watchlist.contains(event.id)
                                ? "Remove from watchlist" : "Add to watchlist",
                            systemImage: environment.watchlist.contains(event.id)
                                ? "star.slash" : "star"
                        )
                    }
                }
            }
        }
        .padding(.horizontal, Layout.gutter)
    }

    private func open(_ event: Event) {
        route = MarketRoute(event: event, market: event.primaryMarket)
    }
}

/// Navigation payload for a market screen.
struct MarketRoute: Hashable, Identifiable {
    let event: Event
    let market: Market?
    /// Set only when the user tapped a specific outcome, which opens the trade
    /// sheet on arrival. `nil` means they opened the market itself.
    var autoOpenOutcome: Bool?

    var id: String { "\(event.id)-\(market?.id ?? "")-\(autoOpenOutcome.map(String.init) ?? "none")" }
}
