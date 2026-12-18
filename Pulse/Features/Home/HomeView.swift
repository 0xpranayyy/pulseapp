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
    /// Markets in the categories picked in onboarding, interleaved so no one
    /// interest crowds out the others.
    private(set) var forYou: [Event] = []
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
    func load(watchlistIds: Set<String>, interests: [String] = [], force: Bool = false) async {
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
            await loadForYou(interests: interests)
        }
        loadTask = task
        await task.value
    }

    /// Up to three interests, six markets each, fetched together. A failed
    /// interest is skipped rather than failing the section.
    func loadForYou(interests: [String]) async {
        let slugs = interests.prefix(3).compactMap { id in
            ExploreViewModel.Category.all.first { $0.id == id }?.slug
        }
        guard !slugs.isEmpty else {
            forYou = []
            return
        }
        var lists = [[Event]](repeating: [], count: slugs.count)
        await withTaskGroup(of: (Int, [Event]).self) { group in
            for (index, slug) in slugs.enumerated() {
                group.addTask { [gamma] in
                    (index, (try? await gamma.events(limit: 6, sort: .volume24hr, tagSlug: slug)) ?? [])
                }
            }
            for await (index, events) in group { lists[index] = events }
        }
        // Interleave: first of each interest, then second of each, and so on.
        var seen = Set<String>()
        var merged: [Event] = []
        for position in 0..<6 {
            for list in lists where position < list.count {
                let event = list[position]
                if seen.insert(event.id).inserted { merged.append(event) }
            }
        }
        forYou = Array(merged.prefix(8))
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

/// Home: what is moving, led by what you said you're into.
///
/// Read top to bottom like a front page: a featured carousel that pages
/// picture by picture, then ranked lists of rows on the page, a dotted rule
/// between each. Colour comes only from the markets' own pictures and from
/// Yes and No — never from the room.
struct HomeView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?
    @State private var model: HomeViewModel?
    @State private var route: MarketRoute?

    private var theme: Palette.Theme { Palette.Tabs.fallback }

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    content(model)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .tabScreen("Markets")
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
            await reload(force: false)
            // Screenshot runs open the lead market, or its trade sheet.
            if ScreenshotRoute.is("market") || ScreenshotRoute.is("trade"),
               let event = model?.featured.first ?? model?.trending.first {
                route = MarketRoute(
                    event: event,
                    market: event.primaryMarket,
                    autoOpenOutcome: ScreenshotRoute.is("trade") ? true : nil
                )
            }
        }
        .onChange(of: environment.settings.interests) { _, interests in
            Task { await model?.loadForYou(interests: interests) }
        }
    }

    private func reload(force: Bool) async {
        await model?.load(
            watchlistIds: environment.watchlist.eventIds,
            interests: environment.settings.interests,
            force: force
        )
    }

    @ViewBuilder
    private func content(_ model: HomeViewModel) -> some View {
        switch model.state {
        case .loading where model.trending.isEmpty:
            FieldScroll {
                // The featured card's own shape: a 16:9 picture over its
                // caption, then rows. Nothing shifts when the data lands.
                VStack(alignment: .leading, spacing: Layout.Space.m) {
                    SkeletonBlock(height: nil, cornerRadius: 22)
                        .aspectRatio(16 / 9, contentMode: .fit)
                    SkeletonBlock(height: 18)
                    SkeletonBlock(width: 160, height: 12)
                }
                .padding(.bottom, Layout.Space.l)
                VStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { index in
                        if index > 0 { DottedRule() }
                        EventRowSkeleton(theme: theme)
                    }
                }
            }

        case .failed(let message) where model.trending.isEmpty:
            ScrollView {
                StateView.error(message, ink: theme.onField) {
                    Task { await reload(force: true) }
                }
                .padding(.top, 60)
            }
            .refreshable { await reload(force: true) }

        default:
            feed(model)
        }
    }

    private func feed(_ model: HomeViewModel) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Layout.Space.xxl) {
                Color.clear.frame(height: 0).id(Self.topID)

                if model.refreshFailed {
                    InlineNotice(
                        message: model.lastUpdated.map {
                            "Couldn't refresh · updated \(Format.relative($0).lowercased())"
                        } ?? "Couldn't refresh markets.",
                        actionTitle: "Retry"
                    ) {
                        Task { await reload(force: true) }
                    }
                    .padding(.horizontal, Layout.gutter)
                }

                if !model.featured.isEmpty {
                    featured(model.featured)
                }

                if !model.forYou.isEmpty {
                    section("For you", subtitle: interestSummary) {
                        RowGroup(items: model.forYou) { _, event in
                            rowButton(event) { CompactEventRow(event: event) }
                        }
                    }
                }

                if !model.watchlistEvents.isEmpty {
                    section("Watchlist", subtitle: nil) {
                        RowGroup(items: model.watchlistEvents) { _, event in
                            rowButton(event) { CompactEventRow(event: event) }
                        }
                    }
                }

                if !model.trending.isEmpty {
                    section("Trending", subtitle: "Most traded in 24 hours") {
                        RowGroup(items: Array(model.trending.prefix(10))) { index, event in
                            rowButton(event) { CompactEventRow(event: event, rank: index + 1) }
                        }
                    }
                }

                if !model.closingSoon.isEmpty {
                    section("Closing soon", subtitle: nil) {
                        RowGroup(items: model.closingSoon) { _, event in
                            rowButton(event) { CompactEventRow(event: event, detail: .closing) }
                        }
                    }
                }

                RiskNotice(compact: true, ink: theme.onField)
                    .padding(.horizontal, Layout.gutter)
            }
            .padding(.top, Layout.Space.s)
            .padding(.bottom, Layout.Size.tabBarClearance)
        }
        .refreshable { await reload(force: true) }
        .onChange(of: chrome?.reselections[.home]) { _, _ in
            withAnimation(Motion.standard) { proxy.scrollTo(Self.topID, anchor: .top) }
        }
        }
    }

    private static let topID = "home.top"

    /// "Politics, Crypto and Tech".
    private var interestSummary: String? {
        let names = environment.settings.interests.compactMap { id in
            ExploreViewModel.Category.all.first { $0.id == id }?.title
        }
        guard !names.isEmpty else { return nil }
        return names.formatted(.list(type: .and))
    }

    /// Cards that page one at a time, the neighbours peeking in at the
    /// edges and settling back as they leave the centre.
    private func featured(_ events: [Event]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: Layout.Space.m) {
                ForEach(events) { event in
                    Button { open(event) } label: {
                        FeaturedEventCard(event: event, width: nil)
                    }
                    .buttonStyle(PressableStyle())
                    .containerRelativeFrame(.horizontal) { width, _ in width - Layout.gutter * 2 - 24 }
                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                        content
                            .scaleEffect(phase.isIdentity ? 1 : 0.94)
                            .opacity(phase.isIdentity ? 1 : 0.75)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
    }

    @ViewBuilder
    private func section<Content: View>(
        _ title: String,
        subtitle: String?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            SectionHeader(title: title, subtitle: subtitle, ink: theme.onField)
                .padding(.horizontal, Layout.gutter)
            content()
                .padding(.horizontal, Layout.gutter)
        }
    }

    private func rowButton<RowLabel: View>(_ event: Event, @ViewBuilder label: () -> RowLabel) -> some View {
        Button { open(event) } label: { label() }
            .buttonStyle(PressableStyle())
            .contextMenu {
                Button {
                    environment.watchlist.toggle(event.id)
                    Haptics.toggle(environment.watchlist.contains(event.id),
                                   enabled: environment.settings.hapticsEnabled)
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
