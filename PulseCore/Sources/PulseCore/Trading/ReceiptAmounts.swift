import Foundation

/// A fill covers only the matched quantity. A portfolio snapshot covers the
/// whole open position. Neither includes proceeds of earlier sales.
public struct ReceiptAmounts: Equatable, Sendable {
    public let shares: Double
    public let entry: Double?
    public let mark: Double?
    public let value: Double?
    public let fees: Double?
    public let cost: Double?
    public let exit: Double?
    public let proceeds: Double?
    public let remaining: Double?
    public let matched: Double?

    public var gain: Double? {
        guard let cost, let amount = exit == nil ? value : proceeds else { return nil }
        return amount - cost
    }

    public var returnPercent: Double? {
        guard let gain, let cost, cost > 0 else { return nil }
        return gain / cost * 100
    }

    public var payout: Double? { exit == nil ? shares : nil }
    public var profitIfWon: Double? {
        guard let payout, let cost else { return nil }
        return payout - cost
    }

    public init(position p: Position) {
        shares = p.currentSize
        entry = p.reportedAverage
        mark = p.reportedMark
        value = p.reportedValue ?? mark.map { $0 * p.currentSize }
        fees = p.reportedFees
        cost = p.reportedCost
        exit = nil
        proceeds = nil
        remaining = nil
        matched = nil
    }

    public init?(side: OrderSide, shares: Double, dollars: Double, midpoint: Double?,
                 schedule: FeeSchedule, prior: Position?) {
        guard shares.isFinite, dollars.isFinite, shares > 0, dollars > 0, dollars <= shares else { return nil }
        self.shares = shares
        matched = dollars
        let price = dollars / shares
        // An immediate match takes existing liquidity. Fees calculated at
        // the blended price are estimates, particularly for multi-level fills.
        let estimate = FeeEstimator.estimate(notional: dollars, price: price, schedule: schedule, isTaker: true).total
        fees = estimate
        if side == .buy {
            entry = price
            mark = midpoint.flatMap { (0...1).contains($0) ? $0 : nil }
            value = mark.map { shares * $0 }
            cost = dollars + estimate
            exit = nil
            proceeds = nil
            remaining = nil
        } else {
            entry = prior?.reportedAverage
            mark = nil
            value = nil
            exit = price
            proceeds = dollars - estimate
            if let prior, prior.currentSize >= shares {
                remaining = prior.currentSize - shares
                cost = prior.reportedCost.map { $0 * (shares / prior.currentSize) }
            } else {
                remaining = nil
                cost = nil
            }
        }
    }
}
