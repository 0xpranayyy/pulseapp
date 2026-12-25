import SwiftUI
import Observation
import PulseCore

// The pages under Home's tabs that are more than a list of markets: New,
// Live, Sports and Crypto. Each keeps its model while Home is alive, so
// coming back to a tab is instant.

enum TopicState: Equatable { case loading, loaded, failed(ScreenProblem) }

@MainActor
protocol HomeTopicModel: AnyObject {
    var state: TopicState { get }
    var isEmpty: Bool { get }
    func load() async
    func refreshPrices() async
}

// MARK: - The page

/// One scroll view with a topic's loading, error and empty states, its
/// refresh, and its price updates while it is on screen.
struct TopicPage<Content: View>: View {
    let model: any HomeTopicModel
    /// Reload the list, not just its prices, every this many ten-second ticks.
    var reloadTicks = 6
    var emptyTitle = "Nothing open here"
    var emptyMessage = "New markets in this topic show up here."
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Layout.Space.xl) {
                Observing { page }
            }
            .padding(.top, Layout.Space.l)
            .padding(.bottom, Layout.Size.tabBarClearance + Layout.Space.l)
        }
        .refreshable { await model.load() }
        .task {
            if model.state == .loaded { await model.refreshPrices() } else { await model.load() }
            var ticks = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
                ticks += 1
                if ticks.isMultiple(of: reloadTicks) { await model.load() } else { await model.refreshPrices() }
            }
        }
    }

    @ViewBuilder private var page: some View {
        switch model.state {
        case .loading where model.isEmpty:
            TopicSkeleton()
        case .failed(let problem) where model.isEmpty:
            StateView.problem(problem) { Task { await model.load() } }
                .padding(.top, Layout.Space.xxl)
                .frame(maxWidth: .infinity)
        default:
            if model.isEmpty {
                StateView(icon: "tray", title: emptyTitle, message: emptyMessage, mood: .zzz)
                    .padding(.top, Layout.Space.xxl)
                    .frame(maxWidth: .infinity)
            } else {
                content()
            }
        }
    }
}

/// A card and a few rows, in the places the real ones will take.
struct TopicSkeleton: View {
    var body: some View {
        VStack(spacing: Layout.Space.xl) {
            SkeletonBlock(height: MatchCard.height, cornerRadius: MatchCard.radius)
            VStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { index in
                    if index > 0 { DottedRule() }
                    EventRowSkeleton(theme: Palette.Tabs.fallback)
                }
            }
        }
        .padding(.horizontal, Layout.gutter)
        .accessibilityHidden(true)
    }
}

/// A heading with an optional note on the right.
struct TopicHeading: View {
    let title: String
    var note: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(Typography.title)
                .tracking(Typography.displayTracking)
                .foregroundStyle(Brand.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Layout.Space.s)
            if let note {
                Text(note)
                    .font(Typography.subheadline)
                    .foregroundStyle(Brand.inkTertiary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, Layout.gutter)
    }
}

/// Matches as slim cards, one under the other.
private struct StripList: View {
    @Environment(AppEnvironment.self) private var environment
    let games: [Event]
    let open: (Event) -> Void

    var body: some View {
        LazyVStack(spacing: Layout.Space.s) {
            ForEach(games) { game in
                Button { open(game) } label: { MatchStrip(event: environment.scores.latest(game)) }
                    .buttonStyle(PressableStyle())
            }
        }
        .padding(.horizontal, Layout.gutter)
    }
}

/// Choices in a line, the picked one filled.
struct ChipRow: View {
    struct Item: Identifiable {
        let family: SportFamily?
        let title: String
        var id: String { family?.rawValue ?? "all" }
    }

    let items: [Item]
    let selection: SportFamily?
    let select: (SportFamily?) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Layout.Space.xs) {
                ForEach(items) { item in
                    FilterChip(title: item.title, isSelected: item.family == selection) { select(item.family) }
                }
            }
        }
        .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
        .scrollClipDisabled()
    }
}

/// Sports in a list of games, the ones with most games first.
private func families(in games: [Event]) -> [(family: SportFamily, count: Int)] {
    Dictionary(grouping: games) { $0.sportFamily ?? .other }
        .map { ($0.key, $0.value.count) }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.rawValue < $1.0.rawValue }
}

// MARK: - New

@MainActor
@Observable
final class NewFeedModel: HomeTopicModel {
    private(set) var events: [Event] = []
    private(set) var state: TopicState = .loading
    var isEmpty: Bool { events.isEmpty }

    private let gamma: GammaService
    private let clob: ClobService

    init(gamma: GammaService, clob: ClobService) {
        self.gamma = gamma
        self.clob = clob
    }

    func load() async {
        do {
            let listed = HomeFeed.newest(try await gamma.newEvents())
            let prices = await clob.quotes(tokenIds: listed.flatMap(\.displayedTokenIds))
            guard !Task.isCancelled else { return }
            let next = listed.map { $0.withLivePrices(prices) }
            if next != events { events = next }
            state = .loaded
        } catch {
            guard !Task.isCancelled, events.isEmpty else { return }
            if case .cancelled? = error as? APIError { return }
            state = .failed(ScreenProblem(error, fallback: "Couldn’t load new markets. Pull down to try again."))
        }
    }

    func refreshPrices() async {
        let prices = await clob.quotes(tokenIds: events.flatMap(\.displayedTokenIds))
        guard !prices.isEmpty, !Task.isCancelled else { return }
        let next = events.map { $0.withLivePrices(prices) }
        if next != events { events = next }
    }
}

struct NewTopic: View {
    let model: NewFeedModel
    let open: (Event) -> Void

    var body: some View {
        TopicPage(model: model, reloadTicks: 30, emptyTitle: "Nothing new right now",
                  emptyMessage: "Markets show here as Polymarket adds them.") {
            let lead = HomeFeed.newLead(model.events)
            if let lead {
                Button { open(lead) } label: {
                    QuestionCard(event: lead, caption: Self.added(lead))
                }
                .buttonStyle(PressableStyle())
                .frame(maxWidth: 480)
                .padding(.horizontal, Layout.gutter)
            }
            VStack(alignment: .leading, spacing: Layout.Space.xs) {
                TopicHeading(title: "New this week", note: "Newest first")
                RowGroup(items: model.events.filter { $0.id != lead?.id }) { _, event in
                    Button { open(event) } label: { CompactEventRow(event: event, detail: .added) }
                        .buttonStyle(PressableStyle())
                }
                .padding(.horizontal, Layout.gutter)
            }
        }
    }

    private static func added(_ event: Event) -> String {
        guard let listed = PolyDate.parse(event.startDate) else { return "New" }
        return "Added \(Format.relative(listed).lowercased())"
    }
}

// MARK: - Live

extension LiveViewModel: HomeTopicModel {
    var isEmpty: Bool { games.isEmpty }
}

struct LiveTopic: View {
    let model: LiveViewModel
    let open: (Event) -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        TopicPage(model: model, reloadTicks: 2, emptyTitle: "Nothing live right now",
                  emptyMessage: "Games show here the moment they start.") {
            let shown = model.shown
            let lead = shown.first(where: \.isOpenMatch) ?? shown.first
            ChipRow(items: [.init(family: nil, title: "All \(model.games.count)")]
                        + model.families.map { .init(family: $0.family, title: "\($0.family.title) \($0.count)") },
                    selection: model.family) { family in
                Haptics.selection(enabled: environment.settings.hapticsEnabled)
                withAnimation(Motion.quick) { model.family = family }
            }
            .padding(.vertical, -Layout.Space.s)
            VStack(spacing: Layout.Space.s) {
                if let lead {
                    Button { open(lead) } label: { MatchCard(event: environment.scores.latest(lead)) }
                        .buttonStyle(PressableStyle())
                        .frame(maxWidth: 480)
                        .padding(.horizontal, Layout.gutter)
                }
                StripList(games: shown.filter { $0.id != lead?.id }, open: open)
            }
        }
    }
}

// MARK: - Sports

@MainActor
@Observable
final class SportsFeedModel: HomeTopicModel {
    private(set) var live: [Event] = []
    private(set) var upcoming: [Event] = []
    /// Champions, awards and other questions that take a season to answer.
    private(set) var season: [Event] = []
    private(set) var state: TopicState = .loading
    var family: SportFamily?

    var isEmpty: Bool { live.isEmpty && upcoming.isEmpty && season.isEmpty }
    var sports: [SportFamily] { families(in: live + upcoming).map(\.family) }

    private let gamma: GammaService
    private let clob: ClobService

    init(gamma: GammaService, clob: ClobService) {
        self.gamma = gamma
        self.clob = clob
    }

    /// Games Home already has, so the tab never opens on a spinner.
    func seed(live playing: [Event], upcoming soon: [Event]) {
        guard isEmpty else { return }
        live = playing.filter { !$0.gameSides.isEmpty }
        upcoming = HomeFeed.upcoming(soon)
    }

    func games(_ list: [Event]) -> [Event] {
        guard let family else { return list }
        return list.filter { ($0.sportFamily ?? .other) == family }
    }

    func load() async {
        async let playing = try? gamma.events(limit: 40, sort: .volume24hr, live: true)
        async let futures = try? gamma.events(limit: 24, sort: .volume24hr, tagSlug: "sports",
                                              excludingTags: [GammaService.gamesTag])
        let next: Result<[Event], Error>
        do { next = .success(try await gamma.upcomingGames(within: 48 * 3600, limit: 60)) } catch { next = .failure(error) }
        let nowPlaying = await playing, longer = await futures
        guard !Task.isCancelled else { return }

        let liveGames = nowPlaying.map { HomeFeed.live($0, limit: 12).filter { !$0.gameSides.isEmpty } } ?? live
        let soon = (try? next.get()).map { HomeFeed.upcoming($0) } ?? upcoming
        let questions = longer.map { list in
            Array(list.filter { !$0.isGame && !$0.isSideListing && !$0.isSettled() && !$0.openMarkets.isEmpty }.prefix(10))
        } ?? season
        let prices = await clob.quotes(tokenIds: (liveGames + soon + questions).flatMap(\.displayedTokenIds))
        guard !Task.isCancelled else { return }
        set(live: liveGames, upcoming: soon, season: questions, prices: prices)
        if let family, !sports.contains(family) { self.family = nil }

        if case .failure(let error) = next, isEmpty {
            if case .cancelled? = error as? APIError { return }
            state = .failed(ScreenProblem(error, fallback: "Couldn’t load games. Pull down to try again."))
        } else {
            state = .loaded
        }
    }

    func refreshPrices() async {
        let prices = await clob.quotes(tokenIds: (live + upcoming + season).flatMap(\.displayedTokenIds))
        guard !prices.isEmpty, !Task.isCancelled else { return }
        set(live: live, upcoming: upcoming, season: season, prices: prices)
    }

    private func set(live a: [Event], upcoming b: [Event], season c: [Event], prices: [String: Double]) {
        let a = a.map { $0.withLivePrices(prices) }
        let b = b.map { $0.withLivePrices(prices) }
        let c = c.map { $0.withLivePrices(prices) }
        if a != live { live = a }
        if b != upcoming { upcoming = b }
        if c != season { season = c }
    }
}

struct SportsTopic: View {
    let model: SportsFeedModel
    let open: (Event) -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        TopicPage(model: model, reloadTicks: 3) {
            if model.sports.count > 1 {
                ChipRow(items: [.init(family: nil, title: "All sports")]
                            + model.sports.map { .init(family: $0, title: $0.title) },
                        selection: model.family) { family in
                    Haptics.selection(enabled: environment.settings.hapticsEnabled)
                    withAnimation(Motion.quick) { model.family = family }
                }
                .padding(.vertical, -Layout.Space.s)
            }
            ComboEntryRow()
                .padding(.horizontal, Layout.gutter)
            let playing = model.games(model.live)
            if !playing.isEmpty {
                VStack(alignment: .leading, spacing: Layout.Space.m) {
                    TopicHeading(title: "Live now", note: Self.count(playing.count))
                    StripList(games: playing, open: open)
                }
            }
            ForEach(HomeFeed.fixtures(model.games(model.upcoming))) { day in
                VStack(alignment: .leading, spacing: Layout.Space.m) {
                    TopicHeading(title: day.games.first?.gameStart.map(MatchFace.day) ?? "Soon",
                                 note: Self.count(day.games.count))
                    StripList(games: day.games, open: open)
                }
            }
            if model.family == nil, !model.season.isEmpty {
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    TopicHeading(title: "All season")
                    RowGroup(items: model.season) { _, event in
                        Button { open(event) } label: { CompactEventRow(event: event) }
                            .buttonStyle(PressableStyle())
                    }
                    .padding(.horizontal, Layout.gutter)
                }
            }
        }
    }

    private static func count(_ n: Int) -> String { n == 1 ? "1 game" : "\(n) games" }
}

// MARK: - Crypto

@MainActor
@Observable
final class CryptoFeedModel: HomeTopicModel {
    private(set) var events: [Event] = []
    private(set) var calls: [HomeFeed.UpDown] = []
    private(set) var state: TopicState = .loading
    var isEmpty: Bool { events.isEmpty && calls.isEmpty }

    /// Several windows ahead, so the next one is ready when this closes.
    @ObservationIgnored private var rounds: [Event] = []
    private let gamma: GammaService
    private let clob: ClobService

    init(gamma: GammaService, clob: ClobService) {
        self.gamma = gamma
        self.clob = clob
    }

    func load() async {
        async let coming = try? gamma.upDownRounds()
        let fetched: Result<[Event], Error>
        do { fetched = .success(try await gamma.events(limit: 40, sort: .volume24hr, tagSlug: "crypto")) }
        catch { fetched = .failure(error) }
        if let coming = await coming { rounds = coming }
        guard !Task.isCancelled else { return }
        let list = (try? fetched.get())?.filter {
            !$0.isSideListing && !$0.isSettled() && !$0.openMarkets.isEmpty
                && !($0.title ?? "").contains(" Up or Down")
        } ?? events
        await price(list)
        guard !Task.isCancelled else { return }
        if case .failure(let error) = fetched, isEmpty {
            if case .cancelled? = error as? APIError { return }
            state = .failed(ScreenProblem(error, fallback: "Couldn’t load crypto markets. Pull down to try again."))
        } else {
            state = .loaded
        }
    }

    func refreshPrices() async { await price(events) }

    private func price(_ list: [Event]) async {
        let next = HomeFeed.upDown(rounds)
        let prices = await clob.quotes(tokenIds: list.flatMap(\.displayedTokenIds) + next.flatMap(\.event.displayedTokenIds))
        guard !Task.isCancelled else { return }
        let priced = list.map { $0.withLivePrices(prices) }
        let ready = next.map { $0.withLivePrices(prices) }
        if priced != events { events = priced }
        if ready != calls { calls = ready }
    }
}

struct CryptoTopic: View {
    let model: CryptoFeedModel
    let open: (Event) -> Void
    let openMarket: (Event, Market) -> Void

    var body: some View {
        TopicPage(model: model) {
            if !model.calls.isEmpty {
                CardRail(items: model.calls, height: UpDownCard.height) { call in
                    Button { open(call.event) } label: { UpDownCard(call: call) }
                        .buttonStyle(PressableStyle())
                }
            }
            let scale = HomeFeed.ladderEvent(model.events)
            if let scale {
                VStack(alignment: .leading, spacing: Layout.Space.m) {
                    Button { open(scale) } label: {
                        TopicHeading(title: scale.ladderTitle,
                                     note: "\(Format.compactCurrency(scale.volume24h)) today")
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    PriceLadder(rungs: scale.ladder()) { openMarket(scale, $0) }
                        .padding(.horizontal, Layout.gutter)
                }
            }
            let rest = model.events.filter { $0.id != scale?.id }
            if !rest.isEmpty {
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    TopicHeading(title: "More crypto")
                    RowGroup(items: rest) { _, event in
                        Button { open(event) } label: { CompactEventRow(event: event) }
                            .buttonStyle(PressableStyle())
                    }
                    .padding(.horizontal, Layout.gutter)
                }
            }
        }
    }
}
