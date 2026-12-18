import Foundation
import Observation
import PulseCore

@MainActor
@Observable
final class MarketDetailViewModel {
    private(set) var event: Event
    private(set) var selectedMarket: Market

    /// Live book for the currently selected outcome token.
    private(set) var book: OrderBook = .empty
    /// The history as fetched, for the range requested.
    private var rawHistory: [PricePoint] = []

    /// The chart's series: the range on screen, opened by the last earlier
    /// price and ending at the current one, so the line follows the live
    /// price between fetches.
    var history: [PricePoint] {
        PriceSeries.fitted(rawHistory, span: interval.span, now: Date(), current: displayedProbability)
    }
    private(set) var holders: [Holder] = []
    private(set) var recentTrades: [MarketTrade] = []
    /// Other live events sharing a tag with this one.
    private(set) var relatedEvents: [Event] = []

    private(set) var isLoadingHistory = false
    private(set) var isLoadingBook = false
    private(set) var socketState: SocketState = .idle
    private(set) var errorMessage: String?

    /// Last price seen on the stream, which leads the REST snapshot.
    private(set) var livePrice: Double?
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
        socket: MarketSocket
    ) {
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

    var canTrade: Bool { selectedMarket.isTradable && activeTokenId != nil }

    // MARK: Loading

    func load() async {
        // Stream as soon as the book is in, rather than after every section
        // (holders, related markets) has loaded: the price goes live in a
        // fraction of the time.
        async let historyLoad: () = loadHistory()
        async let holdersLoad: () = loadHolders()
        async let tradesLoad: () = loadTrades()
        async let relatedLoad: () = loadRelated()
        await loadBook()
        await startStreaming()
        _ = await (historyLoad, holdersLoad, tradesLoad, relatedLoad)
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
        selectedMarket = market
        livePrice = nil
        rawHistory = []
        book = .empty
        await loadBookAndHistory()
    }

    private func loadBook() async {
        guard let tokenId = activeTokenId else { return }
        isLoadingBook = true
        defer { isLoadingBook = false }
        do {
            book = try await clob.book(tokenId: tokenId)
            lastUpdate = Date()
            errorMessage = nil
        } catch let error as APIError where error == .cancelled {
            return
        } catch let error as APIError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = "Couldn't load the order book."
        }
    }

    private func loadHistory() async {
        guard let tokenId = activeTokenId else { return }
        isLoadingHistory = true
        defer { isLoadingHistory = false }
        rawHistory = (try? await data.priceHistory(tokenId: tokenId, interval: interval)) ?? []
    }

    private func loadHolders() async {
        guard let conditionId = selectedMarket.conditionId else { return }
        let groups = (try? await data.holders(conditionId: conditionId, limit: 10)) ?? []
        // Holders for the outcome currently in view.
        let index = isViewingYes ? 0 : 1
        holders = groups
            .flatMap(\.holders)
            .filter { ($0.outcomeIndex ?? 0) == index }
            .sorted { $0.amount > $1.amount }
            .prefix(8)
            .map { $0 }
    }

    private func loadTrades() async {
        guard let conditionId = selectedMarket.conditionId else { return }
        let page = try? await data.trades(conditionId: conditionId, limit: 15)
        recentTrades = page?.items ?? []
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
        await socket.subscribe(to: [tokenId])
    }

    func stopStreaming() async {
        await socket.stop()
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
        var nextPrice: Double?
        var needsMetadata = false

        for event in events where event.assetId == tokenId {
            switch event {
            case .book(_, let newBook):
                nextBook = newBook
                if let mid = newBook.midpoint { nextPrice = mid }
            case .priceChange(_, _, let bid, let ask):
                if let bid, let ask, bid > 0, ask > 0 {
                    nextPrice = (bid + ask) / 2
                }
            case .bestBidAsk(_, let bid, let ask, _):
                if let bid, let ask, bid > 0, ask > 0 {
                    nextPrice = (bid + ask) / 2
                }
            case .lastTradePrice(_, let price, _, _):
                nextPrice = price
            case .tickSizeChange:
                // The tick size changed under us; the cached market's value is
                // now wrong and every later order would be rejected, so refetch.
                needsMetadata = true
            }
        }
        if let nextBook, nextBook != book { book = nextBook }
        if let nextPrice, nextPrice != livePrice { livePrice = nextPrice }
        if nextBook != nil || nextPrice != nil { lastUpdate = Date() }
        if needsMetadata { Task { await self.refreshMarketMetadata() } }
    }

    private func refreshMarketMetadata() async {
        guard let updated = try? await gamma.market(id: selectedMarket.id) else { return }
        selectedMarket = updated
    }
}
