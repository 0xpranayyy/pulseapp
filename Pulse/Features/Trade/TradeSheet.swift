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
    /// The exchange's own figures for what matched; nil when it didn't send
    /// them, so the receipt never presents the quote as a fill.
    let shares: Double?
    let dollars: Double?
    let receivedAt = Date()
    var amounts: ReceiptAmounts?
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
    private(set) var bookUnavailable = false
    private var heldPosition: Position?
    private var loadedAddress: String?
    /// This market's platform fee and Pulse's builder rates, read live.
    private(set) var fees: FeeSchedule = .none
    private(set) var validationIssues: [OrderValidator.Issue] = []
    private(set) var prepared: TradingService.PreparedOrder?
    /// What a market order would fill at, kept while it is blocked (too
    /// small, more than you hold), so the sheet still shows what you'd get
    /// instead of dashes. Display only: nothing is sent from it.
    private(set) var blockedEstimate: QuoteEngine.Quote?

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
        guard text.allSatisfy({ $0 == "." || $0 == "," || ($0 >= "0" && $0 <= "9") }),
              let value = Double(text.replacingOccurrences(of: ",", with: ".")),
              value.isFinite, value > 0 else { return 0 }
        return value
    }

    var amount: Double { inputValue(amountText) }
    var limitPrice: Double { inputValue(limitPriceText) / 100 }
    var limitShares: Double { inputValue(limitSharesText) }

    var sharePrecisionInvalid: Bool {
        guard mode == .limit || side == .sell else { return false }
        let text = mode == .limit ? limitSharesText : amountText
        guard let separator = text.firstIndex(where: { $0 == "." || $0 == "," }) else { return false }
        return text[separator...].count > 3
    }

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
        guard let prepared, validationIssues.isEmpty, canTrade, !isLoadingBook,
              !bookUnavailable, loadedAddress == session.address else { return false }
        if side == .buy, let availableBalance {
            return prepared.totalCost <= availableBalance + 1e-9
        }
        return true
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

    /// Suggested amounts: dollars for buys (a market buy needs $1 before
    /// fees; the share minimum applies only to orders resting on the book),
    /// and percentages of the shares held for sells.
    var presets: [Double] {
        side == .buy ? [5, 10, 25] : [25, 50, 75, 100]
    }

    /// Everything spendable, rounded down to the cent, for the Max chip.
    var maxSpend: String? {
        guard let balance = availableBalance, balance >= 1 else { return nil }
        let cents = (balance * 100).rounded(.down) / 100
        return cents == cents.rounded() ? String(cents.whole) : String(format: "%.2f", cents)
    }

    // MARK: Loading

    func load() async {
        guard phase == .editing, !isLoadingBook else { return }
        loadedAddress = session.address
        heldShares = nil
        heldPosition = nil
        prepared = nil
        isLoadingBook = true
        defer { isLoadingBook = false }

        // The market page has usually just read this book: show its quote
        // now. The button stays on "Checking order…" until the fresh book
        // below replaces it, so nothing is sent on old prices.
        if book.bids.isEmpty, book.asks.isEmpty,
           let recent = await clob.recentBook(tokenId: request.tokenId) {
            book = recent
            recalculate()
        }

        // All at once: the quote shouldn't wait on the region check.
        async let regionResult: () = session.refreshRegion()
        async let bookResult = try? clob.book(tokenId: request.tokenId)
        async let positionResult: () = loadHeldShares()
        async let feeResult = clob.feeSchedule(
            conditionId: request.market.conditionId,
            builderCode: trading.configuration.builderCode
        )

        let snapshot = await bookResult
        bookUnavailable = snapshot == nil
        book = snapshot ?? .empty
        await positionResult
        fees = await feeResult
        await regionResult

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
        guard phase == .editing, !isLoadingBook else { return }
        let snapshot = try? await clob.book(tokenId: request.tokenId)
        guard phase == .editing, !Task.isCancelled, !isLoadingBook else { return }
        guard let fresh = snapshot else {
            bookUnavailable = true
            book = .empty
            prepared = nil
            return
        }
        guard bookUnavailable || !fresh.hasSameLevels(as: book) else { return }
        bookUnavailable = false
        book = fresh
        recalculate()
    }

    private func loadHeldShares() async {
        holdingsUnavailable = false
        guard let address = loadedAddress else { return }
        // Same page cap as Portfolio. A failed or truncated lookup is
        // unknown, not evidence that the account holds zero shares.
        do {
            var cursor: String?
            var visited = Set<String>()
            for _ in 0..<5 {
                try Task.checkCancellation()
                let page = try await data.positions(user: address, status: .open, limit: 100, cursor: cursor)
                guard address == session.address else { return }
                if let position = page.items.first(where: { $0.tokenId == request.tokenId }) {
                    heldPosition = position
                    heldShares = position.currentSize
                    return
                }
                guard page.hasMore else {
                    heldShares = 0
                    return
                }
                guard let next = page.nextCursor, !next.isEmpty, visited.insert(next).inserted else {
                    holdingsUnavailable = true
                    return
                }
                cursor = next
            }
            holdingsUnavailable = true
        } catch is CancellationError {
            return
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
        blockedEstimate = nil
        validationIssues = []

        guard !sharePrecisionInvalid, !bookUnavailable, side == .buy || heldShares != nil else { return }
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
            if side == .buy, let availableBalance, order.totalCost > availableBalance + 1e-9 {
                validationIssues = [.insufficientBalance(required: order.totalCost, available: availableBalance)]
                return
            }
            prepared = order
        } catch let error as TradingService.TradingError {
            if case .validation(let issues) = error {
                validationIssues = issues
                if mode == .market, amount > 0, !book.bids.isEmpty || !book.asks.isEmpty {
                    let quote = side == .buy
                        ? QuoteEngine.buy(budget: amount, book: book)
                        : QuoteEngine.sell(shares: amount, book: book)
                    if quote.shares > 0 { blockedEstimate = quote }
                }
            }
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
        recalculate()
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
            let midpoint = book.bestBid != nil && book.bestAsk != nil ? book.midpoint : nil
            let response = try await trading.submit(prepared)
            let amounts: ReceiptAmounts?
            if let made = response.makingAmount, let taken = response.takingAmount {
                amounts = ReceiptAmounts(side: prepared.side, shares: prepared.side == .buy ? taken : made,
                                         dollars: prepared.side == .buy ? made : taken, midpoint: midpoint,
                                         schedule: fees, prior: heldPosition)
            } else {
                amounts = nil
            }
            phase = .succeeded(TradeResult(
                orderId: response.orderId,
                fill: response.fill(
                    isMarketOrder: prepared.isMarketOrder, side: prepared.side,
                    requestedAmount: prepared.requestedFillAmount
                ),
                side: prepared.side, price: prepared.price,
                shares: prepared.side == .buy ? response.takingAmount : response.makingAmount,
                dollars: prepared.side == .buy ? response.makingAmount : response.takingAmount,
                amounts: amounts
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
                phase = .failed("You don’t hold enough shares for this sell. Lower the amount and try again.")
            } else {
                phase = .failed(rejection.message)
            }
        default:
            phase = .failed(rejection.message)
        }
    }

    #if DEBUG
    /// Shows a result from a sample 40-share order, for
    /// the screenshot workflow (`result-bought` and so on). Debug only.
    func showScreenshotResult(_ name: String) {
        let price = name == "sold" ? 0.70 : 0.35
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
            phase = .failed("Not enough cash for this order. Add money and try again.")
        } else {
            phase = .succeeded(TradeResult(orderId: "0xscreenshot", fill: fill, side: side,
                                           price: price, shares: name == "partial" ? 12 : 10 / price,
                                           dollars: name == "partial" ? 4.20 : 10,
                                           amounts: ReceiptAmounts(side: side, shares: name == "partial" ? 12 : 10 / price,
                                                                   dollars: name == "partial" ? 4.20 : 10,
                                                                   midpoint: 0.40, schedule: .none, prior: nil)))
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
