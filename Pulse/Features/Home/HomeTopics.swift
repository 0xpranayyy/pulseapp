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
    /// The regular catch-up while the page is showing.
    func catchUp() async
}

extension HomeTopicModel {
    func catchUp() async { await load() }
}

// MARK: - The page

/// One scroll view with a topic's loading, error and empty states, its
/// refresh, and its price updates while it is on screen.
struct TopicPage<Header: View, Content: View>: View {
    let model: any HomeTopicModel
    /// Reload the list, not just its prices, every this many ten-second ticks.
    var reloadTicks = 6
    var emptyTitle = "Nothing open here"
    var emptyMessage = "New markets in this topic show up here."
    /// Stays put above the list, whatever state the list is in.
    @ViewBuilder let header: () -> Header
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Layout.Space.xl) {
                if Header.self != EmptyView.self { Observing { header() } }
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
                if ticks.isMultiple(of: reloadTicks) { await model.catchUp() } else { await model.refreshPrices() }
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

extension TopicPage where Header == EmptyView {
    init(model: any HomeTopicModel, reloadTicks: Int = 6, emptyTitle: String = "Nothing open here",
         emptyMessage: String = "New markets in this topic show up here.",
         @ViewBuilder content: @escaping () -> Content) {
        self.init(model: model, reloadTicks: reloadTicks, emptyTitle: emptyTitle, emptyMessage: emptyMessage,
                  header: { EmptyView() }, content: content)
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
struct StripList: View {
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
            if let family = model.family {
                let leagues = environment.leagues.catalog.playing(in: family, games: model.ofSport)
                if leagues.count > 1 {
                    LeagueRow(leagues: leagues, selection: model.league) { league in
                        Haptics.selection(enabled: environment.settings.hapticsEnabled)
                        withAnimation(Motion.quick) { model.league = league }
                    }
                }
            }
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
