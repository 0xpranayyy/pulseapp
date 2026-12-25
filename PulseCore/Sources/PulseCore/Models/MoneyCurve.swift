import Foundation

/// The order book as one answer: what a sum of money really buys.
///
/// The best price is only good for the shares offered at it. Spending more
/// climbs to dearer offers, so the average a buyer pays is what matters.
public struct MoneyCurve: Equatable, Sendable {
    /// One offer taken: this much money, at this price.
    public struct Step: Equatable, Sendable {
        public let from: Double
        public let to: Double
        public let price: Double
    }

    public let budget: Double
    public let steps: [Step]
    /// Shares the money buys, before fees.
    public let shares: Double

    public var best: Double { steps.first?.price ?? 0 }
    public var highest: Double { steps.last?.price ?? 0 }
    public var spent: Double { steps.last?.to ?? 0 }
    public var average: Double { shares > 0 ? spent / shares : 0 }
    /// False when every offer is taken before the money runs out.
    public var isFilled: Bool { spent >= budget - 0.005 }

    /// Nil when nobody is selling.
    public init?(asks: [OrderBookLevel], budget: Double) {
        guard budget > 0 else { return nil }
        var steps: [Step] = [], spent = 0.0, shares = 0.0
        for level in asks.sorted(by: { $0.price < $1.price }) where level.price > 0 && level.price < 1 && level.size > 0 {
            let cost = min(level.price * level.size, budget - spent)
            guard cost > 0 else { break }
            if let last = steps.last, last.price == level.price {
                steps[steps.count - 1] = Step(from: last.from, to: spent + cost, price: level.price)
            } else {
                steps.append(Step(from: spent, to: spent + cost, price: level.price))
            }
            spent += cost
            shares += cost / level.price
        }
        guard !steps.isEmpty else { return nil }
        self.budget = budget
        self.steps = steps
        self.shares = shares
    }

    public enum Verdict: Equatable, Sendable {
        /// The whole sum buys at, or a whisker above, the best price.
        case steady
        /// The average is visibly above the best price.
        case climbs
        /// The average is this many times the best price.
        case steep(Double)
        /// Only this much is for sale.
        case runsOut(Double)
    }

    public var verdict: Verdict {
        if !isFilled { return .runsOut(spent) }
        let times = average / best
        if times >= 1.5 { return .steep(times) }
        return average - best >= 0.005 || times >= 1.05 ? .climbs : .steady
    }
}

public extension OrderBook {
    /// Offers to sell the other side. Someone bidding 40¢ for Yes is
    /// offering No at 60¢, which is how Polymarket matches the two.
    var mirroredAsks: [OrderBookLevel] {
        bids.map { OrderBookLevel(price: ((1 - $0.price) * 10_000).rounded() / 10_000, size: $0.size) }
    }
}
