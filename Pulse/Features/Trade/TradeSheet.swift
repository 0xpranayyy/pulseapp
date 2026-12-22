import SwiftUI
import Observation
import PulseCore

/// What the user tapped to open the trade sheet.
struct TradeRequest: Identifiable, Hashable {
    let event: Event
    let market: Market
    let tokenId: String
    let outcomeLabel: String
    let isYes: Bool
    var side: OrderSide = .buy

    var id: String { "\(market.id)-\(tokenId)-\(side.rawValue)" }
}

/// What an accepted order did, as the result screen tells it.
struct TradeResult: Equatable {
    let orderId: String?
    let fill: OrderFill
    let side: OrderSide
    let price: Double
    let shares: Double?
    let dollars: Double?
}

@MainActor
@Observable
final class TradeViewModel {
    enum Mode: String, CaseIterable, Identifiable {
        case market = "Market"
        case limit = "Limit"
        var id: String { rawValue }
    }

    enum Phase: Equatable {
        case editing
        case confirming
        case submitting
        case succeeded(TradeResult)
        case failed(String)
        case uncertain
    }

    private(set) var phase: Phase = .editing
    /// Reflect the user's review preference for this order.
    private(set) var isReviewing = false
    private(set) var book: OrderBook = .empty
    private(set) var isLoadingBook = false
    private(set) var holdingsUnavailable = false
    private(set) var heldShares: Double?
    /// This market's platform fee and Pulse's builder rates, read live.
    private(set) var fees: FeeSchedule = .none
    private(set) var validationIssues: [OrderValidator.Issue] = []
    private(set) var prepared: TradingService.PreparedOrder?

    var mode: Mode = .market
    var side: OrderSide
    /// USDC to spend (buy) or shares to sell (sell), as typed.
    var amountText: String = ""
    /// Limit price in cents, as typed.
    var limitPriceText: String = ""
    var limitSharesText: String = ""

    let request: TradeRequest
    private let clob: ClobService
    private let data: DataService
    private let trading: TradingService
    private let session: SessionStore
    private let settings: SettingsStore

    init(
        request: TradeRequest,
        clob: ClobService,
        data: DataService,
        trading: TradingService,
        session: SessionStore,
        settings: SettingsStore
    ) {
        self.request = request
        self.side = request.side
        self.clob = clob
        self.data = data
        self.trading = trading
        self.session = session
        self.settings = settings
    }

    // MARK: Derived

    private func inputValue(_ text: String) -> Double {
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")),
              value.isFinite, value > 0 else { return 0 }
        return value
    }

    var amount: Double { inputValue(amountText) }
    var limitPrice: Double { inputValue(limitPriceText) / 100 }
    var limitShares: Double { inputValue(limitSharesText) }

    var minimumShares: Double? { book.minimumOrderSize ?? request.market.minimumOrderSize }
    var availableBalance: Double? { session.availableBalance }
    var canTrade: Bool { session.canTrade }

    /// Live quote against current book depth.
    var quote: QuoteEngine.Quote? {
        guard mode == .market, amount > 0 else { return nil }
        return side == .buy
            ? QuoteEngine.buy(budget: amount, book: book)
            : QuoteEngine.sell(shares: amount, book: book)
    }

    var isReady: Bool {
        !isLoadingBook && prepared != nil && validationIssues.isEmpty && canTrade
    }

    var blockingIssue: OrderValidator.Issue? {
        guard canTrade, !isLoadingBook else { return nil }
        switch mode {
        case .market:
            guard !amountText.isEmpty else { return nil }
        case .limit:
            guard !limitSharesText.isEmpty else { return nil }
        }
        return validationIssues.first
    }

    /// The least a market buy can spend here. Polymarket's minimum is in
    /// shares (`min_order_size`, usually 5), so in dollars it depends on the
    /// price: 5 shares at 97¢ is $4.85, at 12¢ it is 60¢. Walks the asks the
    /// way the order would fill, rounds up to the cent and adds one cent so
    /// rounding at signing still clears the minimum.
    var minimumSpend: Double? {
        guard side == .buy, let minimum = minimumShares, minimum > 0, !book.asks.isEmpty else { return nil }
        var need = minimum
        var cost = 0.0
        for level in book.asks {
            let take = min(need, level.size)
            cost += take * level.price
            need -= take
            if need <= 1e-9 { break }
        }
        if need > 1e-9, let last = book.asks.last { cost += need * last.price }
        return (cost * 100).rounded(.up) / 100 + 0.01
    }

    /// Suggested amounts. Buys start at the market's own minimum in whole
    /// dollars (a 97¢ outcome starts at $5, a 12¢ one at $1), so every chip
    /// is an amount Polymarket accepts.
    var presets: [Double] {
        guard side == .buy else { return [25, 50, 75, 100] }
        let floor = max(1, (minimumSpend ?? 1).rounded(.up))
        let ladder: [Double] = [1, 2, 5, 10, 25, 50, 100, 250]
        var chips = ladder.filter { $0 > floor }
        chips.insert(floor, at: 0)
        return Array(chips.prefix(4))
    }

    // MARK: Loading

    func load() async {
        guard !isLoadingBook, phase == .editing else { return }
        isLoadingBook = true
        defer { isLoadingBook = false }

        async let bookResult = try? clob.book(tokenId: request.tokenId)
        async let positionResult: () = loadHeldShares()
        async let feeResult = clob.feeSchedule(
            conditionId: request.market.conditionId,
            builderCode: trading.configuration.builderCode
        )

        book = await bookResult ?? .empty
        await positionResult
        fees = await feeResult

        // Seed the limit price at the current market, so the field opens on a
        // plausible value rather than empty.
        if limitPriceText.isEmpty, let mid = book.midpoint,
           let cents = OrderValidator.suggestedLimitCents(midpoint: mid, tick: book.tickSize ?? request.market.tickSize) {
            limitPriceText = cents
        }
        recalculate()
    }

    /// Re-reads the book while the order is being set up, so the quote,
    /// payout and price impact track the market rather than the moment the
    /// sheet opened. Only while editing: the review screen keeps the exact
    /// numbers that were reviewed.
    func refreshBook() async {
        guard !isLoadingBook, phase == .editing, let fresh = try? await clob.book(tokenId: request.tokenId),
              phase == .editing, !fresh.hasSameLevels(as: book) else { return }
        book = fresh
        recalculate()
    }

    private func loadHeldShares() async {
        holdingsUnavailable = false
        heldShares = nil
        guard let address = session.address else { return }
        do {
            var cursor: String?
            var visited = Set<String>()
            while true {
                try Task.checkCancellation()
                let page = try await data.positions(user: address, status: .open, limit: 100, cursor: cursor)
                if let position = page.items.first(where: { $0.tokenId == request.tokenId }) {
                    heldShares = position.currentSize
                    return
                }
                guard page.hasMore else { return }
                guard let next = page.nextCursor, !next.isEmpty, visited.insert(next).inserted else {
                    holdingsUnavailable = true
                    return
                }
                cursor = next
            }
        } catch {
            holdingsUnavailable = true
        }
    }

    // MARK: Validation

    /// Re-prepares the order whenever an input changes. Keeping preparation
    /// and display in one place means the confirmation screen can only ever
    /// show numbers that came from a validated order.
    func recalculate() {
        guard phase == .editing else { return }
        prepared = nil
        validationIssues = []

        guard canTrade else {
            validationIssues = [.notAuthenticated]
            return
        }

        do {
            let order: TradingService.PreparedOrder
            switch mode {
            case .market:
                guard amount > 0 else { return }
                order = try trading.prepareMarketOrder(
                    market: request.market,
                    tokenId: request.tokenId,
                    outcomeLabel: request.outcomeLabel,
                    side: side,
                    amount: amount,
                    book: book,
                    availableBalance: availableBalance,
                    heldShares: heldShares,
                    slippageLimit: settings.slippageLimit,
                    isAuthenticated: canTrade,
                    fees: fees
                )
            case .limit:
                guard limitPrice > 0, limitShares > 0 else { return }
                order = try trading.prepareLimitOrder(
                    market: request.market,
                    tokenId: request.tokenId,
                    outcomeLabel: request.outcomeLabel,
                    side: side,
                    price: limitPrice,
                    shares: limitShares,
                    book: book,
                    availableBalance: availableBalance,
                    heldShares: heldShares,
                    isAuthenticated: canTrade,
                    fees: fees
                )
            }
            prepared = order
        } catch let error as TradingService.TradingError {
            if case .validation(let issues) = error { validationIssues = issues }
        } catch {
            validationIssues = []
        }
    }

    // MARK: Submission

    func requestConfirmation() {
        guard phase == .editing, isReady else { return }
        isReviewing = settings.confirmBeforeTrading
        phase = .confirming
        if !isReviewing { submit() }
    }

    func cancelConfirmation() {
        guard phase == .confirming else { return }
        isReviewing = false
        phase = .editing
    }

    /// Submit the frozen quote once, even if the button receives multiple taps.
    func submit() {
        #if DEBUG
        guard ScreenshotRoute.result == nil else { return }
        #endif
        // Claim this confirmation before yielding, even with review turned off.
        guard phase == .confirming, isReady, let prepared else { return }
        phase = .submitting
        Task { await send(prepared, mayRepair: true) }
    }

    private func send(_ prepared: TradingService.PreparedOrder, mayRepair: Bool) async {
        do {
            let response = try await trading.submit(prepared)
            phase = .succeeded(TradeResult(
                orderId: response.orderId,
                fill: response.fill(
                    isMarketOrder: prepared.isMarketOrder, side: prepared.side,
                    requestedAmount: prepared.requestedFillAmount
                ),
                side: prepared.side, price: prepared.price,
                shares: prepared.side == .buy ? response.takingAmount : response.makingAmount,
                dollars: prepared.side == .buy ? response.makingAmount : response.takingAmount
            ))
            await session.refreshBalances()
        } catch let error as TradingService.TradingError {
            phase = .failed(error.userMessage)
        } catch let error as APIError {
            switch error {
            case .http(let status, _) where (400..<500).contains(status) && status != 408:
                await reject(OrderRejection(reason: error.rawReason), prepared: prepared, mayRepair: mayRepair)
            case .server:
                await reject(OrderRejection(reason: error.rawReason), prepared: prepared, mayRepair: mayRepair)
            case .unauthorized, .rateLimited, .invalidURL:
                phase = .failed(error.userMessage)
            default:
                phase = .uncertain
            }
        } catch {
            phase = .uncertain
        }
    }

    /// Shows why the exchange said no. A missing approval or a stale
    /// balance on the exchange's side is fixed first (approvals granted,
    /// the exchange's copy refreshed) and the same order sent once more;
    /// nothing is sent twice unless the first was turned down.
    private func reject(_ rejection: OrderRejection, prepared: TradingService.PreparedOrder, mayRepair: Bool) async {
        if rejection.isRepairable, mayRepair {
            switch await session.repairTrading() {
            case .refreshed, .approved:
                await send(prepared, mayRepair: false)
                return
            case .failed(let reason):
                phase = .failed(reason)
                return
            }
        }
        switch rejection {
        case .insufficientFunds, .balanceOrAllowance:
            if prepared.side == .buy, let balance = session.availableBalance {
                phase = .failed("This order needs \(Format.currency(prepared.notional)) and the account has \(Format.currency(balance)). Add funds or lower the amount.")
            } else if prepared.side == .sell {
                phase = .failed("You don't hold enough shares for this sell. Lower the amount and try again.")
            } else {
                phase = .failed(rejection.message)
            }
        default:
            phase = .failed(rejection.message)
        }
    }

    #if DEBUG
    /// Shows a result from a made-up $10 order at the current price, for
    /// the screenshot workflow (`result-bought` and so on). Debug only.
    func showScreenshotResult(_ name: String) {
        let price = 0.35
        let side: OrderSide = (name == "sold" || name == "selling") ? .sell : .buy
        self.side = side
        if ["review", "placed", "partial", "failed"].contains(name) {
            prepared = TradingService.PreparedOrder(
                market: request.market, tokenId: request.tokenId, outcomeLabel: request.outcomeLabel,
                side: side, orderType: .gtc, price: price, shares: 20, notional: 7,
                fees: .none, quote: nil, isMarketOrder: false
            )
            if name == "review" { phase = .confirming; return }
        }
        let fill: OrderFill = switch name {
        case "placed": .resting
        case "partial": .partial
        case "delayed": .delayed
        case "unfilled": .unmatched
        default: .filled
        }
        if name == "processing" || name == "selling" { phase = .submitting; return }
        if name == "uncertain" { phase = .uncertain; return }
        if name == "failed" {
            phase = .failed("Not enough pUSD for this order. Add funds and try again.")
        } else {
            phase = .succeeded(TradeResult(orderId: "0xscreenshot", fill: fill, side: side,
                                           price: price, shares: name == "partial" ? 12 : 10 / price,
                                           dollars: name == "partial" ? 4.20 : 10))
        }
    }
    #endif

    func reset() {
        isReviewing = false
        phase = .editing
        recalculate()
        Task { await refreshBook() }
    }
}
