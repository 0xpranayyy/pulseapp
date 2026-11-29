import Foundation

/// Walks an order book to price a prospective trade.
///
/// Every number the trade sheet shows — shares received, average fill price,
/// worst price touched, slippage, payout — comes from here, computed against
/// the live book rather than the last trade price. That matters on thin
/// Polymarket books, where a $500 market buy can move several cents.
public enum QuoteEngine {

    public struct Quote: Sendable, Hashable {
        /// Shares the order would acquire (BUY) or sell (SELL).
        public let shares: Double
        /// USDC spent (BUY) or received (SELL), before fees.
        public let notional: Double
        /// Size-weighted average fill price.
        public let averagePrice: Double
        /// The deepest price level the order touches.
        public let worstPrice: Double
        /// Difference between the average fill and the best available price,
        /// as a fraction of the best price. `nil` when the book is empty.
        public let slippage: Double?
        /// True when the book could not fully absorb the request.
        public let isPartial: Bool
        /// How much of the request could be filled, 0...1.
        public let filledFraction: Double

        /// What the position pays out if the outcome resolves true.
        /// Every winning share settles at exactly $1.
        public var payoutIfWon: Double { shares }

        /// Profit if the outcome resolves true (BUY side).
        public var profitIfWon: Double { shares - notional }

        /// Return on the stake if the outcome resolves true.
        public var returnIfWon: Double? {
            guard notional > 0 else { return nil }
            return (shares - notional) / notional
        }

        public static let zero = Quote(
            shares: 0, notional: 0, averagePrice: 0, worstPrice: 0,
            slippage: nil, isPartial: false, filledFraction: 0
        )
    }

    /// Prices a BUY of `budget` USDC against the ask side.
    ///
    /// - Parameter maxPrice: optional limit; levels above it are not consumed.
    public static func buy(
        budget: Double,
        book: OrderBook,
        maxPrice: Double? = nil
    ) -> Quote {
        guard budget > 0, !book.asks.isEmpty else { return .zero }

        let best = book.asks[0].price
        var remaining = budget
        var shares = 0.0
        var spent = 0.0
        var worst = best

        for level in book.asks {
            if let maxPrice, level.price > maxPrice { break }
            guard remaining > 0, level.price > 0 else { break }

            let levelCost = level.price * level.size
            if levelCost <= remaining {
                shares += level.size
                spent += levelCost
                remaining -= levelCost
            } else {
                let partialShares = remaining / level.price
                shares += partialShares
                spent += remaining
                remaining = 0
            }
            worst = level.price
            if remaining <= 0 { break }
        }

        guard shares > 0 else { return .zero }
        let average = spent / shares
        return Quote(
            shares: shares,
            notional: spent,
            averagePrice: average,
            worstPrice: worst,
            slippage: best > 0 ? (average - best) / best : nil,
            isPartial: remaining > 1e-9,
            filledFraction: budget > 0 ? min(1, spent / budget) : 0
        )
    }

    /// Prices a SELL of `shares` against the bid side.
    ///
    /// - Parameter minPrice: optional floor; levels below it are not consumed.
    public static func sell(
        shares requested: Double,
        book: OrderBook,
        minPrice: Double? = nil
    ) -> Quote {
        guard requested > 0, !book.bids.isEmpty else { return .zero }

        let best = book.bids[0].price
        var remaining = requested
        var sold = 0.0
        var proceeds = 0.0
        var worst = best

        for level in book.bids {
            if let minPrice, level.price < minPrice { break }
            guard remaining > 0 else { break }

            let take = min(level.size, remaining)
            sold += take
            proceeds += take * level.price
            remaining -= take
            worst = level.price
            if remaining <= 0 { break }
        }

        guard sold > 0 else { return .zero }
        let average = proceeds / sold
        return Quote(
            shares: sold,
            notional: proceeds,
            averagePrice: average,
            worstPrice: worst,
            // Selling into lower bids is adverse, so invert the sign.
            slippage: best > 0 ? (best - average) / best : nil,
            isPartial: remaining > 1e-9,
            filledFraction: min(1, sold / requested)
        )
    }

    /// Prices a BUY expressed in shares rather than dollars.
    public static func buyShares(
        _ requested: Double,
        book: OrderBook,
        maxPrice: Double? = nil
    ) -> Quote {
        guard requested > 0, !book.asks.isEmpty else { return .zero }

        let best = book.asks[0].price
        var remaining = requested
        var bought = 0.0
        var spent = 0.0
        var worst = best

        for level in book.asks {
            if let maxPrice, level.price > maxPrice { break }
            guard remaining > 0 else { break }
            let take = min(level.size, remaining)
            bought += take
            spent += take * level.price
            remaining -= take
            worst = level.price
            if remaining <= 0 { break }
        }

        guard bought > 0 else { return .zero }
        let average = spent / bought
        return Quote(
            shares: bought,
            notional: spent,
            averagePrice: average,
            worstPrice: worst,
            slippage: best > 0 ? (average - best) / best : nil,
            isPartial: remaining > 1e-9,
            filledFraction: min(1, bought / requested)
        )
    }
}

// MARK: - Fees

/// What a market and the builder charge, as Polymarket reports them.
///
/// - The **platform fee** is per market (`GET /clob-markets/{conditionId}`,
///   field `fd: {r, e}`), charged to takers, per share:
///   `rate × (p × (1 − p))^exponent`.
/// - The **builder fee** is Pulse's own, in basis points of notional
///   (`GET /fees/builder-fees/{code}`), with separate maker and taker rates.
public struct FeeSchedule: Sendable, Hashable {
    public var platformRate: Double
    public var platformExponent: Double
    public var builderTakerBps: Int
    public var builderMakerBps: Int

    public init(platformRate: Double = 0, platformExponent: Double = 1,
                builderTakerBps: Int = 0, builderMakerBps: Int = 0) {
        self.platformRate = platformRate
        self.platformExponent = platformExponent
        self.builderTakerBps = builderTakerBps
        self.builderMakerBps = builderMakerBps
    }

    public static let none = FeeSchedule()

    /// The platform fee per share at `price`.
    public func platformRatePerShare(at price: Double) -> Double {
        guard platformRate > 0, price > 0, price < 1 else { return 0 }
        return platformRate * pow(price * (1 - price), platformExponent)
    }
}

/// Fee estimates for display and sizing. The authoritative amount is what the
/// matching engine charges at fill time, which the UI states plainly.
///
/// Port of `@polymarket/client` 0.20.1 (`actions/orders/market.ts`), checked
/// against vectors from that code.
public enum FeeEstimator {

    public struct Estimate: Sendable, Hashable {
        public let platformFee: Double
        public let builderFee: Double

        public var total: Double { platformFee + builderFee }

        public static let none = Estimate(platformFee: 0, builderFee: 0)
    }

    /// - Parameters:
    ///   - notional: dollars traded (shares × price).
    ///   - price: average execution price.
    public static func estimate(
        notional: Double,
        price: Double,
        schedule: FeeSchedule,
        isTaker: Bool
    ) -> Estimate {
        guard notional > 0, price > 0 else { return .none }
        let shares = notional / price
        let platform = isTaker ? shares * schedule.platformRatePerShare(at: price) : 0
        let bps = isTaker ? schedule.builderTakerBps : schedule.builderMakerBps
        let builder = bps > 0 ? notional * Double(bps) / 10_000 : 0
        return Estimate(platformFee: platform, builderFee: builder)
    }

    /// The pre-fee amount to buy so the amount plus platform and builder
    /// taker fees stays within `maxSpend` — the SDK's
    /// `adjustBuyAmountForFees`, which keeps a full-balance buy from
    /// failing the balance check.
    public static func adjustBuyAmountForFees(
        amount: Double, price: Double, maxSpend: Double, schedule: FeeSchedule
    ) -> Double {
        guard price > 0 else { return amount }
        let perShare = schedule.platformRatePerShare(at: price)
        let builderRate = Double(schedule.builderTakerBps) / 10_000
        let totalCost = amount + (amount / price) * perShare + amount * builderRate
        if maxSpend <= totalCost {
            return maxSpend / (1 + perShare / price + builderRate)
        }
        return amount
    }
}
