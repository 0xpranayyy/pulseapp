import Foundation
import Observation
import SwiftUI
import PulseCore

@MainActor
@Observable
final class MarketDetailViewModel {
    private(set) var event: Event
    private(set) var selectedMarket: Market

    /// Live book for the currently selected outcome token.
    private(set) var book: OrderBook = .empty
    /// The chart's lines as fetched, for the range requested, leader first.
    private var rawLines: [RawLine] = [] {
        didSet { refitLines(now: true) }
    }
    /// Bumped by every chart load, so a slow, older load can't overwrite a
    /// newer one (switching range twice quickly).
    @ObservationIgnored private var chartGeneration = 0

    /// The odds chart: one line per outcome being compared, each fitted to
    /// the range on screen, opened by its last earlier price and ending at
    /// its current one, so the lines follow live prices between fetches.
    ///
    /// Stored, and refitted at most twice a second, only when a line's
    /// end visibly moves. Its right edge is "now" rounded down to 15
    /// seconds: fitting to the exact second on every redraw slid the whole
    /// chart, labels and all, sideways several times a second.
    private(set) var lines: [OddsLine] = []
    @ObservationIgnored private var lastFit = Date.distantPast
    @ObservationIgnored private var refitScheduled = false

    /// Refits now, or schedules one refit within half a second.
    private func refitLines(now immediate: Bool = false) {
        if !immediate {
            guard !refitScheduled else { return }
            let wait = 0.5 - Date().timeIntervalSince(lastFit)
            if wait > 0 {
                refitScheduled = true
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(wait))
                    guard let self else { return }
                    refitScheduled = false
                    refitLines(now: true)
                }
                return
            }
        }
        lastFit = Date()
        let edge = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 15).rounded(.down) * 15)
        let fitted = rawLines.enumerated().map { index, line in
            let points = line.invert ? line.raw.map { PricePoint(t: $0.t, p: 1 - $0.p) } : line.raw
            // Rounded to a tenth of a cent: below that the line can't move
            // a pixel, and the chart is left alone.
            let latest = current(of: line).map { ($0 * 1000).rounded() / 1000 }
            return OddsLine(
                id: line.id,
                marketId: line.marketId,
                label: line.label,
                colorIndex: index,
                points: PriceSeries.fitted(points, span: interval.span, now: edge, current: latest)
            )
        }
        if fitted != lines { lines = fitted }
    }

    /// The single line, for a plain Yes/No market.
    var history: [PricePoint] { lines.first?.points ?? [] }
    /// The biggest holders of each side, first outcome then second.
    private(set) var holderSides: [[Holder]] = []
    private(set) var recentTrades: [MarketTrade] = []
    /// Other live events sharing a tag with this one.
    private(set) var relatedEvents: [Event] = []

    private(set) var isLoadingHistory = false
    /// Set when the chart couldn't load at all, so it says why instead of
    /// "no trades".
    private(set) var historyProblem: ScreenProblem?
    @ObservationIgnored private var bookGeneration = 0
    @ObservationIgnored private var isVisible = false
    private(set) var isLoadingBook = false
    private(set) var socketState: SocketState = .idle
    private(set) var errorMessage: String?

    /// Last price seen on the stream, which leads the REST snapshot.
    private(set) var livePrice: Double?

    /// Yes prices from the order book for the event's other markets, by
    /// market id: a batch quote on open and every 10 seconds, and the
    /// socket between those for the rows and lines on screen.
    private(set) var liveYes: [String: Double] = [:]
    /// Bid, ask and last trade per streamed token, for the display rule.
    @ObservationIgnored private var tokenQuotes: [String: TokenQuote] = [:]
    /// The market each Yes token prices.
    @ObservationIgnored private var marketByYesToken: [String: String] = [:]
    /// Yes tokens of the rows on screen, which the socket also streams.
    @ObservationIgnored private var watchedTokens: [String] = []
    /// Tokens a live scene needs whatever is on screen: a football match's
    /// three results, so every trade on them reaches the pitch.
    @ObservationIgnored private var sceneTokens: [String] = []
    /// Called with each batch's trades: token, side, shares and price.
    @ObservationIgnored var onTrades: (([StreamedTrade]) -> Void)?
    private(set) var lastUpdate: Date?

    var interval: PriceHistoryInterval = .oneDay {
        didSet {
            guard interval != oldValue else { return }
            Task { await loadHistory() }
        }
    }

    /// Which side of the binary market the user is looking at.
    var isViewingYes: Bool = true {
        didSet {
            guard isViewingYes != oldValue else { return }
            Task { await loadBookAndHistory() }
        }
    }

    private let gamma: GammaService
    private let clob: ClobService
    private let data: DataService
    private let socket: MarketSocket

    init(
        event: Event,
        market: Market,
        gamma: GammaService,
        clob: ClobService,
        data: DataService,
        socket: MarketSocket,
        initialYes: Bool = true
    ) {
        self.isViewingYes = initialYes
        self.event = event
        self.selectedMarket = market
        self.gamma = gamma
        self.clob = clob
        self.data = data
        self.socket = socket
    }

    // MARK: Derived

    var activeTokenId: String? {
        isViewingYes ? selectedMarket.yesTokenId : selectedMarket.noTokenId
    }

    var outcomeLabel: String {
        let labels = selectedMarket.outcomeLabels
        if isViewingYes { return labels.first ?? "Yes" }
        return labels.count > 1 ? labels[1] : "No"
    }

    /// The probability to display: the live stream when it is current,
    /// otherwise the book midpoint, otherwise Gamma's figure.
    var displayedProbability: Double? {
        if let livePrice { return livePrice }
        if let mid = book.midpoint, mid > 0 { return mid }
        let gammaValue = selectedMarket.yesProbability
        return isViewingYes ? gammaValue : gammaValue.map { 1 - $0 }
    }

    /// True when the stream has dropped, so the UI can mark prices stale
    /// rather than presenting frozen numbers as current. Not while it is
    /// still connecting: the REST snapshot is fresh then, and flagging it
    /// made "Delayed" flash every time a market opened.
    var isPriceStale: Bool {
        switch socketState {
        case .reconnecting, .failed: true
        case .idle, .connecting, .live: false
        }
    }

    /// The order book couldn't be loaded and there is nothing to show.
    var bookFailed: Bool { errorMessage != nil && book.bids.isEmpty && book.asks.isEmpty }

    var canTrade: Bool { selectedMarket.isTradable && activeTokenId != nil && !isAwaitingResult }

    /// Trading has stopped but the market hasn't resolved: the game is over,
    /// or the end date has passed and the exchange has taken the book down.
    /// Gamma can still list such a market as accepting orders for hours.
    var isAwaitingResult: Bool {
        guard selectedMarket.closed != true else { return false }
        if event.ended == true { return true }
        let past = selectedMarket.resolvedEndDate.map { $0 <= Date() } ?? false
        return past && bookFailed
    }

    /// The selected market's Yes probability (its first side's), whichever
    /// side is in view.
    var selectedYes: Double? {
        isViewingYes ? displayedProbability : displayedProbability.map { 1 - $0 }
    }

    /// A market's Yes chance as a row shows it: the selected market's live
    /// figure, otherwise the order book's, otherwise Gamma's listing.
    func chance(of market: Market) -> Double? {
        if market.id == selectedMarket.id { return selectedYes }
        return liveYes[market.id] ?? market.yesProbability
    }

    private func market(id: String) -> Market? {
        id == selectedMarket.id ? selectedMarket : event.markets?.first { $0.id == id }
    }

    /// A line's price now: live for the market on screen, Gamma's for the rest.
    private func current(of line: RawLine) -> Double? {
        let yes: Double?
        if line.tracksActive {
            return displayedProbability
        } else if line.marketId == selectedMarket.id {
            yes = selectedYes
        } else {
            yes = liveYes[line.marketId] ?? market(id: line.marketId)?.yesProbability
        }
        return line.invert ? yes.map { 1 - $0 } : yes
    }

    /// The colour slot of a market's line on the chart, if it has one.
    func lineIndex(of market: Market) -> Int? {
        guard rawLines.count > 1 else { return nil }
        return rawLines.firstIndex { $0.marketId == market.id && !$0.invert }
    }

    // MARK: Loading

    func load() async {
        isVisible = true
        // Stream as soon as the book is in, rather than after every section
        // (holders, related markets) has loaded: the price goes live in a
        // fraction of the time.
        async let historyLoad: () = loadHistory()
        async let holdersLoad: () = loadHolders()
        async let tradesLoad: () = loadTrades()
        async let relatedLoad: () = loadRelated()
        async let quotesLoad: () = refreshQuotes()
        await loadBook()
        await startStreaming()
        _ = await (historyLoad, holdersLoad, tradesLoad, relatedLoad, quotesLoad)
    }

    /// A soccer match's other markets (spreads, goals, both teams to score,
    /// halftime, exact score, first to score, corners) come from linked
    /// listings. Adds them to the event and returns it, or nil when the
    /// event has none.
    func loadLinkedMarkets() async -> Event? {
        guard event.mayHaveLinkedMarkets,
              let linked = try? await gamma.linkedEvents(parentId: event.id), !linked.isEmpty,
              !Task.isCancelled else { return nil }
        let merged = event.mergingLinked(linked)
        guard (merged.markets?.count ?? 0) > (event.markets?.count ?? 0) else { return nil }
        event = merged
        marketByYesToken = [:]
        await refreshQuotes()
        return merged
    }

    /// Every open market's Yes price in one batch from the order book
    /// in chunks of 200. Rows and chart lines then read the book.
    func refreshQuotes() async {
        let markets = (event.markets ?? []).filter { $0.closed != true }
        if marketByYesToken.isEmpty {
            for market in markets {
                if let token = market.yesTokenId { marketByYesToken[token] = market.id }
            }
        }
        let prices = await clob.quotes(tokenIds: markets.compactMap(\.yesTokenId))
        guard !prices.isEmpty, !Task.isCancelled else { return }
        var next = liveYes
        for market in markets {
            if let token = market.yesTokenId, let price = prices[token] { next[market.id] = price }
        }
        guard next != liveYes else { return }
        withAnimation(Motion.value) { liveYes = next }
        refitLines()
    }

    /// Streams the rows on screen as well as the market in view, so every
    /// visible chance moves with the book. Capped so a "Show all" on a
    /// 300-line game can't flood the socket.
    func watch(_ markets: [Market]) async {
        let tokens = markets.prefix(40).compactMap(\.yesTokenId)
        guard tokens != watchedTokens else { return }
        watchedTokens = tokens
        await subscribeAll()
    }

    /// The market in view, every charted line and the watched rows.
    private func subscribeAll() async {
        guard isVisible, let active = activeTokenId else { return }
        let chart = MarketBoard.chartMarkets(for: event, selected: selectedMarket).compactMap(\.yesTokenId)
        var tokens = [active] + chart + watchedTokens
        for token in sceneTokens where !tokens.contains(token) { tokens.append(token) }
        await socket.subscribe(to: tokens)
    }

    /// Keeps these tokens streaming for a live scene.
    func watchForScene(_ tokens: [String]) async {
        guard tokens != sceneTokens else { return }
        sceneTokens = tokens
        await subscribeAll()
    }

    func refresh() async {
        await loadBookAndHistory()
        async let holdersLoad: () = loadHolders()
        async let tradesLoad: () = loadTrades()
        _ = await (holdersLoad, tradesLoad)
    }

    private func loadBookAndHistory() async {
        livePrice = nil
        async let bookLoad: () = loadBook()
        async let historyLoad: () = loadHistory()
        _ = await (bookLoad, historyLoad)
        await startStreaming()
    }

    func select(market: Market) async {
        guard market.id != selectedMarket.id else { return }
        let previous = Set(MarketBoard.chartMarkets(for: event, selected: selectedMarket).map(\.id))
        let next = Set(MarketBoard.chartMarkets(for: event, selected: market).map(\.id))
        selectedMarket = market
        livePrice = nil
        errorMessage = nil
        lastUpdate = nil
        holderSides = []
        recentTrades = []
        // The same lines stay up while they reload; a different chart
        // starts from its skeleton rather than showing the old one.
        if previous != next || rawLines.count < 2 { rawLines = [] }
        book = .empty
        async let holdersLoad: () = loadHolders()
        async let tradesLoad: () = loadTrades()
        await loadBookAndHistory()
        _ = await (holdersLoad, tradesLoad)
    }

    private func loadBook() async {
        bookGeneration += 1
        let generation = bookGeneration
        guard let tokenId = activeTokenId else {
            isLoadingBook = false
            return
        }
        isLoadingBook = true
        defer { if generation == bookGeneration { isLoadingBook = false } }
        do {
            let fresh = try await clob.book(tokenId: tokenId)
            guard generation == bookGeneration, tokenId == activeTokenId else { return }
            if !fresh.hasSameLevels(as: book) || book.assetId != fresh.assetId { book = fresh }
            lastUpdate = Date()
            errorMessage = nil
            refitLines()
        } catch let error as APIError where error == .cancelled {
            return
        } catch let error as APIError {
            guard generation == bookGeneration, tokenId == activeTokenId else { return }
            errorMessage = error.userMessage
        } catch {
            guard generation == bookGeneration, tokenId == activeTokenId else { return }
            errorMessage = "Couldn’t load the order book."
        }
    }

    /// The chart's retry.
    func reloadHistory() async { await loadHistory() }

    private func loadHistory() async {
        chartGeneration += 1
        let generation = chartGeneration
        let interval = interval
        let chart = MarketBoard.chartMarkets(for: event, selected: selectedMarket)

        var plan: [RawLine] = []
        var tokens: [String] = []
        if chart.count > 1 {
            for market in chart {
                guard let token = market.yesTokenId else { continue }
                tokens.append(token)
                plan.append(RawLine(marketId: market.id, label: MarketBoard.rowTitle(market, in: event),
                                    invert: false, tracksActive: false))
            }
        } else if selectedMarket.isTwoSided, let token = selectedMarket.yesTokenId {
            let labels = selectedMarket.outcomeLabels
            tokens = [token, token]
            plan = [
                RawLine(marketId: selectedMarket.id, label: labels[0], invert: false, tracksActive: false),
                RawLine(marketId: selectedMarket.id, label: labels[1], invert: true, tracksActive: false),
            ]
        } else if let token = activeTokenId {
            tokens = [token]
            plan = [RawLine(marketId: selectedMarket.id, label: outcomeLabel, invert: false, tracksActive: true)]
        }
        guard !plan.isEmpty else {
            isLoadingHistory = false
            historyProblem = nil
            rawLines = []
            return
        }

        isLoadingHistory = true
        defer { if generation == chartGeneration { isLoadingHistory = false } }

        // One request per distinct token: a two-sided line's sides share one.
        var fetched: [String: [PricePoint]] = [:]
        var failure: Error?
        // Side by side: four lines one after another took four round trips.
        // Each task returns its answer alone, never a (token, answer) pair:
        // see `concurrentMap`.
        let distinct = Array(Set(tokens))
        let answers: [Result<[PricePoint], Error>] = await concurrentMap(distinct) { [data, interval] token in
            do { return .success(try await data.priceHistory(tokenId: token, interval: interval)) }
            catch { return .failure(error) }
        }
        for (token, answer) in zip(distinct, answers) {
            switch answer {
            case .success(let points): fetched[token] = points
            case .failure(let error): failure = failure ?? error
            }
        }
        guard generation == chartGeneration, !Task.isCancelled else { return }
        // Only when nothing at all came back: one side failing still draws.
        if fetched.isEmpty, let failure, (failure as? APIError) != .cancelled {
            historyProblem = ScreenProblem(failure, fallback: "Couldn’t load the chart.")
        } else {
            historyProblem = nil
        }

        for index in plan.indices { plan[index].raw = fetched[tokens[index]] ?? [] }
        // A two-sided line keeps its sides in order, so each side keeps its
        // colour as the odds swing. Competing outcomes go leader first, so
        // the leader takes the first colour, ink.
        guard chart.count > 1 else {
            rawLines = plan
            return
        }
        rawLines = plan.enumerated()
            .sorted { a, b in
                let pa = current(of: a.element) ?? 0
                let pb = current(of: b.element) ?? 0
                return pa != pb ? pa > pb : a.offset < b.offset
            }
            .map(\.element)
            .filter { !$0.raw.isEmpty }
    }

    private func loadHolders() async {
        guard let conditionId = selectedMarket.conditionId else { return }
        let groups = (try? await data.holders(conditionId: conditionId, limit: 10)) ?? []
        guard conditionId == selectedMarket.conditionId else { return }
        let all = groups.flatMap(\.holders)
        holderSides = [0, 1].map { index in
            Array(all.filter { ($0.outcomeIndex ?? 0) == index }.sorted { $0.amount > $1.amount }.prefix(5))
        }
    }

    private func loadTrades() async {
        guard let conditionId = selectedMarket.conditionId else { return }
        let page = try? await data.trades(conditionId: conditionId, limit: 100)
        guard conditionId == selectedMarket.conditionId else { return }
        // A failed refresh keeps the trades already on screen.
        if let items = page?.items, items != recentTrades { recentTrades = items }
    }

    /// Related markets: other open events under this event's primary tag.
    /// Excludes this event so the list never points back at itself.
    private func loadRelated() async {
        guard let slug = event.tags?.first(where: { ($0.slug?.isEmpty == false) })?.slug else {
            return
        }
        let events = (try? await gamma.events(limit: 8, sort: .volume24hr, tagSlug: slug)) ?? []
        relatedEvents = events.filter { $0.id != event.id }.prefix(5).map { $0 }
    }

    // MARK: Streaming

    private func startStreaming() async {
        guard let tokenId = activeTokenId else { return }

        await socket.onStateChange { [weak self] state in
            Task { @MainActor in self?.socketState = state }
        }
        await socket.onEvents { [weak self] events in
            Task { @MainActor in self?.enqueue(events) }
        }
        _ = tokenId
        await subscribeAll()
    }

    func stopStreaming() {
        isVisible = false
        Task { [socket] in await socket.stop() }
    }

    /// Socket messages waiting for the next frame's worth of updates.
    @ObservationIgnored private var pendingEvents: [MarketEvent] = []
    @ObservationIgnored private var flushScheduled = false

    /// A busy market can send dozens of messages a second. They're applied
    /// in batches at most ten times a second — faster than a price can be
    /// read — so the screen redraws for what changed, not for every packet.
    private func enqueue(_ events: [MarketEvent]) {
        pendingEvents += events
        guard !flushScheduled else { return }
        flushScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard let self else { return }
            flushScheduled = false
            let batch = pendingEvents
            pendingEvents = []
            apply(batch)
        }
    }

    private func apply(_ events: [MarketEvent]) {
        guard let tokenId = activeTokenId else { return }
        // Work out the end state of the batch first, then write each
        // observed property at most once, and only if it changed: an
        // unchanged write would still redraw every view that reads it.
        var nextBook: OrderBook?
        var touched = Set<String>()
        var needsMetadata = false
        var trades: [StreamedTrade] = []

        for event in events {
            let asset = event.assetId
            if case let .lastTradePrice(_, price, size, side) = event, size > 0, sceneTokens.contains(asset) {
                trades.append(StreamedTrade(token: asset, side: side, size: size, price: price))
            }
            guard asset == tokenId || marketByYesToken[asset] != nil else { continue }
            var quote = tokenQuotes[asset] ?? TokenQuote()
            switch event {
            case .book(_, let newBook):
                if asset == tokenId { nextBook = newBook }
                quote.bid = newBook.bestBid
                quote.ask = newBook.bestAsk
            case .priceChange(_, _, let bid, let ask), .bestBidAsk(_, let bid, let ask, _):
                if let bid, bid > 0 { quote.bid = bid }
                if let ask, ask > 0 { quote.ask = ask }
            case .lastTradePrice(_, let price, _, _):
                quote.last = price
            case .tickSizeChange:
                // The tick size changed under us; the cached market's value is
                // now wrong and every later order would be rejected, so refetch.
                if asset == tokenId { needsMetadata = true }
            }
            tokenQuotes[asset] = quote
            touched.insert(asset)
        }

        // The price in view, by Polymarket's display rule: the midpoint,
        // or the last trade when the spread is wider than 10¢.
        let nextPrice = touched.contains(tokenId) ? tokenQuotes[tokenId]?.display : nil

        // Every other streamed row, moved only by a visible amount.
        var nextLive = liveYes
        for asset in touched where asset != tokenId {
            guard let marketId = marketByYesToken[asset], marketId != selectedMarket.id,
                  let price = tokenQuotes[asset]?.display else { continue }
            // A fifth of a cent or more: smaller moves change no figure on
            // screen, and redrawing for them only costs frames.
            if abs((nextLive[marketId] ?? -1) - price) >= 0.002 { nextLive[marketId] = price }
        }

        if let nextBook, !nextBook.hasSameLevels(as: book) { book = nextBook }
        if let nextPrice, nextPrice != livePrice { livePrice = nextPrice }
        if nextLive != liveYes { withAnimation(Motion.value) { liveYes = nextLive } }
        if nextBook != nil || nextPrice != nil { lastUpdate = Date() }
        if !touched.isEmpty { refitLines() }
        if needsMetadata { Task { await self.refreshMarketMetadata() } }
        if !trades.isEmpty { onTrades?(trades) }
    }

    private func refreshMarketMetadata() async {
        let id = selectedMarket.id
        guard let updated = try? await gamma.market(id: id),
              selectedMarket.id == id, updated.id == id else { return }
        selectedMarket = updated
    }
}

/// A trade as the market socket reported it.
struct StreamedTrade {
    let token: String
    let side: OrderSide?
    let size: Double
    let price: Double
}

/// One line on the odds chart.
struct OddsLine: Identifiable, Equatable {
    let id: String
    let marketId: String
    /// The outcome's name: "Chelsea", "Over", "Yes".
    let label: String
    /// Which of `Brand.series` draws it: 0 is the leader, in ink.
    let colorIndex: Int
    let points: [PricePoint]

    var current: Double? { points.last?.p }
}

/// One token's top of book and last trade, as the socket reports them.
private struct TokenQuote {
    var bid: Double?
    var ask: Double?
    var last: Double?

    var display: Double? {
        let mid: Double? = if let bid, let ask, bid > 0, ask > 0 { (bid + ask) / 2 } else { nil }
        let spread: Double? = if let bid, let ask { ask - bid } else { nil }
        return LivePrice.display(mid: mid, spread: spread, last: last)
    }
}

/// A chart line as fetched, before it is fitted to the range on screen.
private struct RawLine {
    let marketId: String
    let label: String
    /// The No side of a two-sided line, drawn from its Yes history.
    let invert: Bool
    /// Follows the side in view of the selected market (a plain Yes/No
    /// market looked at from either side).
    let tracksActive: Bool
    var raw: [PricePoint] = []

    var id: String { "\(marketId)-\(invert ? 1 : 0)" }
}
