import SwiftUI
import Observation
import PulseCore

@MainActor
@Observable
final class HomeViewModel {
    enum LoadState: Equatable {
        case idle, loading, loaded, failed(ScreenProblem)
    }

    private(set) var state: LoadState = .idle
    /// Editorial picks, then the busiest markets: the carousel at the top.
    private(set) var topStories: [Event] = []
    /// Games in progress.
    private(set) var live: [Event] = []
    /// Most traded in 24 hours, ranked.
    private(set) var trending: [Event] = []
    /// Biggest meaningful 24-hour swings.
    private(set) var movers: [HomeFeed.Mover] = []
    /// Busy markets settling within the week.
    private(set) var endingSoon: [Event] = []
    private(set) var watchlistEvents: [Event] = []
    /// Markets in the categories picked in onboarding, interleaved so no one
    /// interest crowds out the others.
    private(set) var forYou: [Event] = []
    /// The last refresh got nothing back while older markets are showing.
    private(set) var refreshFailed = false
    private(set) var lastUpdated: Date?

    /// Everything fetched, for the watchlist to reuse.
    private var pool: [Event] = []
    private let gamma: GammaService
    private let clob: ClobService
    // Retain each visited topic while Home is alive. Only the visible one polls.
    @ObservationIgnored private var topics: [String: CategoryFeedModel] = [:]

    func topic(_ id: String) -> CategoryFeedModel {
        if let cached = topics[id] { return cached }
        let slug = ExploreViewModel.Category.all.first { $0.id == id }?.slug
        let topic = CategoryFeedModel(slug: slug, gamma: gamma, clob: clob)
        topics[id] = topic
        return topic
    }

    private var loadTask: Task<Void, Never>?
    /// Lists are still arriving after the first one showed.
    private(set) var isFilling = false

    init(gamma: GammaService, clob: ClobService) {
        self.gamma = gamma
        self.clob = clob
    }

    /// Every card's odds straight from the CLOB: Gamma's listings trail the
    /// order book by seconds to minutes (measured 2026-12-18: 1.55% listed,
    /// 0.75% trading). One batch for the whole page, about 0.2s, so it runs
    /// after every load and every few seconds while Home is on screen.
    func refreshPrices() async {
        let shown = topStories + live + trending + endingSoon + watchlistEvents + forYou + movers.map(\.event)
        let tokens = shown.flatMap(\.displayedTokenIds) + movers.compactMap(\.market.yesTokenId)
        let prices = await clob.quotes(tokenIds: tokens)
        guard !prices.isEmpty, !Task.isCancelled else { return }
        // Only the lists whose prices actually moved are set: setting an
        // unchanged list still redraws everything that reads it.
        let next = (
            topStories.map { $0.withLivePrices(prices) },
            live.map { $0.withLivePrices(prices) },
            trending.map { $0.withLivePrices(prices) },
            endingSoon.map { $0.withLivePrices(prices) },
            watchlistEvents.map { $0.withLivePrices(prices) },
            forYou.map { $0.withLivePrices(prices) },
            movers.map { $0.withLivePrices(prices) }
        )
        withAnimation(Motion.value) {
            if next.0 != topStories { topStories = next.0 }
            if next.1 != live { live = next.1 }
            if next.2 != trending { trending = next.2 }
            if next.3 != endingSoon { endingSoon = next.3 }
            if next.4 != watchlistEvents { watchlistEvents = next.4 }
            if next.5 != forYou { forYou = next.5 }
            if next.6 != movers { movers = next.6 }
        }
    }

    /// The top stories alone, priced from the book before they first show.
    private func repriceStories() async {
        let prices = await clob.quotes(tokenIds: topStories.flatMap(\.displayedTokenIds))
        guard !prices.isEmpty, !Task.isCancelled else { return }
        let next = topStories.map { $0.withLivePrices(prices) }
        if next != topStories { topStories = next }
    }

    /// Three fetches in flight at once: the busiest 100 markets (trending,
    /// movers and ending soon are all drawn from these), Polymarket's
    /// editorial picks, and games in progress. A fetch that fails leaves the
    /// sections it feeds as they were.
    func load(watchlistIds: [String], interests: [String] = [], force: Bool = false) async {
        if case .loaded = state, !force { return }
        loadTask?.cancel()

        state = trending.isEmpty ? .loading : state

        isFilling = true
        let task = Task {
            defer { if !Task.isCancelled { isFilling = false } }
            // Fixed child tasks let cancellation propagate without a dynamic task group.
            async let picks = try? gamma.events(limit: 12, sort: .volume24hr, featured: true)
            async let games = try? gamma.events(limit: 40, sort: .volume24hr, live: true)
            async let popular = gamma.events(limit: 100, sort: .volume24hr)
            let featured = await picks
            guard !Task.isCancelled else { return }
            if let featured, !featured.isEmpty {
                topStories = HomeFeed.topStories(featured: featured, fallback: [])
                state = .loaded
                await repriceStories()
            }
            if let current = await games, !Task.isCancelled { live = HomeFeed.live(current) }
            let busiestResult: Result<[Event], Error>
            do { busiestResult = .success(try await popular) }
            catch { busiestResult = .failure(error) }
            guard !Task.isCancelled else { return }
            let busiest = try? busiestResult.get()
            if let busiest {
                let stories = HomeFeed.topStories(featured: featured ?? [], fallback: busiest)
                topStories = stories
                trending = HomeFeed.trending(busiest, excluding: Set(stories.map(\.id)), limit: 14)
                movers = HomeFeed.movers(busiest + (featured ?? []))
                endingSoon = HomeFeed.endingSoon(busiest + (featured ?? []))
                pool = busiest + (featured ?? [])
            }

            refreshFailed = busiest == nil && featured == nil && !trending.isEmpty
            if busiest != nil || featured != nil { lastUpdated = Date() }
            if trending.isEmpty && topStories.isEmpty {
                if case .failure(let error) = busiestResult {
                    state = .failed(ScreenProblem(error, fallback: "Couldn't load markets. Pull down to try again."))
                } else {
                    // Both feeds answered, with nothing open to show.
                    state = .failed(ScreenProblem(
                        title: "No open markets right now",
                        message: "Polymarket isn't listing anything we can show. Pull down to check again.",
                        icon: "tray", isCalm: true))
                }
            } else {
                state = .loaded
            }

            await loadWatchlist(ids: watchlistIds)
            await loadForYou(interests: interests)
            await refreshPrices()
        }
        loadTask = task
        await task.value
    }

    /// Scores and odds move by the minute; this refreshes only the games.
    func refreshLive() async {
        guard let games = try? await gamma.events(limit: 40, sort: .volume24hr, live: true) else { return }
        let prices = await clob.quotes(tokenIds: games.flatMap(\.displayedTokenIds))
        guard !Task.isCancelled else { return }
        let next = HomeFeed.live(games).map { $0.withLivePrices(prices) }
        if next != live { withAnimation(Motion.standard) { live = next } }
    }

    /// Up to three interests, six markets each. A failed
    /// interest is skipped rather than failing the section.
    func loadForYou(interests: [String]) async {
        let slugs = interests.prefix(3).compactMap { id in
            ExploreViewModel.Category.all.first { $0.id == id }?.slug
        }
        guard !slugs.isEmpty else {
            forYou = []
            return
        }
        var lists: [[Event]] = []
        for slug in slugs {
            let events = (try? await gamma.events(limit: 10, sort: .volume24hr, tagSlug: slug)) ?? []
            guard !Task.isCancelled else { return }
            lists.append(events.filter { !$0.isSideListing && !$0.isSettled() })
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

    func loadWatchlist(ids: [String]) async {
        guard !ids.isEmpty else {
            watchlistEvents = []
            return
        }
        // Prefer events already in hand to avoid refetching.
        let wanted = Set(ids)
        let cached = (pool + live).filter { wanted.contains($0.id) }
        var byId = Dictionary(cached.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        let missing = ids.filter { byId[$0] == nil }
        for id in missing.prefix(20) {
            guard !Task.isCancelled else { return }
            if let event = try? await gamma.event(id: id) { byId[event.id] = event }
        }
        guard !Task.isCancelled else { return }
        watchlistEvents = ids.compactMap { byId[$0] }
    }
}

// MARK: - View

/// Home: the front page of the markets.
///
/// Ordered by what someone opening the app wants first: the stories that
/// matter today, what is happening right now, what everyone is trading,
/// what just moved, then what is theirs. Chips at the top jump to each
/// section. Cards are soft panels for the lead and the live games; ranked
/// lists sit on the page between dotted rules. Colour only means Yes, No
/// or live.
struct HomeView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?
    @State private var model: HomeViewModel?
    @State private var route: MarketRoute?
    @State private var removal: WatchlistStore.Removal?
    @State private var showsWatchlist = false
    /// "home", or a category id from `ExploreViewModel.Category`.
    @State private var homeTab = "home"
    @State private var visibleTab = "home"
    @State private var loadingTab: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var league: LeagueStore.Shortcut?
    private var theme: Palette.Theme { Palette.Tabs.fallback }

    private enum Anchor {
        static let top = "home.top"
        static let live = "home.live"
        static let trending = "home.trending"
        static let movers = "home.movers"
        static let ending = "home.ending"
        static let forYou = "home.foryou"
    }

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    Observing { page(model) }
                } else {
                    Color.clear
                }
            }
            .background(Brand.canvas.ignoresSafeArea())
            .watchlistUndo($removal)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showsWatchlist) { WatchlistView() }
            .navigationDestination(item: $league) { league in
                CategoryPage(title: league.title, slug: league.tagSlug)
            }
            .navigationDestination(item: $route) { route in
                MarketDetailView(
                    event: route.event,
                    initialMarket: route.market,
                    autoOpenOutcome: route.autoOpenOutcome
                )
            }
        }
        .task {
            environment.leagues.load()
            if model == nil { model = HomeViewModel(gamma: environment.gamma, clob: environment.clob) }
            await reload(force: false)
            // Screenshot runs open the lead market, or its trade sheet, or
            // the busiest game with all its lines.
            if ScreenshotRoute.is("game") || ScreenshotRoute.is("game-lines") {
                for tag in ["nba", "nfl", "nhl", "epl", "ucl"] {
                    let events = (try? await environment.gamma.events(limit: 20, sort: .volume24hr, tagSlug: tag)) ?? []
                    if let game = events.first(where: { MarketBoard.isSports($0) && ($0.markets?.count ?? 0) > 3 }) {
                        route = MarketRoute(event: game, market: nil, autoOpenOutcome: nil)
                        break
                    }
                }
            }
            #if DEBUG
            if let kind = ScreenshotRoute.sceneReplay { await openSceneGame(kind) }
            #endif
            let opensTrade = ScreenshotRoute.is("trade") || ScreenshotRoute.result != nil
            let opensMarket = ScreenshotRoute.is("market") || ScreenshotRoute.is("market-lower")
                || ScreenshotRoute.is("market-bottom")
            if opensMarket || opensTrade,
               let event = model?.topStories.first ?? model?.trending.first {
                route = MarketRoute(
                    event: event,
                    market: event.primaryMarket,
                    autoOpenOutcome: opensTrade ? true : nil
                )
            }
        }
        // The feed's scroll reader is absent while a topic is selected.
        // Keep the tab-bar Home action available across the entire stack.
        .onChange(of: chrome?.reselections[.home]) { _, _ in
            if homeTab != "home" { homeTab = "home" }
        }
        // A star added or removed anywhere shows here at once.
        .onChange(of: environment.watchlist.orderedIds) { _, ids in
            Task { await model?.loadWatchlist(ids: ids) }
        }
        .onChange(of: environment.settings.interests) { _, interests in
            Task { await model?.loadForYou(interests: interests) }
        }
    }

    #if DEBUG
    /// A big game of the sport whose scene is scripted, for screenshots.
    /// Any open one will do: the replay supplies the action.
    private func openSceneGame(_ kind: SceneKind) async {
        let tags: [String]
        switch kind {
        case .soccer: tags = ["epl", "ucl", "lal", "sea", "bun", "fl1", "soccer"]
        case .basketball: tags = ["nba", "cbb", "basketball"]
        case .tennis: tags = ["atp", "wta", "tennis"]
        case .football: tags = ["nfl", "cfb"]
        case .hockey: tags = ["nhl", "hockey"]
        }
        for tag in tags {
            let events = (try? await environment.gamma.events(limit: 30, sort: .volume24hr, tagSlug: tag)) ?? []
            let game = events.first { event in
                event.teams?.count == 2 && event.ended != true
                    && SceneLines.lines(for: event)?.kind == kind
            }
            if let game {
                route = MarketRoute(event: game, market: nil, autoOpenOutcome: nil)
                return
            }
        }
    }
    #endif

    private func reload(force: Bool) async {
        await model?.load(
            watchlistIds: environment.watchlist.orderedIds,
            interests: environment.settings.interests,
            force: force
        )
    }

    /// The tabs across the top: Home's own front page, then the topics.
    private static let tabIDs = ["home", "sports", "politics", "crypto", "economy", "culture", "tech",
                                 "world", "geopolitics", "science"]

    private var homeTabs: [PulseTabs<String>.Item] {
        Self.tabIDs.map { id in
            let category = ExploreViewModel.Category.all.first { $0.id == id }
            return .init(id: id,
                         title: id == "home" ? "Home" : category?.title ?? id.capitalized,
                         symbol: id == "home" ? "house" : category?.icon)
        }
    }

    /// The header stays put over every tab; only the page under it changes.
    /// Each page is one scroll view from the first frame, so nothing under
    /// the header jumps as content arrives.
    private func page(_ model: HomeViewModel) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                TopBar {
                    HStack(spacing: Layout.Space.s) {
                        PulseMark(size: 26)
                        Text("Pulse")
                            .font(Typography.title)
                            .tracking(Typography.displayTracking)
                            .foregroundStyle(Brand.ink)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Pulse")
                    .accessibilityAddTraits(.isHeader)
                }
                PulseTabs(items: homeTabs, selection: $homeTab,
                              hapticsEnabled: environment.settings.hapticsEnabled)
            }
            .background(Brand.canvas.ignoresSafeArea(edges: .top))
            ZStack(alignment: .top) {
                if visibleTab == "home" {
                    feed(model)
                        // The feed disappears when a card pushes a market. Stop polling then.
                        .task {
                            var tick = 0
                            while !Task.isCancelled {
                                do { try await Task.sleep(for: .seconds(10)) } catch { return }
                                tick += 1
                                if tick % 3 == 0 { await model.refreshLive() }
                                else { await model.refreshPrices() }
                            }
                        }
                        .transition(.opacity)
                } else {
                    let topic = model.topic(visibleTab)
                    CategoryFeed(slug: topic.slug, onOpen: { route = $0 }, cached: topic)
                        .id(visibleTab)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(visibleTab == homeTab)
            .accessibilityHidden(visibleTab != homeTab)
            .overlay(alignment: .top) {
                if visibleTab != homeTab && loadingTab == homeTab {
                    ProgressView().padding(10).background(.regularMaterial, in: Circle())
                        .padding(.top, 12).accessibilityLabel("Loading markets")
                }
            }
        }
        .task(id: homeTab) {
            // Avoid a single-frame spinner on cached or fast responses.
            loadingTab = nil
            let selected = homeTab
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled, selected == homeTab, selected != visibleTab { loadingTab = selected }
        }
        // Leave the current rows mounted while the next topic loads. Only
        // the latest tap may commit a switch. The header never transitions.
        .task(id: homeTab) {
            let requested = homeTab
            guard requested != visibleTab else { return }
            if requested != "home" {
                let topic = model.topic(requested)
                if topic.state != .loaded { await topic.load(rowsOnly: true) }
            }
            guard !Task.isCancelled, requested == homeTab else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.17)) {
                visibleTab = requested
            }
        }
    }

    private func feed(_ model: HomeViewModel) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Layout.Space.xxl + 4) {
                Color.clear.frame(height: 0).id(Anchor.top)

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

                if !model.topStories.isEmpty {
                    carousel(model.topStories) { event in
                        TopStoryCard(
                            event: event,
                            onOpen: { open(event) },
                            onBuy: { market, yes in
                                Haptics.selection(enabled: environment.settings.hapticsEnabled)
                                route = MarketRoute(event: event, market: market, autoOpenOutcome: yes)
                            }
                        )
                    }
                } else if case .failed(let problem) = model.state, model.trending.isEmpty {
                    StateView.problem(problem, ink: theme.onField) {
                        Task { await reload(force: true) }
                    }
                    .padding(.top, Layout.Space.xxl)
                    .frame(maxWidth: .infinity)
                } else if model.isFilling || model.state == .idle || model.state == .loading {
                    // The lead card's own shape, so nothing shifts when it lands.
                    SkeletonBlock(height: 300, cornerRadius: Layout.Radius.card)
                        .padding(.horizontal, Layout.gutter)
                }

                leagueChips

                if !model.live.isEmpty {
                    section("Live", subtitle: nil, id: Anchor.live) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: Layout.Space.m) {
                                ForEach(model.live) { event in
                                    NavigationLink {
                                        MarketDetailView(event: event, initialMarket: event.primaryMarket)
                                    } label: {
                                        LiveGameCard(event: event)
                                            .contentShape(Rectangle())
                                    }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityIdentifier("home.live.card")
                                    .buttonStyle(PressableStyle())
                                }
                            }
                        }
                        .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
                        .scrollClipDisabled()
                    }
                }

                if !model.watchlistEvents.isEmpty {
                    // The newest few; the whole list is a page of its own.
                    section("Watchlist", subtitle: nil, seeAll: model.watchlistEvents.count > 3 ? { showsWatchlist = true } : nil) {
                        rows(Array(model.watchlistEvents.prefix(3)))
                    }
                }

                if model.trending.count > 6 {
                    section("Most traded", subtitle: nil) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: Layout.Space.m) {
                                ForEach(model.trending.prefix(6)) { event in
                                    Button { open(event) } label: { PopularCard(event: event) }
                                        .buttonStyle(PressableStyle())
                                }
                            }
                        }
                        .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
                        .scrollClipDisabled()
                    }
                }

                if model.trending.isEmpty && (model.isFilling || model.state == .idle) {
                    // The busiest list is the heaviest; its rows hold their
                    // place until it lands, so nothing jumps.
                    VStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { index in
                            if index > 0 { DottedRule() }
                            EventRowSkeleton(theme: theme)
                        }
                    }
                    .padding(.horizontal, Layout.gutter)
                    .transition(.opacity)
                }

                if !model.trending.isEmpty {
                    section("Trending", subtitle: "By 24h volume", id: Anchor.trending) {
                        // The six busiest are the Popular cards above; the
                        // list carries on from seventh.
                        RowGroup(items: Array(model.trending.count > 6 ? model.trending.dropFirst(6) : model.trending[...])) { index, event in
                            rowButton(event) {
                                CompactEventRow(event: event, rank: index + 1 + (model.trending.count > 6 ? 6 : 0))
                            }
                        }
                        .padding(.horizontal, Layout.gutter)
                    }
                }

                if !model.movers.isEmpty {
                    section("Biggest movers", subtitle: "24h change", id: Anchor.movers) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: Layout.Space.m) {
                                ForEach(model.movers) { mover in
                                    Button {
                                        route = MarketRoute(event: mover.event, market: mover.market)
                                    } label: { MoverCard(mover: mover) }
                                        .buttonStyle(PressableStyle())
                                }
                            }
                        }
                        .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
                        .scrollClipDisabled()
                    }
                }

                if !model.forYou.isEmpty {
                    section("For you", subtitle: interestSummary, id: Anchor.forYou) {
                        rows(model.forYou)
                    }
                }

                if !model.endingSoon.isEmpty {
                    section("Ending soon", subtitle: "This week", id: Anchor.ending) {
                        RowGroup(items: model.endingSoon) { _, event in
                            rowButton(event) { CompactEventRow(event: event, detail: .closing) }
                        }
                        .padding(.horizontal, Layout.gutter)
                    }
                }
            }
            .padding(.top, Layout.Space.xs)
            .padding(.bottom, Layout.Size.tabBarClearance + Layout.Space.l)
        }
        .refreshable { await reload(force: true) }
        .onChange(of: chrome?.reselections[.home]) { _, _ in
            withAnimation(Motion.standard) { proxy.scrollTo(Anchor.top, anchor: .top) }
        }
        .task(id: model.trending.isEmpty) {
            // Screenshot runs only: the lower sections of the feed.
            guard !model.trending.isEmpty, let target = ScreenshotRoute.homeScroll else { return }
            try? await Task.sleep(for: .seconds(3))
            proxy.scrollTo(target == "bottom" ? Anchor.ending : Anchor.movers, anchor: .top)
        }
        }
    }

    /// Leagues as circles with their own icons, each opening its markets.
    private var leagueChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: Layout.Space.s) {
                ForEach(LeagueStore.shortcuts) { shortcut in
                    Button {
                        Haptics.selection(enabled: environment.settings.hapticsEnabled)
                        league = shortcut
                    } label: {
                        HStack(spacing: Layout.Space.s) {
                            LeagueIcon(url: environment.leagues.league(shortcut.iconCode)?.imageURL,
                                       symbol: shortcut.symbol, size: 26, plain: true)
                            Text(shortcut.title)
                                .font(Typography.subheadlineMedium)
                                .foregroundStyle(Brand.ink)
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .padding(.leading, Layout.Space.s)
                        .padding(.trailing, Layout.Space.m + 2)
                        .frame(height: 40)
                        .background(Capsule().fill(Brand.card))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("\(shortcut.title) markets")
                }
            }
        }
        .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
        .scrollClipDisabled()
    }

    /// "Politics, Crypto and Tech".
    private var interestSummary: String? {
        let names = environment.settings.interests.compactMap { id in
            ExploreViewModel.Category.all.first { $0.id == id }?.title
        }
        guard !names.isEmpty else { return nil }
        return names.formatted(.list(type: .and))
    }

    /// Cards that page one at a time, the next one peeking in at the edge.
    private func carousel<Card: View>(_ events: [Event], @ViewBuilder card: @escaping (Event) -> Card) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: Layout.Space.m) {
                ForEach(events) { event in
                    card(event)
                        .containerRelativeFrame(.horizontal) { width, _ in width - Layout.gutter * 2 - 20 }
                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                            content.scaleEffect(phase.isIdentity ? 1 : 0.96)
                        }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
    }

    private func rows(_ events: [Event]) -> some View {
        RowGroup(items: events) { _, event in
            rowButton(event) { CompactEventRow(event: event) }
        }
        .padding(.horizontal, Layout.gutter)
    }

    /// A heading and its content. Content handles its own horizontal
    /// margins, so horizontal rails can run to the screen edge.
    @ViewBuilder
    private func section<Content: View>(
        _ title: String,
        subtitle: String?,
        id: String? = nil,
        seeAll: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            SectionHeader(title: title, subtitle: subtitle, ink: theme.onField) {
                if let seeAll {
                    Button("See all", action: seeAll)
                        .font(Typography.subheadlineMedium)
                        .foregroundStyle(Brand.inkSecondary)
                        .buttonStyle(PressableStyle())
                }
            }
            .padding(.horizontal, Layout.gutter)
            content()
        }
        .id(id ?? title)
    }

    private func rowButton<RowLabel: View>(_ event: Event, @ViewBuilder label: () -> RowLabel) -> some View {
        Button { open(event) } label: { label() }
            .buttonStyle(PressableStyle())
            .contextMenu {
                Button {
                    removal = environment.watchlist.toggle(event.id)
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

    // Route identity must not depend on thousands of changing odds and book fields.
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var id: String { "\(event.id)-\(market?.id ?? "")-\(autoOpenOutcome.map(String.init) ?? "none")" }
}
