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
    /// The cards at the top: games in play, then the biggest to come.
    private(set) var matches: [Event] = []
    /// Both game lists have answered at least once.
    private(set) var hasMatches = false
    /// Editorial picks, then the busiest markets, for today's call.
    private(set) var topStories: [Event] = []
    /// Games in progress.
    private(set) var live: [Event] = []
    @ObservationIgnored private var upcoming: [Event] = []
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

    /// Everything fetched, for the watchlist and today's call to reuse.
    private(set) var pool: [Event] = []
    private let gamma: GammaService
    private let clob: ClobService
    // Retain each visited topic while Home is alive. Only the visible one polls.
    @ObservationIgnored private var topics: [String: CategoryFeedModel] = [:]
    let newest: NewFeedModel
    let liveGames: LiveViewModel
    let sports: SportsFeedModel
    let crypto: CryptoFeedModel

    /// What a tab shows, made ready before the switch.
    func model(for id: String) -> any HomeTopicModel {
        switch id {
        case "new": newest
        case "live": liveGames
        case "sports": sports
        case "crypto": crypto
        default: topic(id)
        }
    }

    func topic(_ id: String) -> CategoryFeedModel {
        if let cached = topics[id] { return cached }
        let slug = ExploreViewModel.Category.all.first { $0.id == id }?.slug
        let topic = CategoryFeedModel(slug: slug, gamma: gamma, clob: clob)
        topics[id] = topic
        return topic
    }

    private var loadTask: Task<Void, Never>?
    private var watchlistRequest = 0
    /// Lists are still arriving after the first one showed.
    private(set) var isFilling = false

    init(gamma: GammaService, clob: ClobService) {
        self.gamma = gamma
        self.clob = clob
        newest = NewFeedModel(gamma: gamma, clob: clob)
        liveGames = LiveViewModel(gamma: gamma, clob: clob)
        sports = SportsFeedModel(gamma: gamma, clob: clob)
        crypto = CryptoFeedModel(gamma: gamma, clob: clob)
    }

    /// Every card's odds straight from the CLOB: Gamma's listings trail the
    /// order book by seconds to minutes (measured 2026-12-18: 1.55% listed,
    /// 0.75% trading). One batch for the whole page, about 0.2s, so it runs
    /// after every load and every few seconds while Home is on screen.
    func refreshPrices() async {
        let shown = matches + trending + endingSoon + watchlistEvents + forYou + movers.map(\.event)
        let tokens = shown.flatMap(\.displayedTokenIds) + movers.compactMap(\.market.yesTokenId)
        let prices = await clob.quotes(tokenIds: tokens)
        guard !prices.isEmpty, !Task.isCancelled else { return }
        // Only the lists whose prices actually moved are set: setting an
        // unchanged list still redraws everything that reads it.
        let next = (
            matches.map { $0.withLivePrices(prices) },
            trending.map { $0.withLivePrices(prices) },
            endingSoon.map { $0.withLivePrices(prices) },
            watchlistEvents.map { $0.withLivePrices(prices) },
            forYou.map { $0.withLivePrices(prices) },
            movers.map { $0.withLivePrices(prices) }
        )
        withAnimation(Motion.value) {
            if next.0 != matches { matches = next.0 }
            if next.1 != trending { trending = next.1 }
            if next.2 != endingSoon { endingSoon = next.2 }
            if next.3 != watchlistEvents { watchlistEvents = next.3 }
            if next.4 != forYou { forYou = next.4 }
            if next.5 != movers { movers = next.5 }
        }
    }

    /// The match cards alone, priced from the book before they first show.
    private func priceMatches(_ cards: [Event]) async -> [Event] {
        let prices = await clob.quotes(tokenIds: cards.flatMap(\.displayedTokenIds))
        return cards.map { $0.withLivePrices(prices) }
    }

    /// Four fetches in flight at once: the busiest 80 markets (trending,
    /// movers and ending soon are all drawn from these), Polymarket's
    /// editorial picks, games in progress and the biggest games to come. A
    /// fetch that fails leaves the sections it feeds as they were.
    func load(watchlistIds: [String], interests: [String] = [], force: Bool = false) async {
        if case .loaded = state, !force { return }
        loadTask?.cancel()

        state = trending.isEmpty ? .loading : state

        isFilling = true
        let task = Task {
            defer { if !Task.isCancelled { isFilling = false } }
            // Fixed child tasks let cancellation propagate without a dynamic task group.
            async let picks = try? gamma.events(limit: 12, sort: .volume24hr, featured: true)
            // Games have their own lists. Each brings 300 or more lines, so
            // leaving them out halves this download.
            async let popular = gamma.events(limit: 80, sort: .volume24hr, excludingTags: [GammaService.gamesTag])
            // On its own, so slow scores never hold the markets back.
            async let cards: Void = loadMatches()

            let featured = await picks
            let busiestResult: Result<[Event], Error>
            do { busiestResult = .success(try await popular) }
            catch { busiestResult = .failure(error) }
            guard !Task.isCancelled else { return }
            let busiest = try? busiestResult.get()
            if let busiest {
                let stories = HomeFeed.topStories(featured: featured ?? [], fallback: busiest)
                topStories = stories
                // Games have the cards and tabs of their own.
                trending = Array(HomeFeed.onePricePerCoin(
                    HomeFeed.trending(busiest.filter { !$0.isGame }, limit: 40)).prefix(6))
                movers = HomeFeed.movers(busiest + (featured ?? []))
                endingSoon = HomeFeed.endingSoon(busiest + (featured ?? []))
                pool = busiest + (featured ?? [])
            }

            await cards
            guard !Task.isCancelled else { return }
            refreshFailed = busiest == nil && featured == nil && !trending.isEmpty
            if busiest != nil || featured != nil { lastUpdated = Date() }
            if trending.isEmpty && topStories.isEmpty && matches.isEmpty {
                if case .failure(let error) = busiestResult {
                    state = .failed(ScreenProblem(error, fallback: "Couldn’t load markets. Pull down to try again."))
                } else {
                    // Both feeds answered, with nothing open to show.
                    state = .failed(ScreenProblem(
                        title: "No open markets right now",
                        message: "Polymarket isn’t listing anything we can show. Pull down to check again.",
                        icon: "tray", isCalm: true))
                }
            } else {
                state = .loaded
            }

            // What's on screen gets its real prices first; the sections
            // further down fill together, then get theirs.
            await refreshPrices()
            async let starred: Void = loadWatchlist(ids: watchlistIds)
            async let picked: Void = loadForYou(interests: interests)
            if force || newest.state != .loaded { await newest.load() }
            _ = await (starred, picked)
            guard !Task.isCancelled else { return }
            await refreshPrices()
        }
        loadTask = task
        await task.value
    }

    /// The cards at the top: both game lists together, at their real prices,
    /// so the row is dealt once and doesn't reshuffle as lists arrive.
    private func loadMatches() async {
        async let games = try? gamma.events(limit: 40, sort: .volume24hr, live: true)
        async let coming = try? gamma.upcomingGames()
        let playing = await games, soon = await coming
        guard !Task.isCancelled else { return }
        if let playing { live = HomeFeed.live(playing, limit: 40) }
        if let soon { upcoming = soon }
        let dealt = await priceMatches(HomeFeed.matches(live: live, upcoming: upcoming))
        guard !Task.isCancelled else { return }
        let next = HomeFeed.steady(matches, dealt)
        withAnimation(Motion.standard) {
            if next != matches { matches = next }
            hasMatches = true
        }
        // The Sports tab opens on these games while its longer list loads.
        sports.seed(live: live, upcoming: upcoming)
    }

    /// Scores and odds move by the minute; this refreshes only the games.
    /// Cards keep their places while the same games are on.
    func refreshLive() async {
        guard let games = try? await gamma.events(limit: 40, sort: .volume24hr, live: true) else { return }
        guard !Task.isCancelled else { return }
        live = HomeFeed.live(games, limit: 40)
        let next = await priceMatches(HomeFeed.matches(live: live, upcoming: upcoming))
        guard !Task.isCancelled else { return }
        let steady = HomeFeed.steady(matches, next)
        if steady != matches { withAnimation(Motion.standard) { matches = steady } }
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
        let gamma = gamma
        let lists: [[Event]] = await concurrentMap(Array(slugs)) { slug in
            let events = (try? await gamma.events(limit: 10, sort: .volume24hr, tagSlug: slug)) ?? []
            return events.filter { !$0.isSideListing && !$0.isSettled() }
        }
        guard !Task.isCancelled else { return }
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
        watchlistRequest += 1
        let request = watchlistRequest
        guard !ids.isEmpty else {
            watchlistEvents = []
            return
        }
        // Prefer events already in hand to avoid refetching.
        let wanted = Set(ids)
        let cached = (pool + live).filter { wanted.contains($0.id) }
        var byId = Dictionary(cached.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        let missing = ids.filter { byId[$0] == nil }
        let gamma = gamma
        let found: [Event?] = await concurrentMap(Array(missing.prefix(20))) { try? await gamma.event(id: $0) }
        for event in found.compactMap({ $0 }) { byId[event.id] = event }
        // One that couldn't be read just now stays as it was.
        for event in watchlistEvents where byId[event.id] == nil { byId[event.id] = event }
        // A star added or removed meanwhile has its own, newer request.
        guard request == watchlistRequest, !Task.isCancelled else { return }
        watchlistEvents = ids.compactMap { byId[$0] }
    }
}

// MARK: - View

/// Home: the front page of the markets.
///
/// The matches people are watching come first, as cards split at their
/// odds: games in play, then the biggest to come. Under them, what
/// everyone is trading, today's call, what is theirs, what is new and what
/// moved. The tabs turn the same page to New, Live, Sports, Crypto and the
/// other topics.
struct HomeView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?
    @State private var model: HomeViewModel?
    @State private var route: MarketRoute?
    @State private var removal: WatchlistStore.Removal?
    @State private var showsWatchlist = false
    @State private var showsPaper = false
    /// "home", or a category id from `ExploreViewModel.Category`.
    @State private var homeTab = "home"
    @State private var visibleTab = "home"
    @State private var loadingTab: String?
    @State private var showsMostTraded = ScreenshotRoute.is("most-traded")
    /// Scrolled past the match cards: the top bar gives way to the live one.
    @State private var isFolded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var league: LeagueStore.Shortcut? = ScreenshotRoute.is("league") ? LeagueStore.shortcuts.first : nil
    #if PERPS
    @State private var perp: PerpRoute?
    #endif
    private var theme: Palette.Theme { Palette.Tabs.fallback }

    private enum Anchor {
        static let top = "home.top"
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
            .navigationDestination(isPresented: $showsPaper) {
                if let paper = environment.paper.paper { PaperView(paper: paper) }
            }
            .navigationDestination(isPresented: $showsMostTraded) { CategoryPage(title: "Most traded", slug: nil) }
            #if PERPS
            .navigationDestination(item: $perp) { PerpMarketView(id: $0.id) }
            #endif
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
            #if DEBUG && PERPS
            if let current = ScreenshotRoute.current, current.hasPrefix("perp-") {
                if environment.perps.isEmpty { await environment.perps.load() }
                let base = ["perp-short", "perp-risky"].contains(current) ? "ETH" : current == "perp-company" ? "OPENAI" : "BTC"
                perp = environment.perps.board.markets.first { $0.instrument.base == base }.map { PerpRoute(id: $0.id) }
            }
            #endif
            if model == nil { model = HomeViewModel(gamma: environment.gamma, clob: environment.clob) }
            await reload(force: false)
            // After Home itself: the paper is for later, the odds are for now.
            await environment.paper.printIfNeeded()
            if ScreenshotRoute.paperPage != nil, environment.paper.today != nil { showsPaper = true }
            // Screenshot runs open the lead market, or its trade sheet, or
            // the busiest game with all its lines.
            if ScreenshotRoute.is("game") || ScreenshotRoute.is("game-lines") || ScreenshotRoute.is("combo-market") {
                for tag in ["nba", "nfl", "nhl", "epl", "ucl"] {
                    let events = (try? await environment.gamma.events(limit: 20, sort: .volume24hr, tagSlug: tag)) ?? []
                    if let game = events.first(where: { MarketBoard.isSports($0) && ($0.markets?.count ?? 0) > 3 }) {
                        route = MarketRoute(event: game, market: nil, autoOpenOutcome: nil)
                        break
                    }
                }
            }
            #if DEBUG
            if let tab = ScreenshotRoute.homeTopic { homeTab = tab }
            if let kind = ScreenshotRoute.sceneReplay { await openSceneGame(kind) }
            #endif
            let opensTrade = ScreenshotRoute.is("trade") || ScreenshotRoute.result != nil
            let opensMarket = ScreenshotRoute.is("market") || ScreenshotRoute.is("rules")
                || (ScreenshotRoute.current ?? "").hasPrefix("market-")
            if opensMarket || opensTrade,
               let event = (ScreenshotRoute.is("market-dates")
                            ? model?.pool.first { DatedOutcomes($0)?.passed.isEmpty == false } : nil)
                   ?? model?.topStories.first ?? model?.trending.first {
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
        if let pool = model?.pool, !pool.isEmpty { environment.calls.offer(from: pool) }
        await environment.calls.resolvePending()
    }

    /// The tabs across the top: what's popular, then the topics.
    private static let tabIDs: [String] = {
        var ids = ["home", "new", "live", "sports", "crypto", "politics", "economy", "culture",
                   "tech", "world", "geopolitics", "science"]
        #if PERPS
        ids.insert("perps", at: 3)
        #endif
        return ids
    }()

    private func homeTabs(_ model: HomeViewModel) -> [PulseTabs<String>.Item] {
        Self.tabIDs.map { id in
            let title = switch id {
            case "home": "Popular"
            case "live": "Live"
            default: ExploreViewModel.Category.all.first { $0.id == id }?.title ?? id.capitalized
            }
            return .init(id: id, title: title, isLive: id == "live" && !model.live.isEmpty)
        }
    }

    /// The live match that stays in sight once its card has scrolled away.
    private func foldedMatch(_ model: HomeViewModel) -> Event? {
        guard isFolded, homeTab == "home", visibleTab == "home" else { return nil }
        return model.matches.first(where: \.isLiveGame)
    }

    /// The top bar and the slim match are the same height, so one takes the
    /// other's place without moving the page under them.
    private func header(_ model: HomeViewModel) -> some View {
        let folded = foldedMatch(model)
        return VStack(spacing: 0) {
            if folded == nil {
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
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
            PulseTabs(items: homeTabs(model), selection: $homeTab, isUnderlined: true,
                      hapticsEnabled: environment.settings.hapticsEnabled)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Brand.hairline.opacity(0.6)).frame(height: 0.5)
                }
                .background(Brand.canvas)
                .zIndex(1)
            if let folded {
                Button { open(folded) } label: { MatchStrip(event: environment.scores.latest(folded), isCompact: true) }
                    .buttonStyle(PressableStyle())
                    .padding(.horizontal, Layout.gutter)
                    .frame(height: 56)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(height: 100, alignment: .top)
        .clipped()
        .animation(Motion.standard, value: folded == nil)
    }

    /// The header stays put over every tab; only the page under it changes.
    /// Each page is one scroll view from the first frame, so nothing under
    /// the header jumps as content arrives.
    private func page(_ model: HomeViewModel) -> some View {
        VStack(spacing: 0) {
            Observing { header(model) }
            .background(Brand.canvas.ignoresSafeArea(edges: .top))
            ZStack(alignment: .top) {
                if visibleTab == "home" {
                    feed(model)
                        // The feed disappears when a card pushes a market. Stop polling then.
                        .task {
                            // Back from a market: catch up now, not in ten seconds.
                            if model.state == .loaded { await model.refreshLive() }
                            var tick = 0
                            while !Task.isCancelled {
                                do { try await Task.sleep(for: .seconds(10)) } catch { return }
                                tick += 1
                                if tick % 3 == 0 { await model.refreshLive() }
                                else {
                                    await model.refreshPrices()
                                    await environment.calls.refreshPrice(clob: environment.clob)
                                }
                            }
                        }
                        .transition(.opacity)
                } else {
                    topicPage(model)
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
                let next = topicModel(requested, model)
                if next.state != .loaded, next.isEmpty {
                    if let list = next as? CategoryFeedModel { await list.load(rowsOnly: true) } else { await next.load() }
                }
            }
            guard !Task.isCancelled, requested == homeTab else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.17)) {
                visibleTab = requested
                isFolded = false
            }
        }
    }

    private func topicModel(_ id: String, _ model: HomeViewModel) -> any HomeTopicModel {
        #if PERPS
        if id == "perps" { return environment.perps }
        #endif
        return model.model(for: id)
    }

    @ViewBuilder
    private func topicPage(_ model: HomeViewModel) -> some View {
        switch visibleTab {
        case "new": NewTopic(model: model.newest) { open($0) }
        case "live": LiveTopic(model: model.liveGames) { open($0) }
        #if PERPS
        case "perps": PerpsTopic(store: environment.perps) { perp = PerpRoute(id: $0) }
        #endif
        case "sports": SportsTopic(model: model.sports) { open($0) }
        case "crypto":
            CryptoTopic(model: model.crypto, open: { open($0) },
                        openMarket: { route = MarketRoute(event: $0, market: $1) })
        default:
            let topic = model.topic(visibleTab)
            CategoryFeed(slug: topic.slug, onOpen: { route = $0 }, cached: topic)
        }
    }

    private func feed(_ model: HomeViewModel) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            Color.clear.frame(height: 0).id(Anchor.top)
            LazyVStack(alignment: .leading, spacing: Layout.Space.xxl) {
                if model.refreshFailed {
                    InlineNotice(
                        message: model.lastUpdated.map {
                            "Couldn’t refresh · updated \(Format.relative($0).lowercased())"
                        } ?? "Couldn’t refresh markets.",
                        actionTitle: "Retry"
                    ) {
                        Task { await reload(force: true) }
                    }
                    .padding(.horizontal, Layout.gutter)
                }

                // A page that failed says so once, with no placeholders under
                // it that look like something is still on its way.
                let hasFailed = if case .failed = model.state { true } else { false }
                if case .failed(let problem) = model.state, model.trending.isEmpty {
                    StateView.problem(problem, ink: theme.onField) {
                        Task { await reload(force: true) }
                    }
                    .padding(.top, Layout.Space.xxl)
                    .frame(maxWidth: .infinity)
                }

                if !model.matches.isEmpty {
                    let busiest = model.matches.filter { !$0.isLiveGame }
                        .max { ($0.volume24h ?? 0) < ($1.volume24h ?? 0) }?.id
                    CardRail(items: model.matches, height: MatchCard.height) { event in
                        rowButton(event) { MatchCard(event: environment.scores.latest(event), isMostTraded: event.id == busiest) }
                            .accessibilityIdentifier(event.isLiveGame ? "home.live.card" : "home.match.card")
                    }
                    .padding(.top, Layout.Space.m)
                    .transition(.opacity)
                } else if !model.hasMatches, !hasFailed, model.state == .idle || model.isFilling {
                    SkeletonBlock(height: MatchCard.height, cornerRadius: MatchCard.radius)
                        .padding(.horizontal, Layout.gutter)
                        .padding(.top, Layout.Space.m)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }

                if !model.matches.isEmpty {
                    ComboEntryRow()
                        .padding(.horizontal, Layout.gutter)
                        .padding(.top, -Layout.Space.m)
                }

                if let paper = environment.paper.today {
                    PaperCard(paper: paper) {
                        Haptics.selection(enabled: environment.settings.hapticsEnabled)
                        showsPaper = true
                    }
                    .padding(.horizontal, Layout.gutter)
                    .transition(.opacity)
                } else if environment.paper.isExpected, !hasFailed {
                    PaperCardSkeleton()
                        .padding(.horizontal, Layout.gutter)
                        .transition(.opacity)
                }

                if let resolved = environment.calls.freshlyResolved.first {
                    CallResolvedCard(entry: resolved) {
                        withAnimation(Motion.standard) { environment.calls.clearFreshlyResolved() }
                    }
                    .padding(.horizontal, Layout.gutter)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }

                if model.trending.isEmpty && !hasFailed && (model.isFilling || model.state == .idle) {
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
                    section("Most traded today", subtitle: nil, id: Anchor.trending,
                            seeAll: { showsMostTraded = true }) {
                        RowGroup(items: model.trending) { _, event in
                            rowButton(event) { CompactEventRow(event: event) }
                                .accessibilityIdentifier("home.trending.row")
                        }
                        .padding(.horizontal, Layout.gutter)
                    }
                }

                if let call = environment.calls.today {
                    DailyCallCard(call: call) {
                        route = MarketRoute(event: call.event, market: call.market, autoOpenOutcome: nil)
                    }
                    .padding(.horizontal, Layout.gutter)
                    .padding(.top, Layout.Space.s)
                    .id("home.dailyCall")
                    .accessibilityIdentifier("home.dailyCall")
                    .transition(.opacity)
                }

                if !model.watchlistEvents.isEmpty {
                    // The newest few; the whole list is a page of its own.
                    section("Watchlist", subtitle: nil, seeAll: model.watchlistEvents.count > 3 ? { showsWatchlist = true } : nil) {
                        rows(Array(model.watchlistEvents.prefix(3)))
                    }
                }

                if !model.newest.events.isEmpty {
                    section("New this week", subtitle: nil, seeAll: { homeTab = "new" }) {
                        RowGroup(items: Array(model.newest.events.prefix(4))) { _, event in
                            rowButton(event) { CompactEventRow(event: event, detail: .added) }
                        }
                        .padding(.horizontal, Layout.gutter)
                    }
                }

                if !model.movers.isEmpty {
                    section("Moving today", subtitle: "24h change", id: Anchor.movers) {
                        RowGroup(items: Array(model.movers.prefix(5))) { _, mover in
                            Button {
                                route = MarketRoute(event: mover.event, market: mover.market)
                            } label: { MoverRow(mover: mover) }
                                .buttonStyle(PressableStyle())
                        }
                        .padding(.horizontal, Layout.gutter)
                    }
                }

                leagueChips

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
        // Two marks, not one, so a finger resting at the edge can't make
        // the header flicker between its two forms.
        .onScrollGeometryChange(for: Int.self) { geometry in
            let y = geometry.contentOffset.y + geometry.contentInsets.top
            return y > 290 ? 2 : y > 230 ? 1 : 0
        } action: { _, zone in
            if zone == 2, !isFolded { isFolded = true }
            if zone == 0, isFolded { isFolded = false }
        }
        .onChange(of: chrome?.reselections[.home]) { _, _ in
            withAnimation(Motion.standard) { proxy.scrollTo(Anchor.top, anchor: .top) }
        }
        .task(id: model.trending.isEmpty) {
            // Screenshot runs only: the lower sections of the feed.
            guard !model.trending.isEmpty, let target = ScreenshotRoute.homeScroll else { return }
            try? await Task.sleep(for: .seconds(3))
            let anchor = switch target {
            case "bottom": Anchor.ending
            case "folded": Anchor.trending
            default: Anchor.movers
            }
            proxy.scrollTo(anchor, anchor: .top)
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
