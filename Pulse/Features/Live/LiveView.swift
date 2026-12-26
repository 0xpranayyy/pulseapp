import SwiftUI
import Observation
import PulseCore

// MARK: - Model

@MainActor
@Observable
final class LiveViewModel {
    typealias State = TopicState

    private(set) var games: [Event] = []
    private(set) var state: State = .loading
    var family: SportFamily? = nil {
        didSet { if family != oldValue { league = nil } }
    }
    var league: SportLeague?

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

    /// The games of the sport picked, in any league.
    var ofSport: [Event] {
        guard let family else { return games }
        return games.filter { ($0.sportFamily ?? .other) == family }
    }

    var shown: [Event] {
        let games = ofSport
        guard let league else { return games }
        return games.filter { $0.belongs(to: league) }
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
            // The last game of the league picked has ended.
            if let league, !games.contains(where: { $0.belongs(to: league) }) { self.league = nil }
        } catch {
            if games.isEmpty {
                if case .cancelled? = error as? APIError { return }
                state = .failed(ScreenProblem(error, fallback: "Couldn’t load live games. Pull down to try again."))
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
            // `live-esports`, for the screenshots.
            if let id = ScreenshotRoute.current, id.hasPrefix("live-") { model?.family = SportFamily(rawValue: String(id.dropFirst(5))) }
        }
        // Back from a game: catch up now, not at the next tick.
        .onChange(of: route == nil) { _, isBack in
            if isBack { Task { await model?.load() } }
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
                    if let family = model.family {
                        let leagues = environment.leagues.catalog.playing(in: family, games: model.ofSport)
                        if leagues.count > 1 {
                            LeagueRow(leagues: leagues, selection: model.league) { league in
                                Haptics.selection(enabled: environment.settings.hapticsEnabled)
                                withAnimation(Motion.standard) { model.league = league }
                            }
                            .padding(.vertical, Layout.Space.s)
                        }
                    }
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
                            // Quiet rows: when, then each side with its score
                            // and chance. The game opens on a tap; buying
                            // happens there, with the whole picture in view.
                            RowGroup(items: model.shown, minimumColumnWidth: 392) { _, game in
                                Button {
                                    route = MarketRoute(event: game, market: game.primaryMarket)
                                } label: { LiveGameRow(event: environment.scores.latest(game)) }
                                    .buttonStyle(PressableStyle())
                            }
                            .padding(.horizontal, Layout.gutter)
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
                      symbol: $0.family.symbol, count: $0.count)
            }
    }
}

// MARK: - A game

/// A game's shape while Live loads.
struct LiveGameSkeleton: View {
    var body: some View {
        // The quiet row's shape: a kicker, then two team lines.
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            SkeletonBlock(width: 120, height: 11)
            ForEach(0..<2, id: \.self) { _ in
                HStack(spacing: Layout.Space.s + 2) {
                    SkeletonBlock(width: 20, height: 20, cornerRadius: 10)
                    SkeletonBlock(width: 130, height: 14)
                    Spacer()
                    SkeletonBlock(width: 36, height: 14)
                }
            }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.vertical, Layout.Space.m)
        .accessibilityHidden(true)
    }
}
