import SwiftUI
import Charts
import PulseCore

struct MarketDetailView: View {
    @HotReloadObserver private var hotReload
    let event: Event
    let initialMarket: Market?
    /// When set, the trade sheet opens straight away on this outcome, so a
    /// Yes/No tap in the feed lands where the user aimed.
    var autoOpenOutcome: Bool?
    var initialSide: OrderSide = .buy
    var initialYes = true

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var model: MarketDetailViewModel?
    @State private var liveActivity = LiveActivityController()
    @State private var tradeRequest: TradeRequest?
    @State private var showsRules = ScreenshotRoute.is("rules")
    /// The page's prices are picks for a combo instead of trades.
    @State private var isCombining = ScreenshotRoute.is("combo-market")
    @Environment(AppChrome.self) private var chrome: AppChrome?
    @State private var showsShare = false
    @State private var toast: ResultToast?
    /// The event has no market to show (Gamma returned it without outcomes).
    @State private var isUnavailable = false
    /// The header has scrolled up under the navigation bar, so the bar
    /// carries the live price instead.
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wideMarket = false
    @State private var headerCollapsed = false
    /// The game's live score and clock, kept current by the sports feed.
    @State private var game: LiveGame?
    /// A big game's sport and winner markets, when the page draws it.
    @State private var scene: (kind: SceneKind, lines: SceneLines)?
    /// The event's markets in sections, worked out once: a game can carry
    /// five hundred, and the price ticks ten times a second.
    @State private var groups: [MarketGroup] = []
    /// The section in view, for a game ("Game", "Spread", "Points").
    @State private var groupID: String?
    /// Sections showing every row rather than the first few.
    @State private var expandedGroups: Set<String> = []
    /// The moment under the finger on the chart, shared with its legend.
    @State private var scrubDate: Date?

    /// Rows a section shows before "Show all".
    private static let collapsedRows = 5

    private static let scrollSpace = "market.scroll"

    /// Ink on the canvas for the body of the screen; the category colour
    /// lives only in the header.
    private var theme: Palette.Theme { Palette.brand }
    private var category: MarketCategory { event.category }

    var body: some View {
        Group {
            if let model {
                // Everything that reads the live price is drawn in its own
                // scope, so a tick redraws the parts that show it, never
                // this view: its navigation bar stays perfectly still.
                Observing { content(model) }
            } else if isUnavailable {
                StateView(
                    icon: "questionmark.circle",
                    title: "Market unavailable",
                    message: "Polymarket isn’t listing any outcomes for this market right now.",
                    actionTitle: "Go back",
                    action: { dismiss() },
                    mood: .oops
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(ColourField(market: event.id))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .resultToast($toast)
        // The Buy bar takes the bottom edge; the tab bar would cover it.
        .hidesAppChrome()
        .sheet(item: $tradeRequest) { request in
            TradeSheet(request: request)
                .presentationDetents([.large])
                // The sheet draws its own grabber and cancel control; the
                // system indicator would be a second one.
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showsShare) {
            PulseSharePage(moment: .snapshot, market: event.displayTitle,
                           outcome: model?.outcomeLabel ?? "Yes",
                           price: model?.displayedProbability,
                           imageURL: event.imageURL, url: shareURL)
        }
        .sheet(isPresented: $showsRules) {
            MarketRulesSheet(event: event, market: model?.selectedMarket)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .task {
            if model == nil {
                groups = MarketBoard.groups(for: event)
                // A game opens on who wins, not on whichever line is
                // priced near 99%.
                let market = initialMarket ?? MarketBoard.headline(for: event)
                guard let market else {
                    isUnavailable = true
                    return
                }
                model = MarketDetailViewModel(
                    event: event,
                    market: market,
                    gamma: environment.gamma,
                    clob: environment.clob,
                    data: environment.data,
                    socket: MarketSocket(), initialYes: initialYes
                )
                if let isYes = autoOpenOutcome, let loaded = model {
                    openTrade(loaded, isYes: isYes, side: initialSide)
                }
            }
            startGame()
            // Resume the stream when returning from a related market.
            await model?.load()
        }
        .task(id: model == nil) {
            // A soccer match's goals, spreads and the rest live in linked
            // listings; they join the page as soon as they arrive.
            if let merged = await model?.loadLinkedMarkets() {
                withAnimation(reduceMotion ? nil : Motion.phase) { groups = MarketBoard.groups(for: merged) }
            }
            // Every row's odds from the order book every 10 seconds, on
            // top of the socket streaming the ones on screen.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { return }
                await model?.refreshQuotes()
            }
        }
        .background {
            // Feeds the Live Activity from its own scope, for the same
            // reason: reading the price here would redraw the whole page.
            if let model {
                Observing {
                    Color.clear
                        .onChange(of: model.displayedProbability) { _, new in
                            guard let new, liveActivity.isTracking else { return }
                            liveActivity.update(probability: new, book: model.book)
                        }
                }
            }
        }
        .onDisappear {
            // Release the socket when leaving: keeping a subscription open per
            // visited market would leak connections across navigation.
            model?.stopStreaming()
            game?.stop()
            liveActivity.stop()
        }
    }

    /// Each side in the colour the page already gives it: a two-sided
    /// line's first outcome in ink and second in violet, as its buttons
    /// and chart draw them; soccer's three in their chart lines' colours.
    private func sceneColors(_ lines: SceneLines, _ model: MarketDetailViewModel) -> SceneColors {
        switch lines {
        case let .two(two):
            // Brand.series[0] is ink.
            return two.yesIsHome
                ? SceneColors(home: Brand.series[0], draw: Brand.inkTertiary, away: Brand.series[1], inkSides: [.home])
                : SceneColors(home: Brand.series[1], draw: Brand.inkTertiary, away: Brand.series[0], inkSides: [.away])
        case let .three(three):
            func index(_ market: Market) -> Int? { model.lineIndex(of: market).map { $0 % Brand.series.count } }
            func color(_ market: Market, _ fallback: Color) -> Color { index(market).map { Brand.series[$0] } ?? fallback }
            var ink: Set<MatchSide> = []
            if index(three.home) == 0 { ink.insert(.home) }
            if index(three.away) == 0 { ink.insert(.away) }
            return SceneColors(home: color(three.home, Brand.series[1]), draw: color(three.draw, Brand.inkTertiary),
                               away: color(three.away, Brand.series[2]), inkSides: ink)
        }
    }

    /// Starts the live score for a game, and the scene for a big one.
    private func startGame() {
        guard event.isGame, let model else { return }
        // Back from a related market: the feed picks up again.
        if let game {
            #if DEBUG
            if ScreenshotRoute.sceneReplay != nil { return }
            #endif
            game.start()
            if scene != nil { game.startPlays(environment.configuration.relayURL.map { PlaysClient(base: $0) }) }
            return
        }
        let game = LiveGame(event: event)
        self.game = game
        let scene = SceneLines.lines(for: event)
        self.scene = scene
        let plays = environment.configuration.relayURL.map { PlaysClient(base: $0) }
        #if DEBUG
        if let replay = ScreenshotRoute.sceneReplay {
            if let scene, scene.kind == replay {
                let real = ScreenshotRoute.realPlays
                SceneReplay.start(kind: replay, game: game, quiet: real != nil)
                // A finished real game's plays, through the live relay.
                if let real { SceneReplay.replay(plays: plays, query: real, game: game) }
            }
            return
        }
        #endif
        game.start()
        if scene != nil { game.startPlays(plays) }
        guard let lines = scene?.lines else { return }
        model.onTrades = { [weak game] trades in
            guard let game else { return }
            let mapped = trades.compactMap { trade -> (side: MatchSide, dollars: Double)? in
                guard let side = lines.backing(token: trade.token, side: trade.side) else { return nil }
                return (side, trade.size * trade.price)
            }
            game.add(trades: mapped)
        }
        Task { await model.watchForScene(lines.yesTokens) }
    }

    /// The system navigation bar, in Liquid Glass: back on the left, the
    /// market's controls grouped on the right, and — once the big number
    /// has scrolled away — the live price in the middle.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Observing {
                if headerCollapsed, let compactPrice {
                    Text(compactPrice)
                        .font(Typography.subheadlineMedium.monospacedDigit())
                        .foregroundStyle(Brand.ink)
                        .contentTransition(.numericText())
                        .animation(Motion.value, value: compactPrice)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
        }
        // Always present, from the first frame: items that appear once the
        // market loads make the glass morph in, which reads as a bounce.
        // Symbols get an explicit system font so each sits centred in its
        // glass rather than on the app font's baseline.
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                environment.watchlist.toggle(event.id)
                Haptics.toggle(environment.watchlist.contains(event.id),
                               enabled: environment.settings.hapticsEnabled)
            } label: {
                Image(systemName: environment.watchlist.contains(event.id) ? "star.fill" : "star")
                    .font(.system(size: 17, weight: .medium))
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(environment.watchlist.contains(event.id)
                                ? "Remove from watchlist" : "Add to watchlist")

            Menu {
                Button {
                    toggleLiveActivity()
                } label: {
                    Label(liveActivity.isTracking ? "Stop tracking on Lock Screen" : "Track on Lock Screen",
                          systemImage: "iphone.radiowaves.left.and.right")
                }
                .disabled(model?.canTrade != true)
                Button("Rules & resolution", systemImage: "doc.text") { showsRules = true }
                Button("Share market", systemImage: "square.and.arrow.up") { showsShare = true }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .medium))
            }
            .accessibilityLabel("More")
        }
    }

    private var shareURL: URL? {
        event.slug.flatMap { URL(string: "https://polymarket.com/event/\($0)") }
    }

    /// "64% Yes", for the navigation bar once the header is out of view.
    private var compactPrice: String? {
        guard let model, let p = model.displayedProbability else { return nil }
        return "\(Format.probability(p)) \(model.outcomeLabel)"
    }

    // MARK: Content

    private func content(_ model: MarketDetailViewModel) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            // Sections breathe: the space between them does the work a box
            // would otherwise do.
            VStack(alignment: .leading, spacing: Layout.Space.xxl) {
                // Changing the layout keeps the chart and its selection alive.
                let overview = wideMarket && !typeSize.isAccessibilitySize
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 0))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.xxl))
                overview {
                    Observing { header(model) }
                    Observing { chartSection(model) }
                        .frame(maxWidth: .infinity)
                }

                if !groups.isEmpty {
                    Observing { marketsSection(model) }
                        .id("markets")
                }

                Observing { statsSection(model) }
                Observing { orderBookSection(model) }
                    .id("book")

                if !model.recentTrades.isEmpty {
                    recentTradesSection(model)
                }

                if !model.holders.isEmpty {
                    holdersSection(model)
                }

                descriptionSection

                if !model.relatedEvents.isEmpty {
                    relatedSection(model)
                }

                RiskNotice()
                    .padding(.horizontal, Layout.gutter)
                    .id("bottom")
            }
            .frame(maxWidth: 1120)
            .onGeometryChange(for: Bool.self) { $0.size.width >= 860 } action: { wideMarket = $0 }
            .padding(.bottom, Layout.Space.xl)
            // The market's picture glows behind the header and fades into
            // the canvas before the chart. It scrolls with the page, so a
            // scroll or a price tick never redraws it.
            .frame(maxWidth: .infinity)
            .background(alignment: .top) { PictureGlow(url: event.imageURL) }
        }
        .coordinateSpace(.named(Self.scrollSpace))
        .refreshable { await model.refresh() }
        .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        // A bar the content scrolls beneath, so the glass has something to
        // refract and the scroll-edge effect fades rows out under it.
        .safeAreaBar(edge: .bottom) { Observing { tradeBar(model) }.frame(maxWidth: 720) }
        .overlay { ComboFlightLayer(place: .market) }
        .comboConflicts(.market)
        .task {
            // Screenshot runs only: open scrolled to the markets, the
            // order book, or the bottom of the page.
            let target: (id: String, anchor: UnitPoint)? = switch ScreenshotRoute.current {
            case "game-lines", "combo-market": ("markets", .top)
            case "market-lower": ("book", .top)
            case "market-bottom": ("bottom", .bottom)
            default: nil
            }
            guard let target else { return }
            try? await Task.sleep(for: .seconds(3))
            proxy.scrollTo(target.id, anchor: target.anchor)
        }
        }
    }

    /// The market, set in type on the page: a small picture and what is
    /// trading, the question, then the one number that matters, large.
    /// No stage behind it — the picture is the only colour, and the chart
    /// below starts right where the number ends.
    private func header(_ model: MarketDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(alignment: .center, spacing: Layout.Space.m) {
                MarketArt(url: event.imageURL, category: category, fallbackText: event.displayTitle,
                          size: 44, cornerRadius: 12)
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                VStack(alignment: .leading, spacing: 2) {
                    Group {
                        // The whole event's volume: a game's moneyline alone
                        // undersells what is traded on it.
                        if let volume = event.volumeTotal ?? model.selectedMarket.volumeTotal {
                            Text("\(Format.compactCurrency(volume)) traded")
                        } else {
                            Text(category.title)
                        }
                    }
                    .font(Typography.subheadlineMedium.monospacedDigit())
                    .foregroundStyle(Brand.inkSecondary)
                    if let end = model.selectedMarket.resolvedEndDate ?? event.resolvedEndDate, !event.isGame {
                        Text(end > .now ? "Ends \(end.formatted(.dateTime.month(.abbreviated).day().year(Calendar.current.isDate(end, equalTo: .now, toGranularity: .year) ? .omitted : .defaultDigits)))"
                                        : "Ended \(end.formatted(.dateTime.month(.abbreviated).day()))")
                            .font(Typography.caption)
                            .foregroundStyle(Brand.inkTertiary)
                    }
                }
                Spacer(minLength: 0)
                Group {
                    if model.isPriceStale, model.canTrade {
                        Label("Delayed", systemImage: "clock.arrow.circlepath")
                            .font(Typography.captionMedium)
                            .foregroundStyle(Palette.caution)
                            .accessibilityLabel("Prices may be out of date")
                            .transition(.opacity)
                    } else if model.socketState.isLive, model.canTrade {
                        LivePricesDot()
                            .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                }
                .animation(Motion.quick, value: model.socketState)
            }
            // Three things on one line: past this size they'd break mid-phrase.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)

            VStack(alignment: .leading, spacing: Layout.Space.xs) {
                // A ladder's page lists every strike, so its blank stays open.
                Text(event.title(filling: nil))
                    .font(Typography.title)
                    .tracking(Typography.displayTracking)
                    .foregroundStyle(Brand.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                if event.isMultiOutcome {
                    Text(MarketBoard.rowTitle(model.selectedMarket, in: event))
                        .font(Typography.callout)
                        .foregroundStyle(Brand.inkSecondary)
                        .contentTransition(.opacity)
                        .animation(Motion.quick, value: model.selectedMarket.id)
                }
            }

            if let teams = event.teams, teams.count == 2 {
                scoreboard(teams)
            }

            Group {
                if let scene, let game, let teams = event.teams, teams.count == 2,
                   scene.lines.markets.contains(where: { $0.id == model.selectedMarket.id }) {
                    // The scene reads the prices in its own scope, so a
                    // price tick redraws the scene, not the page.
                    Observing {
                        LiveScene(kind: scene.kind, game: game, teams: teams,
                                  odds: scene.lines.odds { model.chance(of: $0) }
                                    ?? (scene.kind == .soccer ? .evenWithDraw : .even),
                                  colors: sceneColors(scene.lines, model))
                    }
                } else if model.selectedMarket.isTwoSided {
                    duel(model)
                } else {
                    figure(model)
                }
            }
            .padding(.top, Layout.Space.xs)
        }
        .padding(.horizontal, Layout.gutter)
        // Below the navigation bar on every device, clear of its soft
        // scroll-edge fade, which had dimmed the header's first line.
        .padding(.top, Layout.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Watches where the header's bottom edge is; once the big number
        // has gone up under the navigation bar, the bar shows the price.
        .background {
            GeometryReader { geometry in
                let collapsed = geometry.frame(in: .named(Self.scrollSpace)).maxY < 150
                Color.clear.onChange(of: collapsed, initial: true) { _, value in
                    guard value != headerCollapsed else { return }
                    withAnimation(Motion.quick) { headerCollapsed = value }
                }
            }
        }
    }

    /// One outcome's chance, large: the number the screen is about.
    private func figure(_ model: MarketDetailViewModel) -> some View {
        // At accessibility sizes the words go under the number, not beside it.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Layout.Space.m))
        return layout {
            // Tabular figures, so the number keeps its width as it ticks
            // and the change beside it stays put.
            Text(Format.probability(model.displayedProbability))
                .font(Typography.probabilityHero)
                .tracking(Typography.heroTracking)
                .foregroundStyle(Brand.ink)
                .numericValue(model.displayedProbability)
                .fixedSize()
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text("chance of \(model.outcomeLabel)")
                    .font(Typography.subheadline)
                    .foregroundStyle(Brand.inkSecondary)
                if let change = model.selectedMarket.dayChange, abs(change) >= 0.005 {
                    ChangeChip(change: model.isViewingYes ? change : -change, suffix: "today")
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// A line with two named sides (Lakers or Timberwolves, Over or
    /// Under): both chances, large, over the tug between them. Each side
    /// keeps its colour, the same as its line on the chart below.
    private func duel(_ model: MarketDetailViewModel) -> some View {
        let labels = model.selectedMarket.outcomeLabels
        let first = model.selectedYes
        return VStack(spacing: Layout.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.m) {
                side(labels[0], first, text: Format.probability(first),
                     color: Brand.series[0], alignment: .leading)
                Spacer(minLength: 0)
                side(labels[1], first.map { 1 - $0 }, text: Format.complementProbability(first),
                     color: Brand.series[1], alignment: .trailing)
            }
            OddsTug(split: first ?? 0.5, height: 8)
        }
    }

    private func side(_ label: String, _ chance: Double?, text: String, color: Color,
                      alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: Layout.Space.xxs) {
            Text(text)
                .font(Typography.probabilityHero)
                .tracking(Typography.heroTracking)
                .foregroundStyle(color)
                .numericValue(chance)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(label)
                .font(Typography.subheadline)
                .foregroundStyle(Brand.inkSecondary)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    /// A game's two teams and where it stands: the score and clock while
    /// it is on, the start time before.
    private func scoreboard(_ teams: [Team]) -> some View {
        Observing { scoreboardBody(teams) }
    }

    private func scoreboardBody(_ teams: [Team]) -> some View {
        // Tennis shows the set in play while live, and sets won at the end.
        let tennis = game?.family == .tennis ? game?.tennisScore : nil
        let tennisFigures: [String]? = tennis.flatMap { score in
            guard let last = score.sets.last else { return nil }
            if game?.ended == true {
                let won = score.setsWon(includingLast: true)
                return ["\(won.home)", "\(won.away)"]
            }
            return ["\(last[0])", "\(last[1])"]
        }
        let scores = tennisFigures ?? game?.scores ?? event.scores
        let isLive = game?.isLive ?? event.isLiveGame
        let ended = game?.ended ?? (event.ended == true)
        let clock = tennis.map { "Set \($0.sets.count)" } ?? game?.clock ?? event.gameClock
        // At the largest text sizes the teams stack, so their names keep
        // the width they need.
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.m))
            : AnyLayout(HStackLayout(spacing: Layout.Space.m))
        return layout {
            teamBadge(teams[0], alignment: .leading)
            VStack(alignment: stacked ? .leading : .center, spacing: Layout.Space.xxs) {
                if isLive, let scores, scores.count == 2 {
                    Text("\(scores[0]) – \(scores[1])")
                        .font(Typography.probability)
                        .foregroundStyle(Brand.ink)
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : Motion.expressive, value: scores)
                        // A goal seen live lifts the score a moment.
                        .phaseAnimator([1.0, 1.22, 1.0], trigger: game?.marks.count ?? 0) { view, scale in
                            view.scaleEffect(reduceMotion ? 1 : scale)
                        } animation: { scale in
                            scale > 1 ? .snappy(duration: 0.18) : .bouncy(duration: 0.5, extraBounce: 0.12)
                        }
                    HStack(spacing: Layout.Space.xs) {
                        LiveDot()
                        Text(clock ?? "Live")
                            .font(Typography.caption.monospacedDigit())
                            .foregroundStyle(Brand.noInk)
                    }
                } else if ended, let scores, scores.count == 2 {
                    Text("\(scores[0]) – \(scores[1])")
                        .font(Typography.probability)
                        .foregroundStyle(Brand.ink)
                    Text(tennis != nil ? "Final · sets" : "Final")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                } else if let start = PolyDate.parse(event.startTime) {
                    Text(start.formatted(.dateTime.hour().minute()))
                        .font(Typography.bodyMedium.monospacedDigit())
                        .foregroundStyle(Brand.ink)
                    Text(start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                } else {
                    Text("vs")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                }
            }
            .fixedSize()
            teamBadge(teams[1], alignment: stacked ? .leading : .trailing)
        }
        .padding(.vertical, Layout.Space.m)
        .padding(.horizontal, Layout.Space.l)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                .fill(Brand.card)
        )
        .accessibilityElement(children: .combine)
    }

    private func teamBadge(_ team: Team, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: Layout.Space.xs) {
            RemoteImage(url: team.logoURL, size: CGSize(width: 28, height: 28), contentMode: .fit) {
                Circle().fill(Brand.hairline.opacity(0.5))
            }
            .frame(width: 28, height: 28)
            .accessibilityHidden(true)
            Text(team.displayName)
                .font(Typography.subheadlineMedium)
                .foregroundStyle(Brand.ink)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
    }

    // MARK: Chart

    /// The odds over time, right under the number they explain. Several
    /// outcomes share one chart, a line each, the leader in ink; a
    /// two-sided line draws both sides; a Yes/No market draws its one line
    /// over where the range opened.
    private func chartSection(_ model: MarketDetailViewModel) -> some View {
        let lines = model.lines
        let isRace = lines.count > 2 || (lines.count == 2 && !model.selectedMarket.isTwoSided)
        return VStack(alignment: .leading, spacing: Layout.Space.l) {
            if isRace {
                legend(lines)
            }

            Group {
                if model.isLoadingHistory && lines.isEmpty {
                    SkeletonBlock(height: 220, cornerRadius: Layout.Radius.medium)
                } else if let problem = model.historyProblem, lines.allSatisfy({ $0.points.count < 2 }) {
                    VStack(spacing: Layout.Space.s) {
                        Image(systemName: problem.icon)
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Brand.inkTertiary)
                        Text(problem.message)
                            .font(Typography.subheadline)
                            .foregroundStyle(Brand.inkSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Try again") { Task { await model.reloadHistory() } }
                            .buttonStyle(.text(Brand.accent))
                    }
                    .padding(.horizontal, Layout.Space.l)
                    .frame(maxWidth: .infinity, minHeight: 220)
                } else if lines.allSatisfy({ $0.points.count < 2 }) {
                    VStack(spacing: Layout.Space.s) {
                        Image(systemName: "chart.xyaxis.line")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Brand.inkTertiary)
                        Text("No trades in this range yet")
                            .font(Typography.subheadline)
                            .foregroundStyle(Brand.inkTertiary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220)
                } else {
                    OddsChart(
                        lines: lines,
                        highlighted: isRace ? model.selectedMarket.id : nil,
                        selectedDate: $scrubDate
                    )
                    .frame(height: 236)
                    .transition(.opacity)
                }
            }
            .animation(Motion.quick, value: lines.map(\.id))

            RangePicker(selection: model.interval) { interval in
                model.interval = interval
                Haptics.selection(enabled: environment.settings.hapticsEnabled)
            }
        }
        .padding(.horizontal, Layout.gutter)
    }

    /// Who each line is, and its chance: now, or at the moment under the
    /// finger while the chart is being scrubbed.
    private func legend(_ lines: [OddsLine]) -> some View {
        let highlighted = model?.selectedMarket.id
        return ScrollView(.horizontal) {
          HStack(spacing: Layout.Space.l) {
            ForEach(lines) { line in
                let value = scrubDate.flatMap { OddsChart.value(of: line, at: $0) } ?? line.current
                HStack(spacing: Layout.Space.xs) {
                    Circle()
                        .fill(OddsChart.raceColor(line, highlighted: highlighted))
                        .frame(width: 8, height: 8)
                    Text(line.label)
                        .font(Typography.footnote)
                        .foregroundStyle(Brand.inkSecondary)
                        .lineLimit(1)
                    Text(Format.probability(value))
                        .font(Typography.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(Brand.ink)
                        .contentTransition(.numericText())
                }
                .accessibilityElement(children: .combine)
            }
          }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .animation(Motion.quick, value: scrubDate)
    }

    // MARK: Markets

    /// The event's other markets. A game's come in sections (the game at a
    /// glance, spreads, totals, halves, player props) behind a row of
    /// chips; an election's are one list, likeliest first. Either way the
    /// first few show, and the rest wait behind "Show all".
    private func marketsSection(_ model: MarketDetailViewModel) -> some View {
        let group = groups.first { $0.id == groupID } ?? groups[0]
        let expanded = expandedGroups.contains(group.id)
        let rows = expanded ? group.markets : Array(group.markets.prefix(Self.collapsedRows))

        return VStack(alignment: .leading, spacing: Layout.Space.m) {
            if groups.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: Layout.Space.s) {
                        ForEach(groups) { candidate in
                            FilterChip(title: candidate.title, isSelected: candidate.id == group.id) {
                                guard candidate.id != group.id else { return }
                                withAnimation(Motion.quick) { groupID = candidate.id }
                                Haptics.selection(enabled: environment.settings.hapticsEnabled)
                            }
                        }
                    }
                    .padding(.horizontal, Layout.gutter)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            } else {
                SectionHeader(title: group.title)
                    .padding(.horizontal, Layout.gutter)
            }

            LazyVStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, market in
                    if index > 0 { DottedRule() }
                    marketRow(model, market)
                }
            }
            .padding(.horizontal, Layout.gutter)
            .id(group.id)
            .transition(.opacity)
            // The rows on screen stream from the socket, so their odds move
            // with the book, not every 10 seconds.
            .task(id: rows.map(\.id)) { await model.watch(rows) }

            if group.markets.count > Self.collapsedRows {
                Button {
                    withAnimation(Motion.quick) {
                        if expanded {
                            expandedGroups.remove(group.id)
                        } else {
                            expandedGroups.insert(group.id)
                        }
                    }
                    Haptics.selection(enabled: environment.settings.hapticsEnabled)
                } label: {
                    HStack(spacing: Layout.Space.xs) {
                        Text(expanded ? "Show fewer" : "Show all \(group.markets.count)")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .medium))
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(Brand.card))
                    .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .padding(.horizontal, Layout.gutter)
            }
        }
    }

    /// Tapping a row makes it the market on screen: the number, the chart
    /// and the Buy buttons below all follow.
    @ViewBuilder
    private func marketRow(_ model: MarketDetailViewModel, _ market: Market) -> some View {
        if isCombining, let row = comboLadder(model, market) {
            ComboLadderRow(ladder: row, place: .market).padding(.vertical, Layout.Space.m)
        } else {
            plainRow(model, market)
        }
    }

    /// A market as two picks, at the page's own live price.
    private func comboLadder(_ model: MarketDetailViewModel, _ market: Market) -> ComboLadder? {
        ComboCatalog.row(market, in: event)?
            .repriced(chances: model.chance(of: market).flatMap { chance in market.yesTokenId.map { [$0: chance] } } ?? [:], asks: [:])
    }

    private func plainRow(_ model: MarketDetailViewModel, _ market: Market) -> some View {
        let isSelected = market.id == model.selectedMarket.id
        return Button {
            guard !isSelected else { return }
            Task { await model.select(market: market) }
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
        } label: {
            HStack(alignment: market.isTwoSided ? .top : .center, spacing: Layout.Space.m) {
                if market.isTwoSided {
                    twoSidedRow(model, market, isSelected: isSelected)
                } else {
                    outcomeRow(model, market, isSelected: isSelected)
                }
            }
            .padding(.vertical, Layout.Space.m)
            .padding(.horizontal, Layout.Space.m)
            .background(
                RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)
                    .fill(isSelected ? Brand.lilacLine.opacity(0.12) : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)
                    .strokeBorder(isSelected ? Brand.lilacLine.opacity(0.35) : .clear, lineWidth: 1)
            )
            .padding(.horizontal, -Layout.Space.m)
            .contentShape(Rectangle())
            .animation(Motion.quick, value: isSelected)
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    /// An outcome: its name, the swatch of its line if it is on the chart,
    /// today's move and its chance.
    private func outcomeRow(_ model: MarketDetailViewModel, _ market: Market, isSelected: Bool) -> some View {
        let chance = model.chance(of: market)
        return HStack(spacing: Layout.Space.s) {
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                Text(MarketBoard.rowTitle(market, in: event))
                    .font(isSelected ? Typography.bodyMedium : Typography.body)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                // The chance as a bar: the one on screen in lilac.
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Brand.hairline.opacity(0.45))
                        Capsule()
                            .fill(isSelected ? Brand.lilacLine : Brand.inkTertiary.opacity(0.55))
                            .frame(width: max(3, proxy.size.width * (chance ?? 0)))
                    }
                }
                .frame(height: 4)
                .animation(Motion.value, value: chance)
                .accessibilityHidden(true)
            }
            Spacer(minLength: Layout.Space.s)
            if let change = market.dayChange, abs(change) >= 0.01 {
                ChangeChip(change: change)
            }
            Text(Format.probability(chance))
                .font(Typography.probability)
                .foregroundStyle(market.closed == true ? Brand.inkTertiary : Brand.ink)
                .contentTransition(.numericText())
                .frame(minWidth: 52, alignment: .trailing)
        }
    }

    /// A line with two sides: its name, then both sides' chances either
    /// side of a small tug.
    private func twoSidedRow(_ model: MarketDetailViewModel, _ market: Market, isSelected: Bool) -> some View {
        let labels = market.outcomeLabels
        let first = model.chance(of: market)
        return VStack(alignment: .leading, spacing: Layout.Space.s) {
            Text(MarketBoard.rowTitle(market, in: event))
                .font(isSelected ? Typography.bodyMedium : Typography.body)
                .foregroundStyle(Brand.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            HStack(spacing: Layout.Space.s) {
                Text("\(labels[0]) \(Format.probability(first))")
                    .lineLimit(1)
                OddsTug(split: first ?? 0.5, height: 4)
                    .frame(minWidth: 40)
                Text("\(Format.complementProbability(first)) \(labels[1])")
                    .lineLimit(1)
            }
            .font(Typography.caption.monospacedDigit())
            .foregroundStyle(Brand.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Stats

    /// The market's properties as plain rows, label left, figure right,
    /// a dotted rule between each: read down, not across a grid.
    private func statsSection(_ model: MarketDetailViewModel) -> some View {
        let market = model.selectedMarket
        let rows: [(String, String)] = [
            ("Volume", Format.compactCurrency(market.volumeTotal)),
            ("24h volume", Format.compactCurrency(market.volume24hr?.value)),
            ("Liquidity", Format.compactCurrency(market.liquidityTotal)),
            ("Spread", model.book.spread.map { Format.cents($0) } ?? "—"),
            ("Closes", "\(Format.timeRemaining(until: market.resolvedEndDate)) · \(Format.date(market.resolvedEndDate))"),
            ("Limit order minimum", (model.book.minimumOrderSize ?? market.minimumOrderSize).map { "\(Format.shares($0)) shares" } ?? "—")
        ]
        return VStack(alignment: .leading, spacing: Layout.Space.xs) {
            SectionHeader(title: "Market")
            VStack(spacing: 0) {
                ForEach(rows, id: \.0) { label, value in
                    if label != rows.first?.0 { DottedRule() }
                    propertyRow(label, value)
                }
            }
        }
        .padding(.horizontal, Layout.gutter)
    }

    private func propertyRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Layout.Space.m) {
            Text(label)
                .font(Typography.callout)
                .foregroundStyle(Brand.inkSecondary)
            Spacer(minLength: Layout.Space.m)
            Text(value)
                .font(Typography.callout.monospacedDigit())
                .foregroundStyle(Brand.ink)
                .numericValue(value)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, Layout.Space.m)
        .accessibilityElement(children: .combine)
    }

    // MARK: Order book

    private func orderBookSection(_ model: MarketDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            SectionHeader(
                title: "Order book",
                subtitle: "\(model.outcomeLabel) · best prices"
            )
            .padding(.horizontal, Layout.gutter)

            OrderBookView(book: model.book, theme: theme, isLoading: model.isLoadingBook,
                          outcomeLabel: model.outcomeLabel,
                          failed: model.bookFailed && !model.isAwaitingResult,
                          failureMessage: model.errorMessage,
                          ended: model.isAwaitingResult,
                          onRetry: { Task { await model.refresh() } })
                .padding(.horizontal, Layout.gutter)
        }
    }

    private func recentTradesSection(_ model: MarketDetailViewModel) -> some View {
        let trades = Array(model.recentTrades.prefix(8))
        return VStack(alignment: .leading, spacing: Layout.Space.xs) {
            SectionHeader(title: "Recent trades", subtitle: "Across all outcomes")
            VStack(spacing: 0) {
                ForEach(trades) { trade in
                    if trade.id != trades.first?.id { DottedRule() }
                    HStack(spacing: Layout.Space.s) {
                        Text(trade.side == .buy ? "Buy" : "Sell")
                            .font(Typography.subheadlineMedium)
                            .foregroundStyle(trade.side == .buy ? Palette.up : Palette.down)
                            .frame(width: 36, alignment: .leading)

                        if let outcome = trade.outcome, !outcome.isEmpty {
                            Text(outcome)
                                .font(Typography.subheadline)
                                .foregroundStyle(Brand.ink)
                                .lineLimit(1)
                        }

                        Spacer(minLength: Layout.Space.xs)

                        Text("\(Format.shares(trade.size)) at \(Format.cents(trade.price))")
                            .font(Typography.subheadline.monospacedDigit())
                            .foregroundStyle(Brand.ink)

                        Text(Format.relative(trade.date))
                            .font(Typography.footnote)
                            .foregroundStyle(Brand.inkTertiary)
                            .lineLimit(1)
                            .fixedSize()
                            .frame(minWidth: 58, alignment: .trailing)
                    }
                    .padding(.vertical, Layout.Space.m)
                    .accessibilityElement(children: .combine)
                }
            }
            // Five columns: past this size they'd wrap a letter at a time.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .padding(.horizontal, Layout.gutter)
    }

    private func relatedSection(_ model: MarketDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            SectionHeader(title: "Related markets")
                .padding(.horizontal, Layout.gutter)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: Layout.Space.m) {
                    ForEach(model.relatedEvents) { related in
                        NavigationLink {
                            MarketDetailView(
                                event: related,
                                initialMarket: related.primaryMarket
                            )
                        } label: {
                            FeaturedEventCard(event: related)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Layout.gutter)
            }
            .scrollClipDisabled()
        }
    }

    private func holdersSection(_ model: MarketDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xs) {
            SectionHeader(title: "Top holders", subtitle: model.outcomeLabel)
            VStack(spacing: 0) {
                ForEach(Array(model.holders.enumerated()), id: \.element.id) { index, holder in
                    if index > 0 { DottedRule() }
                    HStack(spacing: Layout.Space.m) {
                        Text("\(index + 1)")
                            .font(Typography.subheadline.monospacedDigit())
                            .foregroundStyle(Brand.inkTertiary)
                            .frame(minWidth: 18, alignment: .leading)
                        Text(holder.displayName)
                            .font(Typography.callout)
                            .foregroundStyle(Brand.ink)
                            .lineLimit(1)
                        Spacer()
                        Text("\(Format.shares(holder.amount)) shares")
                            .font(Typography.callout.monospacedDigit())
                            .foregroundStyle(Brand.inkSecondary)
                    }
                    .padding(.vertical, Layout.Space.m)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.horizontal, Layout.gutter)
    }

    @ViewBuilder
    private var descriptionSection: some View {
        if let description = event.description ?? initialMarket?.description,
           !description.isEmpty {
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                SectionHeader(title: "About")
                Text(description)
                    .font(Typography.callout)
                    .lineSpacing(3)
                    .foregroundStyle(Brand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Rules & resolution") { showsRules = true }
                    .buttonStyle(.pill(.quiet, tint: theme.onField))
                    .padding(.top, Layout.Space.xs)
            }
            .padding(.horizontal, Layout.gutter)
        }
    }

    // MARK: Trade bar

    private func tradeBar(_ model: MarketDetailViewModel) -> some View {
        // E · the tab bar has folded away: its glass comes back as a back
        // orb under the thumb and the Buy dock beside it.
        GlassEffectContainer(spacing: Layout.Space.s) {
         VStack(spacing: Layout.Space.s) {
          HStack(spacing: Layout.Space.s) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Brand.ink)
                    .frame(width: takesCombos(model) ? 56 : 66, height: takesCombos(model) ? 56 : 66)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Back")
            if !model.canTrade {
                HStack(spacing: Layout.Space.s) {
                    Image(systemName: "moon.zzz")
                        .foregroundStyle(Brand.inkTertiary)
                    Text(
                        model.selectedMarket.closed == true
                            ? "This market has closed."
                            : model.isAwaitingResult
                                ? (model.event.ended == true ? "Game over · awaiting the result" : "Trading ended · awaiting the result")
                                : "This market isn’t accepting orders."
                    )
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.inkSecondary)
                }
                .padding(.horizontal, Layout.Space.l)
                .frame(maxWidth: .infinity, minHeight: 66)
                .glassEffect(.regular, in: .capsule)
            } else if isCombining {
                comboSides(model)
                comboOrb
            } else {
                HStack(spacing: Layout.Space.s) {
                    tradeButton(
                        model,
                        label: model.selectedMarket.outcomeLabels.first ?? "Yes",
                        price: model.selectedYes,
                        isYes: true
                    )
                    tradeButton(
                        model,
                        label: model.selectedMarket.outcomeLabels.count > 1
                            ? model.selectedMarket.outcomeLabels[1] : "No",
                        price: model.selectedYes.map { 1 - $0 },
                        isYes: false
                    )
                }
                .padding(6)
                .glassEffect(.regular, in: .capsule)
                .animation(Motion.quick, value: model.selectedMarket.id)
                if takesCombos(model) { comboOrb }
            }
          }
          if isCombining, !environment.comboDraft.draft.legs.isEmpty {
              ComboBar(place: .market) {
                  chrome?.combo = .review
              }
              .transition(.move(edge: .bottom).combined(with: .opacity))
          }
         }
        }
        .animation(Motion.standard, value: isCombining)
        .animation(Motion.standard, value: environment.comboDraft.draft.legs.isEmpty)
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
        .padding(.bottom, Layout.Space.xs)
    }

    /// Polymarket takes something here in combos.
    private func takesCombos(_ model: MarketDetailViewModel) -> Bool {
        model.canTrade && (event.markets ?? [initialMarket].compactMap(\.self)).contains(where: \.isComboReady)
    }

    /// Turns the page's prices into picks, and back.
    private var comboOrb: some View {
        Button {
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
            isCombining.toggle()
        } label: {
            Group {
                if isCombining {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(Brand.ink)
                } else {
                    ComboGlyph(chances: [0.78, 0.7, 0.6], isBare: true)
                }
            }
            .frame(width: 56, height: 56)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(isCombining ? "Stop building a combo" : "Build a combo")
        .accessibilityIdentifier("combo.mode")
    }

    /// The market on screen as two picks, where the Buy buttons were.
    @ViewBuilder private func comboSides(_ model: MarketDetailViewModel) -> some View {
        if let ladder = comboLadder(model, model.selectedMarket), let offer = ladder.offers.first {
            ComboSides(offer: offer, ladder: ladder, place: .market, look: .small)
                .clipShape(Capsule())
                .padding(5)
                // Two sides in one bar: past this size they'd leave it.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .glassEffect(.regular, in: .capsule)
        } else {
            Text("This one doesn’t go in combos. Pick from the markets above.")
                .font(Typography.footnote)
                .foregroundStyle(Brand.inkSecondary)
                .padding(.horizontal, Layout.Space.l)
                .frame(maxWidth: .infinity, minHeight: 56)
                .glassEffect(.regular, in: .capsule)
        }
    }

    private func toggleLiveActivity() {
        guard let model else { return }
        if liveActivity.isTracking {
            liveActivity.stop()
        } else {
            guard let tokenId = model.activeTokenId,
                  let probability = model.displayedProbability else { return }
            liveActivity.start(
                market: model.selectedMarket,
                tokenId: tokenId,
                outcomeLabel: model.outcomeLabel,
                probability: probability,
                book: model.book,
                category: category,
                tracksYes: model.isViewingYes
            )
            // Say what happened: the Dynamic Island shows it on most phones,
            // but not every phone has one, and a refusal was silent before.
            toast = liveActivity.isTracking
                ? ResultToast(kind: .collected, title: "Tracking on your Lock Screen",
                              detail: "Until you leave this market")
                : ResultToast(kind: .failed, title: "Couldn’t start tracking",
                              detail: liveActivity.isAvailable
                                ? "Try again in a moment"
                                : "Turn on Live Activities in Settings › Pulse")
        }
        Haptics.selection(enabled: environment.settings.hapticsEnabled)
    }

    /// Validate the tapped side independently of the side shown in the book.
    private func openTrade(_ model: MarketDetailViewModel, isYes: Bool, side: OrderSide = .buy) {
        let labels = model.selectedMarket.outcomeLabels
        let label = isYes
            ? (labels.first ?? "Yes")
            : (labels.count > 1 ? labels[1] : "No")
        guard let tokenId = isYes
            ? model.selectedMarket.yesTokenId
            : model.selectedMarket.noTokenId,
            model.selectedMarket.isTradable, !model.isAwaitingResult
        else {
            toast = ResultToast(kind: .failed, title: "Trading unavailable",
                                detail: "This outcome isn’t accepting orders.")
            return
        }

        tradeRequest = TradeRequest(
            event: event,
            market: model.selectedMarket,
            tokenId: tokenId,
            outcomeLabel: label,
            isYes: isYes,
            side: side
        )
    }

    private func tradeButton(
        _ model: MarketDetailViewModel,
        label: String,
        price: Double?,
        isYes: Bool
    ) -> some View {
        Button {
            openTrade(model, isYes: isYes)
        } label: {
            // Drops words before it truncates: "Buy Yes 62¢", then
            // "Yes 62¢", then "Yes", so the largest text sizes still read.
            // Each step is measured against the longer of the two labels,
            // so the pair always drops words together: never "Buy Lakers"
            // beside a bare "Timberwolves".
            let labels = model.selectedMarket.outcomeLabels
            let longest = labels.max { $0.count < $1.count } ?? label
            ViewThatFits(in: .horizontal) {
                sized(by: HStack(spacing: Layout.Space.s) { Text("Buy \(longest)"); priceText(price) }) {
                    HStack(spacing: Layout.Space.s) {
                        Text("Buy \(label)")
                        priceText(price)
                    }
                }
                sized(by: HStack(spacing: Layout.Space.s) { Text(longest); priceText(price) }) {
                    HStack(spacing: Layout.Space.s) {
                        Text(label)
                        priceText(price)
                    }
                }
                // A long name keeps its price, one above the other.
                VStack(spacing: 0) {
                    Text(label).font(Typography.caption)
                    priceText(price)
                }
                Text(label)
            }
            .lineLimit(1)
        }
        .buttonStyle(tradeStyle(model, isYes: isYes))
        .accessibilityLabel("Buy \(label) at \(Format.cents(price))")
    }

    /// Green and red mean Yes and No. Two named sides, a team or Over and
    /// Under, are neither: they take their colours from the chart, ink and
    /// violet, so the button matches the line and the number above it.
    private func tradeStyle(_ model: MarketDetailViewModel, isYes: Bool) -> PulseButtonStyle {
        guard model.selectedMarket.isTwoSided else {
            return isYes ? .washYes : .washNo
        }
        return .prominent(isYes ? Brand.series[0] : Brand.series[1], ink: Brand.onAccent)
    }

    /// The content, at least as wide as `template` (which is never seen).
    private func sized<Template: View, Content: View>(
        by template: Template,
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        ZStack {
            template.hidden()
            content()
        }
    }

    private func priceText(_ price: Double?) -> some View {
        Text(Format.cents(price))
            .monospacedDigit()
            .opacity(0.85)
            .contentTransition(.numericText())
            .animation(Motion.value, value: price)
    }
}

// MARK: - Odds chart

/// The odds over time, in Swift Charts: one line per outcome, scrubbable.
///
/// One line (a Yes/No market) gets a soft fill and a dotted rule where the
/// range opened, so up and down read at a glance. Two lines are the two
/// sides of one market. More are a race, measured from zero so the gaps
/// between them are true. Lines are never green or red: those mean Yes
/// and No, and a falling line is not "No".
struct OddsChart: View {
    let lines: [OddsLine]
    /// The market on screen, drawn heavier when several are compared.
    var highlighted: String?
    /// The moment under the finger. Charts' own selection gesture rather
    /// than a drag laid over the plot, which took every touch so the page
    /// couldn't scroll over the chart.
    @Binding var selectedDate: Date?

    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @Environment(\.colorScheme) private var colorScheme

    private var isSingle: Bool { lines.count == 1 }
    private var isRace: Bool { lines.count > 2 || highlighted != nil }

    /// The scrubbed moment, snapped to the nearest sample of the first line.
    private var anchor: Date? {
        guard let selectedDate, let points = lines.first?.points, !points.isEmpty else { return nil }
        return points.min {
            abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
        }?.date
    }

    /// Times for a range within a day ("14:00"), day and time up to two
    /// days ("Mon 14:00"), dates up to a few months ("Dec 21") and month
    /// and year beyond. The system default read "Dec 21 at 14".
    private var axisDateFormat: Date.FormatStyle {
        let dates = lines.flatMap { [$0.points.first?.date, $0.points.last?.date] }.compactMap { $0 }
        let span = (dates.max() ?? .now).timeIntervalSince(dates.min() ?? .now)
        switch span {
        case ..<(26 * 3600): return .dateTime.hour().minute()
        case ..<(2.5 * 86_400): return .dateTime.weekday(.abbreviated).hour().minute()
        case ..<(120 * 86_400): return .dateTime.month(.abbreviated).day()
        default: return .dateTime.month(.abbreviated).year(.twoDigits)
        }
    }

    private var domain: ClosedRange<Double> {
        let values = lines.flatMap { $0.points.map(\.p) }
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        if isRace { return 0...min(1, max(0.1, high + 0.08)) }
        // Pad by a tenth of the range so a flat line isn't glued to an edge.
        let padding = max(0.02, (high - low) * 0.1)
        return max(0, low - padding)...min(1, high + padding)
    }

    private func color(_ line: OddsLine) -> Color {
        if isRace { return Self.raceColor(line, highlighted: highlighted) }
        // One line is the market itself: Pulse's lilac. Two named sides
        // keep the colours their buttons and numbers use.
        return isSingle ? Brand.lilacLine : Brand.series[line.colorIndex % Brand.series.count]
    }

    /// In a race, the market on screen is lilac and the field is grey, so
    /// the eye follows one line and the rest are context.
    static func raceColor(_ line: OddsLine, highlighted: String?) -> Color {
        line.marketId == highlighted ? Brand.lilacLine : Brand.inkTertiary.opacity(0.6)
    }

    private func isLead(_ line: OddsLine) -> Bool { isSingle || line.marketId == highlighted }

    /// Where the lead line's fill stops: the floor for one line, a shallow
    /// band under the line in a race.
    private func fillFloor(_ p: Double) -> Double {
        guard isRace else { return domain.lowerBound }
        return max(domain.lowerBound, p - (domain.upperBound - domain.lowerBound) * 0.16)
    }

    private var fillOpacity: Double {
        switch (isRace, colorScheme == .dark) {
        case (true, true): 0.2
        case (true, false): 0.12
        case (false, true): 0.26
        case (false, false): 0.16
        }
    }

    private func width(_ line: OddsLine) -> CGFloat {
        guard let highlighted else { return 2 }
        return line.marketId == highlighted ? 2.6 : 1.6
    }

    /// A line's chance at a moment: the last sample at or before it.
    /// "Yes 48%, up from 35%, between 30% and 60%." per line, leaders first.
    private var spokenSummary: String {
        let percent: (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }
        return lines.prefix(4).compactMap { line -> String? in
            guard let first = line.points.first?.p, let last = line.current else { return nil }
            let values = line.points.map(\.p)
            let move = abs(last - first) < 0.005 ? "unchanged"
                : "\(last > first ? "up" : "down") from \(percent(first))"
            return "\(line.label) \(percent(last)), \(move), between \(percent(values.min() ?? last)) and \(percent(values.max() ?? last))."
        }.joined(separator: " ")
    }

    static func value(of line: OddsLine, at date: Date) -> Double? {
        line.points.last { $0.date <= date }?.p ?? line.points.first?.p
    }

    var body: some View {
        Chart {
            if isSingle, let first = lines.first?.points.first {
                // Where the range opened, dotted: above it is up, below down.
                RuleMark(y: .value("Opening", first.p))
                    .foregroundStyle(Brand.hairline)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.01, 4]))
            }

            ForEach(lines) { line in
                ForEach(line.points) { point in
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value("Chance", point.p),
                        series: .value("Outcome", line.id)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color(line))
                    .lineStyle(StrokeStyle(lineWidth: width(line), lineCap: .round, lineJoin: .round))

                    if isLead(line) {
                        // One line fills to the floor. In a race the leader
                        // sits near the top of a 0–100% chart, and a fill to
                        // the floor was a heavy lilac slab over the field, so
                        // it gets a shallow glow that follows the line.
                        AreaMark(
                            x: .value("Time", point.date),
                            yStart: .value("Floor", fillFloor(point.p)),
                            yEnd: .value("Chance", point.p),
                            series: .value("Outcome", line.id)
                        )
                        .interpolationMethod(.monotone)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Brand.lilacLine.opacity(fillOpacity), Brand.lilacLine.opacity(0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }

                // The live end of each line.
                if anchor == nil, let last = line.points.last {
                    PointMark(x: .value("Time", last.date), y: .value("Chance", last.p))
                        .symbol {
                            if isLead(line) || !isRace {
                                ZStack {
                                    Circle().fill(color(line).opacity(0.2)).frame(width: 18, height: 18)
                                    Circle().fill(color(line)).frame(width: 8, height: 8)
                                        .overlay(Circle().strokeBorder(Brand.canvas, lineWidth: 1.5))
                                }
                            } else {
                                Circle().fill(color(line)).frame(width: 5, height: 5)
                            }
                        }
                }
            }

            if let anchor {
                RuleMark(x: .value("Selected", anchor))
                    .foregroundStyle(Brand.inkTertiary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(
                        position: .top,
                        spacing: Layout.Space.xs,
                        overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
                    ) {
                        scrubCaption(at: anchor)
                    }

                ForEach(lines) { line in
                    if let p = Self.value(of: line, at: anchor) {
                        PointMark(x: .value("Time", anchor), y: .value("Chance", p))
                            .foregroundStyle(color(line))
                            .symbolSize(70)
                    }
                }
            }
        }
        // Room for the live dot's halo: it never touches the axis labels
        // or gets cut off at 0% and 100%.
        .chartYScale(domain: domain, range: .plotDimension(padding: 8))
        .chartXScale(range: .plotDimension(startPadding: 0, endPadding: 10))
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 4]))
                    .foregroundStyle(Brand.hairline.opacity(0.7))
                AxisValueLabel {
                    if let probability = value.as(Double.self) {
                        Text(Format.probability(probability))
                            .font(Typography.caption)
                            .foregroundStyle(Brand.inkTertiary)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(date, format: axisDateFormat)
                            .font(Typography.caption)
                            .foregroundStyle(Brand.inkTertiary)
                    }
                }
            }
        }
        .chartXSelection(value: $selectedDate)
        // Spoken as one summary: where each line ends, where it started and
        // its range, instead of a canvas VoiceOver can't read.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Price chart")
        .accessibilityValue(spokenSummary)
        // Felt under the finger: a tick on touching down, a light detent at
        // each sample, and a firm one where the leading line crosses the
        // price the range opened at.
        .onChange(of: anchor) { old, new in
            guard let new, old != new else { return }
            let enabled = environment?.settings.hapticsEnabled ?? true
            guard let old, let line = lines.first, let open = line.points.first?.p else {
                Haptics.selection(enabled: enabled)
                return
            }
            if let before = Self.value(of: line, at: old),
               let after = Self.value(of: line, at: new),
               (before - open) * (after - open) < 0 {
                Haptics.detent(.major, enabled: enabled)
            } else {
                Haptics.detent(.minor, enabled: enabled)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilitySummary)
    }

    /// The moment, and for one or two lines their values; a race's values
    /// are read from the legend above the chart instead.
    private func scrubCaption(at date: Date) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xxs) {
            if !isRace {
                ForEach(lines) { line in
                    HStack(spacing: Layout.Space.xs) {
                        if lines.count > 1 {
                            Circle().fill(color(line)).frame(width: 6, height: 6)
                        }
                        Text(Format.probability(Self.value(of: line, at: date)))
                            .font(Typography.captionMedium.monospacedDigit())
                            .foregroundStyle(Brand.ink)
                    }
                }
            }
            Text(Format.dateTime(date))
                .font(Typography.caption)
                .foregroundStyle(Brand.inkSecondary)
        }
        .padding(.horizontal, Layout.Space.s)
        .padding(.vertical, Layout.Space.xs)
        .glassEffect(.regular, in: .rect(cornerRadius: Layout.Radius.small))
    }

    private var accessibilitySummary: String {
        let parts = lines.compactMap { line -> String? in
            guard let first = line.points.first, let last = line.points.last else { return nil }
            let direction = last.p >= first.p ? "rose" : "fell"
            return "\(line.label) \(direction) from \(Format.probability(first.p)) to \(Format.probability(last.p))"
        }
        guard !parts.isEmpty else { return "Odds chart, no data" }
        return "Odds chart. " + parts.joined(separator: ". ") + ", over the selected range."
    }
}

// MARK: - Tug

/// Two sides of one market as a bar split at the odds, the first side in
/// ink and the second in violet: the Pulse mark, unrolled.
struct OddsTug: View {
    /// The first side's share, 0–1.
    let split: Double
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geometry in
            let gap: CGFloat = height >= 8 ? 3 : 2
            let width = max(0, geometry.size.width - gap)
            let first = width * CGFloat(min(max(split, 0), 1))
            HStack(spacing: gap) {
                Capsule().fill(Brand.series[0]).frame(width: first)
                Capsule().fill(Brand.series[1]).frame(width: width - first)
            }
        }
        .frame(height: height)
        .animation(Motion.value, value: split)
        .accessibilityHidden(true)
    }
}

// MARK: - Flow layout

/// Lays its children out in rows, wrapping to the next when one is full.
struct FlowLayout: SwiftUI.Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: LayoutSubviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: LayoutSubviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height)
                )
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: LayoutSubviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.indices.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? min(size.width, width) : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

// MARK: - Order book

struct OrderBookView: View {
    @HotReloadObserver private var hotReload
    let book: OrderBook
    let theme: Palette.Theme
    var isLoading: Bool = false
    /// The outcome this book trades, for column titles in plain words.
    var outcomeLabel: String = "Yes"
    /// Loading failed, so an empty book means "unknown", not "no orders".
    var failed: Bool = false
    /// Why, in a sentence, when there is a reason to give.
    var failureMessage: String? = nil
    /// Trading has stopped, so an empty book is expected.
    var ended: Bool = false
    var onRetry: (() -> Void)?
    var maxLevels: Int = 6
    /// Grows with the text, so the levels never print over each other.
    @ScaledMetric(relativeTo: .subheadline) private var levelHeight: CGFloat = 26

    /// Depth bars are scaled to the largest level in view, so the relative
    /// sizes are readable even when one side dwarfs the other.
    private var maxSize: Double {
        let sizes = (book.bids.prefix(maxLevels) + book.asks.prefix(maxLevels)).map(\.size)
        return sizes.max() ?? 1
    }

    var body: some View {
        VStack(spacing: Layout.Space.m) {
            if isLoading && book.bids.isEmpty && book.asks.isEmpty {
                ForEach(0..<4, id: \.self) { _ in SkeletonBlock(height: 18) }
            } else if failed {
                VStack(spacing: Layout.Space.s) {
                    Text(failureMessage ?? "Couldn’t load the order book.")
                        .multilineTextAlignment(.center)
                        .font(Typography.subheadline)
                        .foregroundStyle(theme.onField.opacity(0.68))
                    if let onRetry {
                        Button("Try again", action: onRetry)
                            .buttonStyle(.text(Brand.accent))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, Layout.Space.s)
            } else if book.bids.isEmpty && book.asks.isEmpty {
                Text(ended ? "Trading has ended." : "No open orders right now.")
                    .font(Typography.subheadline)
                    .foregroundStyle(theme.onField.opacity(0.68))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, Layout.Space.l)
            } else {
                HStack(alignment: .top, spacing: Layout.Space.l) {
                    column(
                        title: "Buying \(outcomeLabel)",
                        levels: Array(book.bids.prefix(maxLevels)),
                        tint: Palette.up,
                        alignment: .leading
                    )
                    column(
                        title: "Selling \(outcomeLabel)",
                        levels: Array(book.asks.prefix(maxLevels)),
                        tint: Palette.down,
                        alignment: .trailing
                    )
                }
            }
        }
        .padding(.top, Layout.Space.xs)
        // Four columns of figures: past this size they no longer fit a phone.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func column(
        title: String,
        levels: [OrderBookLevel],
        tint: Color,
        alignment: HorizontalAlignment
    ) -> some View {
        VStack(alignment: alignment, spacing: Layout.Space.xs) {
            Text(title)
                .font(Typography.footnote)
                .foregroundStyle(Brand.inkTertiary)
                .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)

            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                ZStack(alignment: alignment == .leading ? .leading : .trailing) {
                    // Depth bar behind the numbers.
                    GeometryReader { geometry in
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(tint == Palette.up ? Brand.yesTint : Brand.noTint)
                            .frame(width: geometry.size.width * (level.size / maxSize))
                            .frame(
                                maxWidth: .infinity,
                                alignment: alignment == .leading ? .leading : .trailing
                            )
                    }

                    HStack {
                        if alignment == .trailing { Spacer(minLength: 0) }
                        Text(Format.preciseCents(level.price))
                            .font(Typography.tabularMedium)
                            .foregroundStyle(tint)
                        Spacer(minLength: Layout.Space.s)
                        Text(Format.compactShares(level.size))
                            .font(Typography.tabular)
                            .foregroundStyle(theme.onField.opacity(0.68))
                        if alignment == .leading { Spacer(minLength: 0) }
                    }
                    .padding(.horizontal, Layout.Space.xs)
                }
                .lineLimit(1)
                .frame(height: levelHeight)
                .animation(Motion.value, value: level.size)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Rules sheet

struct MarketRulesSheet: View {
    @HotReloadObserver private var hotReload
    private var theme: Palette.Theme { Palette.brand }
    let event: Event
    let market: Market?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    if let description = market?.description ?? event.description {
                        labelled("Resolution criteria", description)
                    }
                    if let source = market?.resolutionSource ?? event.resolutionSource,
                       !source.isEmpty {
                        labelled("Resolution source", source)
                    }
                    labelled("Closes", Format.dateTime(market?.resolvedEndDate ?? event.resolvedEndDate))

                    if market?.negRisk == true {
                        labelled(
                            "Negative risk",
                            """
                            This event's outcomes are mutually exclusive. Buying \
                            "No" across outcomes is capital-efficient because only \
                            one outcome can resolve true.
                            """
                        )
                    }

                    RiskNotice()
                }
                .padding(Layout.gutter)
            }
            .background(ColourField(market: event.id))
            .navigationTitle("Rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func labelled(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xs) {
            Text(title)
                .font(Typography.footnote)
                .foregroundStyle(Brand.inkTertiary)
            Text(body)
                .font(Typography.callout)
                .foregroundStyle(theme.onField)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
