import SwiftUI
import Observation
import PulseCore

/// The games and season markets of all sports, one sport or one league.
/// Each keeps its own page, so going back to one is instant.
@MainActor
@Observable
final class SportsFeedModel: HomeTopicModel {
    enum Scope: Hashable {
        case all, sport(SportFamily), league(SportLeague)

        /// Tags any one of which puts a market here.
        var tagIds: [Int] {
            switch self {
            case .all: []
            case .sport(let family): family.tagIds
            case .league(let league): league.primaryTagId.map { [$0] } ?? []
            }
        }
    }

    struct Page {
        var live: [Event] = []
        var upcoming: [Event] = []
        /// Champions, awards and other questions that take a season to answer.
        var season: [Event] = []
        var state: TopicState = .loading
        /// How many coming games are on the page, and whether Polymarket
        /// has more after the ones loaded.
        var shown = SportsFeedModel.step
        var loadedPages = 1
        var hasMore = false
        var loadedAt = Date.distantPast

        var isEmpty: Bool { live.isEmpty && upcoming.isEmpty && season.isEmpty }
    }

    nonisolated static let step = 16
    /// How long the list of coming games stands before it is read again.
    /// Scores and odds move in between; kick-off times don't.
    private static let listLife: TimeInterval = 150

    private(set) var family: SportFamily?
    private(set) var league: SportLeague?
    private(set) var isLoadingMore = false
    private var pages: [Scope: Page] = [:]

    var scope: Scope {
        if let league { return .league(league) }
        return family.map(Scope.sport) ?? .all
    }
    var page: Page { pages[scope] ?? Page() }
    var state: TopicState { page.state }
    var isEmpty: Bool { page.isEmpty }
    /// The games of the whole sport, whichever of its leagues is picked: the
    /// row of leagues follows these, so choosing one never changes the row.
    var sportGames: [Event] {
        let page = pages[family.map(Scope.sport) ?? .all] ?? Page()
        return page.live + page.upcoming
    }
    /// Whether there is more behind "More games".
    var hasMoreGames: Bool { page.upcoming.count > page.shown || page.hasMore }

    private let gamma: GammaService
    private let clob: ClobService

    init(gamma: GammaService, clob: ClobService) {
        self.gamma = gamma
        self.clob = clob
    }

    /// Games Home already has, so the tab never opens on a spinner.
    func seed(live playing: [Event], upcoming soon: [Event]) {
        guard (pages[.all] ?? Page()).isEmpty else { return }
        var page = Page()
        page.live = playing.filter { !$0.gameSides.isEmpty }
        page.upcoming = HomeFeed.upcoming(soon)
        pages[.all] = page
    }

    func pick(_ family: SportFamily?, _ league: SportLeague?) {
        self.family = family
        self.league = league
    }

    // MARK: Loading

    func load() async {
        let scope = scope
        async let playing = fetchLive(scope)
        async let longer = fetchSeason(scope)
        let games = await fetchGames(scope)
        let live = await playing, season = await longer
        guard !Task.isCancelled else { return }

        var problem: ScreenProblem?
        if case .failure(let error) = games {
            if case .cancelled? = error as? APIError { return }
            problem = ScreenProblem(error, fallback: "Couldn’t load games. Pull down to try again.")
        }
        await update(scope) { page in
            if let live { page.live = live }
            if let season { page.season = season }
            if let list = try? games.get() {
                let isLeague = if case .league = scope { true } else { false }
                // Games from later pages stay, so nobody's list shrinks.
                page.upcoming = HomeFeed.upcoming(Self.unique(list + (page.loadedPages > 1 ? page.upcoming : [])))
                if page.loadedPages == 1 { page.hasMore = isLeague && list.count == GammaService.gamesPage }
                page.loadedAt = Date()
                // A race or a card of fights has no two sides to draw as a game.
                if scope != .all, season != nil {
                    page.season = Self.unique(Self.questions(list.filter { $0.gameSides.count < 2 }) + page.season)
                }
            }
            page.state = if let problem, page.isEmpty { .failed(problem) } else { .loaded }
        }
    }

    /// Every half a minute: what's being played now, and the whole list only
    /// when it is getting old. The list is most of a megabyte.
    func catchUp() async {
        let scope = scope
        guard let page = pages[scope], page.state == .loaded,
              Date().timeIntervalSince(page.loadedAt) < Self.listLife else { return await load() }
        guard let live = await fetchLive(scope), !Task.isCancelled else { return }
        let playing = Set(live.map(\.id))
        await update(scope) { page in
            page.live = live
            page.upcoming = HomeFeed.upcoming(page.upcoming).filter { !playing.contains($0.id) }
        }
    }

    func refreshPrices() async {
        guard !page.isEmpty else { return }
        await update(scope) { _ in }
    }

    /// Shows more of the coming games, fetching the next page when the ones
    /// loaded run out.
    func more() async {
        let scope = scope, page = page
        guard !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        guard page.shown + Self.step > page.upcoming.count, page.hasMore else {
            return await update(scope) { $0.shown += Self.step }
        }
        guard let list = try? await gamma.leagueGames(tagIds: scope.tagIds, page: page.loadedPages),
              !Task.isCancelled else { return }
        await update(scope) { page in
            page.shown += Self.step
            page.upcoming = HomeFeed.upcoming(Self.unique(page.upcoming + list))
            page.loadedPages += 1
            page.hasMore = list.count == GammaService.gamesPage
        }
    }

    /// Changes a page and puts it up at the order book's prices for what it
    /// shows. The change is made again on the page as it is when the prices
    /// arrive, so two updates at once don't undo each other.
    private func update(_ scope: Scope, _ change: (inout Page) -> Void) async {
        var next = pages[scope] ?? Page()
        change(&next)
        let tokens = (next.live + next.upcoming.prefix(next.shown) + next.season).flatMap(\.displayedTokenIds)
        let prices = await clob.quotes(tokenIds: tokens)
        guard !Task.isCancelled else { return }
        next = pages[scope] ?? Page()
        change(&next)
        next.live = next.live.map { $0.withLivePrices(prices) }
        next.upcoming = next.upcoming.map { $0.withLivePrices(prices) }
        next.season = next.season.map { $0.withLivePrices(prices) }
        pages[scope] = next
    }

    // MARK: Requests

    private func fetchGames(_ scope: Scope) async -> Result<[Event], Error> {
        do {
            switch scope {
            case .all:
                return .success(try await gamma.upcomingGames(within: 48 * 3600, limit: 60))
            case .sport:
                // The week's busiest; its leagues have the rest.
                return .success(try await gamma.events(limit: GammaService.gamesPage, tagIds: scope.tagIds,
                                                       startsAfter: Date(),
                                                       startsBefore: Date().addingTimeInterval(7 * 86_400)))
            case .league:
                return .success(try await gamma.leagueGames(tagIds: scope.tagIds))
            }
        } catch { return .failure(error) }
    }

    private func fetchLive(_ scope: Scope) async -> [Event]? {
        guard let list = try? await gamma.events(limit: 40, sort: .volume24hr, tagIds: scope.tagIds, live: true)
        else { return nil }
        return HomeFeed.live(list, limit: scope == .all ? 12 : 40).filter { !$0.gameSides.isEmpty }
    }

    private func fetchSeason(_ scope: Scope) async -> [Event]? {
        guard let list = try? await gamma.events(limit: 24, sort: .volume24hr, tagSlug: scope == .all ? "sports" : nil,
                                                 tagIds: scope.tagIds, excludingTags: [GammaService.gamesTag])
        else { return nil }
        return Array(Self.questions(list.filter { !$0.isGame }).prefix(scope == .all ? 10 : 20))
    }

    private static func questions(_ list: [Event]) -> [Event] {
        list.filter { !$0.isSideListing && !$0.isLiveGame && !$0.isSettled() && !$0.openMarkets.isEmpty }
    }

    private static func unique(_ list: [Event]) -> [Event] {
        var seen = Set<String>()
        return list.filter { seen.insert($0.id).inserted }
    }
}

// MARK: - The page

struct SportsTopic: View {
    let model: SportsFeedModel
    let open: (Event) -> Void

    var body: some View {
        TopicPage(model: model, reloadTicks: 3, emptyTitle: emptyTitle,
                  emptyMessage: "Markets show here as soon as Polymarket lists them.") {
            SportPicker(family: model.family, league: model.league, games: model.sportGames) { family, league in
                model.pick(family, league)
            }
        } content: {
            let page = model.page
            if model.scope == .all {
                ComboEntryRow().padding(.horizontal, Layout.gutter)
            }
            if !page.live.isEmpty {
                VStack(alignment: .leading, spacing: Layout.Space.m) {
                    TopicHeading(title: "Live now", note: Self.count(page.live.count))
                    StripList(games: page.live, open: open)
                }
            }
            ForEach(HomeFeed.fixtures(Array(page.upcoming.prefix(page.shown)))) { day in
                VStack(alignment: .leading, spacing: Layout.Space.m) {
                    TopicHeading(title: day.games.first?.gameStart.map(MatchFace.day) ?? "Soon")
                    StripList(games: day.games, open: open)
                }
            }
            if model.hasMoreGames {
                Button { Task { await model.more() } } label: {
                    Text("More games")
                        .opacity(model.isLoadingMore ? 0 : 1)
                        .overlay { if model.isLoadingMore { ProgressView() } }
                        .font(Typography.subheadlineMedium)
                        .foregroundStyle(Brand.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Capsule().fill(Brand.card))
                }
                .buttonStyle(PressableStyle())
                .disabled(model.isLoadingMore)
                .padding(.horizontal, Layout.gutter)
            }
            if !page.season.isEmpty {
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    TopicHeading(title: page.live.isEmpty && page.upcoming.isEmpty ? "Open markets" : "All season")
                    RowGroup(items: page.season) { _, event in
                        Button { open(event) } label: { CompactEventRow(event: event, showsCategory: false) }
                            .buttonStyle(PressableStyle())
                    }
                    .padding(.horizontal, Layout.gutter)
                }
            }
        }
        // Another sport or league: its page may be new, or a while old.
        .onChange(of: model.scope) { _, _ in Task { await model.catchUp() } }
    }

    private var emptyTitle: String {
        if let league = model.league { return "No open \(league.title) markets" }
        return model.family.map { "No open \($0.title.lowercased()) markets" } ?? "No games right now"
    }

    private static func count(_ n: Int) -> String { n == 1 ? "1 game" : "\(n) games" }
}
