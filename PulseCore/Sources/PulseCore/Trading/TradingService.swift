import Foundation

/// Builds, signs and submits orders.
///
/// This is the only place an order is constructed, so every order the app
/// sends necessarily goes through validation, the documented rounding rules,
/// EIP-712 signing and builder attribution. There is no path that fabricates
/// a fill: `submit` either returns the exchange's acceptance or throws.
public actor TradingService {
    private let clob: ClobService
    /// `nonisolated` so the synchronous preparation path in the UI layer reads
    /// the same builder configuration the async submission path uses.
    public nonisolated let configuration: PulseConfiguration
    private let signerProvider: @Sendable () async throws -> (signer: EthereumSigner, account: TradingAccount)

    public init(
        clob: ClobService,
        configuration: PulseConfiguration = .default,
        signerProvider: @escaping @Sendable () async throws -> (signer: EthereumSigner, account: TradingAccount)
    ) {
        self.clob = clob
        self.configuration = configuration
        self.signerProvider = signerProvider
    }

    public enum TradingError: Error, Sendable {
        case validation([OrderValidator.Issue])
        case notAuthenticated
        case missingTokenId
        /// The order would carry no builder code. Every Pulse order is
        /// attributed, so an unattributed one is never sent.
        case missingBuilderCode
        /// Face ID, or the key's own prompt, was turned down.
        case cancelled
        /// Something failed on the phone before the order left it, so it
        /// certainly wasn't placed.
        case notSent(String)

        public var userMessage: String {
            switch self {
            case .validation(let issues):
                issues.first?.message ?? "This order isn’t valid."
            case .notAuthenticated:
                "Connect a wallet to trade."
            case .missingTokenId:
                "This market has no tradable outcome."
            case .missingBuilderCode:
                "Pulse couldn’t attach its builder code, so the order wasn’t sent. Nothing was traded."
            case .cancelled:
                "Order cancelled. Nothing was traded."
            case .notSent(let reason):
                reason
            }
        }
    }

    /// A fully described, validated order awaiting the user's confirmation.
    /// The trade sheet shows exactly these numbers and then submits this
    /// object unchanged, so what is confirmed is what is signed.
    public struct PreparedOrder: Sendable {
        public let market: Market
        public let tokenId: String
        public let outcomeLabel: String
        public let side: OrderSide
        public let orderType: OrderType
        public let price: Double
        public let shares: Double
        public let notional: Double
        public let fees: FeeEstimator.Estimate
        public let quote: QuoteEngine.Quote?
        public let isMarketOrder: Bool
        let tickSize: Double

        /// Compare actual fills with rounded signed quantities, excluding fees.
        public var requestedFillAmount: Double? {
            guard let amounts = try? signingAmounts() else { return nil }
            return isMarketOrder && side == .buy ? amounts.usdcAmount : amounts.size
        }

        func signingAmounts() throws -> OrderAmounts.Amounts {
            if isMarketOrder && side == .buy {
                return try OrderAmounts.marketBuy(budget: notional, price: price, tickSize: tickSize)
            }
            return try OrderAmounts.make(side: side, price: price, size: shares, tickSize: tickSize)
        }

        /// Total cash leaving the account on a buy, including estimated fees.
        public var totalCost: Double {
            side == .buy ? notional + fees.total : notional
        }

        /// Cash received on a sell, net of estimated fees.
        public var netProceeds: Double {
            side == .sell ? notional - fees.total : 0
        }

        public var payoutIfWon: Double { shares }

        /// Swift only synthesises an *internal* memberwise initialiser, even
        /// when every stored property is public, so the app module could not
        /// construct this without an explicit public one.
        public init(
            market: Market,
            tokenId: String,
            outcomeLabel: String,
            side: OrderSide,
            orderType: OrderType,
            price: Double,
            shares: Double,
            notional: Double,
            fees: FeeEstimator.Estimate,
            quote: QuoteEngine.Quote?,
            isMarketOrder: Bool,
            tickSize: Double? = nil
        ) {
            self.market = market
            self.tokenId = tokenId
            self.outcomeLabel = outcomeLabel
            self.side = side
            self.orderType = orderType
            self.price = price
            self.shares = shares
            self.notional = notional
            self.fees = fees
            self.quote = quote
            self.isMarketOrder = isMarketOrder
            self.tickSize = tickSize ?? market.tickSize
        }
    }

    // MARK: Preparation

    /// Prepares a **market** order against live book depth.
    ///
    /// `nonisolated` because it is pure computation over its arguments: the UI
    /// re-runs it on every keystroke and must not hop actors to show a quote.
    /// - Parameters:
    ///   - amount: for a buy, the **all-in** dollars to spend — fees come out
    ///     of it, so a full-balance buy fits the balance; for a sell, shares.
    ///   - fees: the market's platform fee and Pulse's builder rates.
    public nonisolated func prepareMarketOrder(
        market: Market,
        tokenId: String,
        outcomeLabel: String,
        side: OrderSide,
        amount: Double,
        book: OrderBook,
        availableBalance: Double?,
        heldShares: Double?,
        slippageLimit: Double?,
        isAuthenticated: Bool,
        fees schedule: FeeSchedule = .none
    ) throws -> PreparedOrder {
        guard amount.isFinite, amount > 0 else { throw TradingError.validation([.amountNotPositive]) }
        let tick = book.tickSize ?? market.tickSize
        var buyBudget = amount
        var quote = side == .buy
            ? QuoteEngine.buy(budget: amount, book: book)
            : QuoteEngine.sell(shares: amount, book: book)
        if side == .buy, quote.averagePrice > 0 {
            // Spend less up front so trade plus fees equals what was typed.
            let budget = FeeEstimator.adjustBuyAmountForFees(
                amount: amount, price: quote.averagePrice, maxSpend: amount, schedule: schedule
            )
            buyBudget = OrderAmounts.spendableDollars(budget)
            guard buyBudget > 0 else { throw TradingError.validation([.precisionTooLow]) }
            quote = QuoteEngine.buy(budget: buyBudget, book: book)
        }

        let context = OrderValidator.Context(
            market: market,
            side: side,
            book: book,
            isAuthenticated: isAuthenticated,
            availableBalance: availableBalance,
            heldShares: heldShares,
            slippageLimit: slippageLimit
        )

        let issues = OrderValidator.validateMarketOrder(
            amount: amount, context: context, quote: quote
        )
        guard issues.isEmpty else { throw TradingError.validation(issues) }

        // Summing fills across levels can leave a budget one floating-point unit below a cent.
        let notional = side == .buy ? buyBudget : quote.notional
        let fees = FeeEstimator.estimate(
            notional: notional,
            price: quote.averagePrice,
            schedule: schedule,
            isTaker: true
        )

        let price = OrderValidator.snapToTick(price: quote.worstPrice, tick: tick)
        if side == .buy {
            do {
                _ = try OrderAmounts.marketBuy(budget: notional, price: price, tickSize: tick)
            } catch let issue as OrderValidator.Issue {
                throw TradingError.validation([issue])
            }
        }
        return PreparedOrder(
            market: market,
            tokenId: tokenId,
            outcomeLabel: outcomeLabel,
            side: side,
            // Fill-and-kill: take what the book offers now, cancel the rest,
            // rather than silently resting an unfilled remainder.
            orderType: .fak,
            // Sign at the worst price touched so the order remains marketable
            // if the book ticks against us between quote and submission.
            price: price,
            shares: quote.shares,
            notional: notional,
            fees: fees,
            quote: quote,
            isMarketOrder: true, tickSize: tick
        )
    }

    /// Prepares a **limit** order that rests on the book. Pure computation;
    /// see `prepareMarketOrder`.
    public nonisolated func prepareLimitOrder(
        market: Market,
        tokenId: String,
        outcomeLabel: String,
        side: OrderSide,
        price: Double,
        shares: Double,
        book: OrderBook,
        availableBalance: Double?,
        heldShares: Double?,
        isAuthenticated: Bool,
        fees schedule: FeeSchedule = .none
    ) throws -> PreparedOrder {
        let tick = book.tickSize ?? market.tickSize
        let snapped = OrderValidator.snapToTick(price: price, tick: tick)

        let context = OrderValidator.Context(
            market: market,
            side: side,
            book: book,
            isAuthenticated: isAuthenticated,
            availableBalance: availableBalance,
            heldShares: heldShares
        )

        let issues = OrderValidator.validateLimitOrder(
            price: snapped, shares: shares, context: context
        )
        guard issues.isEmpty else { throw TradingError.validation(issues) }

        let notional = snapped * shares
        // An order that rests on the book pays maker fees. One priced to meet
        // what's already there fills at once and pays as a taker; how much of
        // it does isn't known, so the estimate is for all of it.
        let meetsTheBook = switch side {
        case .buy: book.bestAsk.map { snapped >= $0 - 1e-9 } ?? false
        case .sell: book.bestBid.map { snapped <= $0 + 1e-9 } ?? false
        }
        let fees = FeeEstimator.estimate(
            notional: notional,
            price: snapped,
            schedule: schedule,
            isTaker: meetsTheBook
        )

        return PreparedOrder(
            market: market,
            tokenId: tokenId,
            outcomeLabel: outcomeLabel,
            side: side,
            orderType: .gtc,
            price: snapped,
            shares: shares,
            notional: notional,
            fees: fees,
            quote: nil,
            isMarketOrder: false, tickSize: tick
        )
    }

    // MARK: Submission

    /// Signs and submits a prepared order. Throws on any rejection — there is
    /// no success path that is not an exchange acknowledgement.
    @discardableResult
    public func submit(_ prepared: PreparedOrder) async throws -> OrderPlacementResponse {
        // Checked before the signer is even asked for: no unattributed
        // order is ever signed.
        guard configuration.attributesOrders else { throw TradingError.missingBuilderCode }
        let (signer, account) = try await Self.beforeSending { try await signerProvider() }
        let amounts = try await Self.beforeSending { try prepared.signingAmounts() }

        let order = PolymarketOrder(
            // A fresh salt per order; kept inside JavaScript's safe integer
            // range because the body serialises it as a JSON number.
            salt: UInt64.random(in: 1...9_007_199_254_740_990),
            maker: account.maker,
            signer: account.orderSigner,
            tokenId: prepared.tokenId,
            makerAmount: amounts.makerAmount,
            takerAmount: amounts.takerAmount,
            side: prepared.side,
            signatureType: account.type,
            timestamp: String(Int(Date().timeIntervalSince1970 * 1000)),
            builder: configuration.builderField
        )

        let domain = ExchangeDomain.select(
            isProtocolV2: prepared.market.isProtocolV2,
            negRisk: prepared.market.negRisk ?? false
        )
        // The exchange keeps its own copy of the wallet's pUSD balance and
        // allowances, refreshed on request. A deposit or approval since the
        // last refresh is invisible to it until then, and the order would
        // be turned down as "not enough balance / allowance". Refresh first,
        // briefly: if it's slow, the order goes anyway, and a stale copy is
        // put right after the refusal (`OrderRejection.isRepairable`).
        if prepared.side == .buy {
            try? await clob.updateBalanceAllowance(signatureType: account.type, patience: 5)
        }
        // Before a sell, make sure the exchange has seen the outcome
        // allowance for this position system (CTF or V2).
        if prepared.side == .sell {
            try? await clob.updateConditionalAllowance(
                tokenId: prepared.tokenId,
                isProtocolV2: prepared.market.isProtocolV2,
                signatureType: account.type,
                patience: 5
            )
        }
        let signature = try await Self.beforeSending { try await account.sign(order, exchange: domain, with: signer) }

        return try await clob.submit(
            order: order,
            signature: signature,
            orderType: prepared.orderType
        )
    }

    /// Runs a step that comes before the order leaves the phone. Whatever goes
    /// wrong in it, nothing was placed, and the error says so: anything thrown
    /// after this point may have reached the exchange.
    private static func beforeSending<T: Sendable>(_ step: @Sendable () async throws -> T) async throws -> T {
        do {
            return try await step()
        } catch let error as TradingError {
            throw error
        } catch let issue as OrderValidator.Issue {
            throw TradingError.validation([issue])
        } catch SignerError.cancelled {
            throw TradingError.cancelled
        } catch SignerError.blocked(let reason) {
            throw TradingError.notSent(reason)
        } catch {
            throw TradingError.notSent("Your order couldn’t be signed on this iPhone, so it wasn’t sent. Try again.")
        }
    }
}
