import SwiftUI
import Observation
import PulseCore

// MARK: - Model

@MainActor
@Observable
final class LiveViewModel {
    enum State: Equatable { case loading, loaded, failed(ScreenProblem) }

    private(set) var games: [Event] = []
    private(set) var state: State = .loading
    var family: SportFamily? = nil

    private let gamma: GammaService
    private let clob: ClobService

    init(gamma: GammaService, clob: ClobService) {
        self.gamma = gamma
        self.clob = clob
    }

    /// The sports being played right now, busiest first, with how many
    /// games each has.
    var families: [(family: SportFamily, count: Int)] {
        var counts: [SportFamily: Int] = [:]
        for game in games { counts[game.sportFamily ?? .other, default: 0] += 1 }
        return counts
            .map { ($0.key, $0.value) }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.rawValue < $1.0.rawValue }
    }

    var shown: [Event] {
        guard let family else { return games }
        return games.filter { ($0.sportFamily ?? .other) == family }
    }

    /// Every game in progress, one per game, at its order-book price.
    func load() async {
        do {
            let events = try await gamma.events(limit: 100, sort: .volume24hr, live: true)
            let live = HomeFeed.live(events, limit: 100).filter { !$0.gameSides.isEmpty }
            let prices = await clob.quotes(tokenIds: live.flatMap(\.displayedTokenIds))
            let next = live.map { $0.withLivePrices(prices) }
            if next != games { withAnimation(Motion.standard) { games = next } }
            state = .loaded
            if let family, !games.contains(where: { ($0.sportFamily ?? .other) == family }) {
                self.family = nil
            }
        } catch {
            if games.isEmpty {
                if case .cancelled? = error as? APIError { return }
                state = .failed(ScreenProblem(error, fallback: "Couldn't load live games. Pull down to try again."))
            }
        }
    }

    /// Odds only, between score refreshes.
    func refreshPrices() async {
        guard !games.isEmpty else { return }
        let prices = await clob.quotes(tokenIds: games.flatMap(\.displayedTokenIds))
        guard !prices.isEmpty else { return }
        let next = games.map { $0.withLivePrices(prices) }
        if next != games { games = next }
    }
}

// MARK: - View

/// Everything being played right now, by sport.
///
/// Each game reads like a scoreboard: who is playing, the clock in red, the
/// score, and each side's chance as a bar under its name and as a price you
/// can press. Pressing a price opens that side's trade.
struct LiveView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?
    @State private var model: LiveViewModel?
    @State private var route: MarketRoute?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    Observing { content(model) }
                } else {
                    Color.clear
                }
            }
            .background(Brand.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $route) { route in
                MarketDetailView(event: route.event, initialMarket: route.market,
                                 autoOpenOutcome: route.autoOpenOutcome)
            }
        }
        .task {
            environment.leagues.load()
            if model == nil { model = LiveViewModel(gamma: environment.gamma, clob: environment.clob) }
            await model?.load()
        }
        .task(id: model == nil) {
            // Odds every 10 seconds, scores every 20, while Live is showing
            // and no game is open on top of it.
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, route == nil else { continue }
                tick += 1
                if tick % 2 == 0 { await model?.load() } else { await model?.refreshPrices() }
            }
        }
    }

    private static func phase(_ model: LiveViewModel) -> Int {
        switch model.state {
        case .loading where model.games.isEmpty: 0
        case .failed where model.games.isEmpty: 1
        default: model.shown.isEmpty ? 2 : 3
        }
    }

    private func content(_ model: LiveViewModel) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id("live.top")
                    switch model.state {
                    case .loading where model.games.isEmpty:
                        ForEach(0..<3, id: \.self) { _ in LiveGameSkeleton().swapsIn() }
                    case .failed(let problem) where model.games.isEmpty:
                        StateView.problem(problem) { Task { await model.load() } }
                            .padding(.top, Layout.Space.xxl)
                            .swapsIn()
                    default:
                        if model.shown.isEmpty {
                            StateView(icon: "dot.radiowaves.left.and.right", title: "Nothing live right now",
                                      message: "Games show here the moment they start.", mood: .zzz)
                                .padding(.top, Layout.Space.xxl)
                                .swapsIn()
                        } else {
                            RowGroup(items: model.shown, minimumColumnWidth: 392) { _, game in
                                LiveGameBlock(
                                    event: game,
                                    onOpen: { market in route = MarketRoute(event: game, market: market) },
                                    onBuy: { side in
                                        Haptics.selection(enabled: environment.settings.hapticsEnabled)
                                        route = MarketRoute(event: game, market: side.market,
                                                            autoOpenOutcome: side.buysFirstOutcome)
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(.bottom, Layout.Size.tabBarClearance + Layout.Space.l)
                .animation(Motion.standard, value: Self.phase(model))
            }
            .refreshable { await model.load() }
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    TopBar {
                        Text("Live")
                            .font(Typography.title)
                            .tracking(Typography.displayTracking)
                            .foregroundStyle(Brand.ink)
                    }
                    PulseTabs(
                        items: tabs(model),
                        selection: Binding(
                            get: { model.family?.rawValue ?? "all" },
                            set: { id in
                                withAnimation(Motion.standard) {
                                    model.family = SportFamily(rawValue: id)
                                }
                                proxy.scrollTo("live.top", anchor: .top)
                            }
                        ),
                        hapticsEnabled: environment.settings.hapticsEnabled
                    )
                }
                .background(Brand.canvas.ignoresSafeArea(edges: .top))
            }
            .onChange(of: chrome?.reselections[.live]) { _, _ in
                withAnimation(Motion.standard) { proxy.scrollTo("live.top", anchor: .top) }
            }
        }
    }

    private func tabs(_ model: LiveViewModel) -> [PulseTabs<String>.Item] {
        if model.games.isEmpty && model.state == .loading {
            return [.init(id: "all", title: "All")]
        }
        return [.init(id: "all", title: "All", symbol: "dot.radiowaves.left.and.right", count: model.games.count)]
            + model.families.map {
                .init(id: $0.family.rawValue, title: $0.family.title,
                      symbol: Self.symbol(for: $0.family), count: $0.count)
            }
    }

    /// The sport's own symbol, outline; it fills in when selected.
    private static func symbol(for family: SportFamily) -> String {
        switch family {
        case .soccer: "soccerball"
        case .basketball: "basketball"
        case .football: "football"
        case .tennis: "tennisball"
        case .hockey: "hockey.puck"
        case .baseball: "baseball"
        case .cricket: "cricket.ball"
        case .esports: "gamecontroller"
        case .fighting: "figure.boxing"
        case .other: "trophy"
        }
    }
}

// MARK: - A game

/// One game as a scoreboard with prices.
struct LiveGameBlock: View {
    @Environment(AppEnvironment.self) private var environment
    let event: Event
    let onOpen: (Market?) -> Void
    let onBuy: (GameSide) -> Void

    private var sides: [GameSide] { event.gameSides }
    private var teams: [Team] { Array((event.teams ?? []).prefix(2)) }

    private var title: String {
        teams.count == 2 ? "\(teams[0].displayName) vs. \(teams[1].displayName)" : event.displayTitle
    }

    /// Lines beyond who wins: spreads, totals, props.
    private var moreMarkets: Int {
        max(0, (event.markets ?? []).filter { $0.closed != true }.count - Set(sides.map(\.market.id)).count)
    }

    var body: some View { zoomed.marketZoomSource("LiveGameBlock/\(event.id)") }

    @ViewBuilder private var zoomed: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            Button(action: { onOpen(event.primaryMarket) }) {
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    Text(title)
                        .font(Typography.headline)
                        .foregroundStyle(Brand.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    statusLine
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(spacing: Layout.Space.s) {
                ForEach(sides, id: \.self) { side in
                    sideRow(side)
                }
            }

            if moreMarkets > 0 {
                Button(action: { onOpen(event.primaryMarket) }) {
                    HStack(spacing: Layout.Space.xs) {
                        Text("\(moreMarkets) more \(moreMarkets == 1 ? "market" : "markets")")
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    }
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.inkSecondary)
                    .padding(.horizontal, Layout.Space.m)
                    .frame(height: 32)
                    .background(Capsule().fill(Brand.card))
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.vertical, Layout.Space.l + 2)
    }

    /// "● 58′ · J1 League · Soccer", the clock in red.
    private var statusLine: some View {
        let family = event.sportFamily ?? .other
        let league = environment.leagues.name(event.leagueCode)
        let start = PolyDate.parse(event.startTime) ?? PolyDate.parse(event.startDate)
        return HStack(spacing: Layout.Space.xs + 2) {
            if event.isLiveGame {
                LiveDot()
                Text(event.liveStatus ?? "Live")
                    .foregroundStyle(Brand.noInk)
                    .monospacedDigit()
            } else if let start {
                Text(start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    .foregroundStyle(Brand.inkSecondary)
            }
            ForEach([league, family == .other ? nil : family.title].compactMap { $0 }, id: \.self) { part in
                Text("·").foregroundStyle(Brand.inkTertiary)
                Text(part).foregroundStyle(Brand.inkTertiary).lineLimit(1)
            }
        }
        .font(Typography.subheadline)
    }

    private func sideRow(_ side: GameSide) -> some View {
        let isDraw = side.kind == .draw
        var teamIndex: Int? = nil
        if case .team(let i) = side.kind { teamIndex = i }
        return HStack(spacing: Layout.Space.m) {
            Button { onOpen(side.market) } label: {
                HStack(spacing: Layout.Space.m) {
                    badge(side)
                    Text(isDraw ? "Draw" : side.label)
                        .font(Typography.bodyMedium)
                        .foregroundStyle(isDraw ? Brand.inkSecondary : Brand.ink)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let teamIndex, event.isLiveGame { score(teamIndex) }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button { onBuy(side) } label: { OddsText(probability: side.probability) }
                .buttonStyle(OddsKeyStyle(probability: side.probability, tone: isDraw ? .draw : .side, height: 44))
                .frame(width: 92)
                .accessibilityLabel("Buy \(isDraw ? "draw" : side.label), \(Format.probability(side.probability))")
        }
    }

    @ViewBuilder
    private func badge(_ side: GameSide) -> some View {
        if let team = side.team, let url = team.logoURL {
            RemoteImage(url: url, size: CGSize(width: 30, height: 30), contentMode: .fit) {
                Circle().fill(Brand.card)
            }
            .frame(width: 30, height: 30)
        } else if side.kind == .draw {
            Image(systemName: "equal")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Brand.inkTertiary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Brand.card))
        } else {
            Text(String(side.label.prefix(1)))
                .font(Typography.captionMedium)
                .foregroundStyle(Brand.inkSecondary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Brand.card))
        }
    }

    /// Tennis: each set's games, the set in play boxed. Everything else:
    /// the score, boxed.
    @ViewBuilder
    private func score(_ index: Int) -> some View {
        if let sets = event.setScores, index < sets.count {
            HStack(spacing: Layout.Space.s) {
                ForEach(Array(sets[index].enumerated()), id: \.offset) { set, games in
                    let current = set == sets[index].count - 1
                    Text(games)
                        .font(Typography.bodyMedium.monospacedDigit())
                        .foregroundStyle(current ? Brand.ink : Brand.inkTertiary)
                        .frame(minWidth: current ? 30 : 14, minHeight: current ? 30 : nil)
                        .background {
                            if current {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(Brand.hairline, lineWidth: 1)
                            }
                        }
                }
            }
        } else if let scores = event.scores, index < scores.count {
            Text(scores[index])
                .font(Typography.bodyMedium.monospacedDigit())
                .foregroundStyle(Brand.ink)
                .contentTransition(.numericText())
                .frame(minWidth: 32, minHeight: 32)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Brand.hairline, lineWidth: 1)
                )
        }
    }
}

/// A game's shape while Live loads.
struct LiveGameSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            SkeletonBlock(width: 230, height: 18)
            SkeletonBlock(width: 150, height: 12)
            ForEach(0..<2, id: \.self) { _ in
                HStack(spacing: Layout.Space.m) {
                    SkeletonBlock(width: 30, height: 30, cornerRadius: 15)
                    SkeletonBlock(width: 130, height: 14)
                    Spacer()
                    SkeletonBlock(width: 88, height: 44, cornerRadius: 14)
                }
            }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.vertical, Layout.Space.l + 2)
        .accessibilityHidden(true)
    }
}
