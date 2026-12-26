#if PERPS
import Foundation

public enum PerpSide: String, Sendable, Hashable, CaseIterable {
    case long, short

    /// +1 earns when the price rises, −1 when it falls.
    public var sign: Double { self == .long ? 1 : -1 }
}

/// The sums behind every perps screen. Each position is kept separate from
/// the rest of the account ("isolated"), so what's put in is what's at risk.
///
/// From https://docs.polymarket.com/perps/learn-about-trading/margin:
/// a position is closed by force when what's left behind it drops below
/// `value × 0.5 ÷ the market's highest leverage`.
public enum PerpMath {
    public static func liquidationPrice(side: PerpSide, entry: Double, quantity: Double,
                                        margin: Double, maintenanceRate: Double) -> Double? {
        guard quantity > 0, entry > 0, margin >= 0 else { return nil }
        let price = (entry - side.sign * margin / quantity) / (1 - side.sign * maintenanceRate)
        // A long backed in full can't be closed by force.
        return price > 0 && price.isFinite ? price : nil
    }

    public static func profit(side: PerpSide, entry: Double, quantity: Double, at price: Double) -> Double {
        side.sign * quantity * (price - entry)
    }

    /// Rounds towards zero: an order must never be larger than was agreed.
    static func roundDown(_ value: Double, decimals: Int) -> Double {
        let scale = pow(10, Double(decimals))
        return (value * scale + 1e-9).rounded(.down) / scale
    }

    static func round(_ value: Double, decimals: Int) -> Double {
        let scale = pow(10, Double(decimals))
        return (value * scale).rounded() / scale
    }
}

/// A position someone is about to open, before it's sent.
public struct PerpPlan: Sendable, Hashable {
    public let instrument: PerpInstrument
    public var side: PerpSide
    /// Dollars put behind the position.
    public var money: Double
    public var leverage: Int
    /// The price it would open at.
    public var price: Double
    /// Close on its own after losing this share of `money`. `nil` is off.
    public var stopAtLoss: Double?
    /// Close on its own after gaining this share of `money`. `nil` is off.
    public var takeAtGain: Double?
    /// Polymarket's charge for an order that fills straight away.
    public var feeRate: Double

    /// Polymarket starts everyone at the market's highest leverage. Pulse
    /// starts at 2×, with a stop loss already on.
    public static let startingLeverage = 2
    public static let startingStop = 0.5
    public static let standardFeeRate = 0.0005

    public init(instrument: PerpInstrument, side: PerpSide, money: Double, leverage: Int = startingLeverage,
                price: Double, stopAtLoss: Double? = startingStop, takeAtGain: Double? = nil,
                feeRate: Double = standardFeeRate) {
        self.instrument = instrument
        self.side = side
        self.money = money
        self.leverage = min(max(1, leverage), instrument.maxLeverage)
        self.price = price
        self.stopAtLoss = stopAtLoss
        self.takeAtGain = takeAtGain
        self.feeRate = feeRate
    }

    /// 1×, 2×, 3×, 5×… up to what the market allows at this size.
    public static func leverageSteps(upTo highest: Int) -> [Int] {
        var steps = [1, 2, 3, 5, 10, 15, 20, 25, 30, 40, 50, 75, 100].filter { $0 <= highest }
        if steps.last != highest { steps.append(highest) }
        return steps
    }

    public var quantity: Double {
        guard price > 0, money > 0 else { return 0 }
        return PerpMath.roundDown(money * Double(leverage) / price, decimals: instrument.quantityDecimals)
    }

    /// Dollars of the asset the position controls.
    public var controls: Double { quantity * price }
    public var openingFee: Double { controls * feeRate }

    public var liquidationPrice: Double? {
        PerpMath.liquidationPrice(side: side, entry: price, quantity: quantity, margin: money,
                                  maintenanceRate: instrument.maintenanceRate)
    }

    /// How far the price can go the wrong way before it's closed by force.
    public var roomBeforeClose: Double? {
        liquidationPrice.map { abs($0 - price) / price }
    }

    public func profit(at price: Double) -> Double {
        PerpMath.profit(side: side, entry: self.price, quantity: quantity, at: price)
    }

    /// What a move of `share` in the price is worth: 0.05 is a 5% rise.
    public func profit(ifPriceMoves share: Double) -> Double {
        // It would have been closed on the way there.
        max(-money, profit(at: price * (1 + share)))
    }

    public var stopPrice: Double? { stopAtLoss.flatMap { exitPrice(gaining: -$0) } }
    public var takePrice: Double? { takeAtGain.flatMap { exitPrice(gaining: $0) } }

    private func exitPrice(gaining share: Double) -> Double? {
        guard quantity > 0 else { return nil }
        let target = PerpMath.round(price + side.sign * share * money / quantity, decimals: instrument.priceDecimals)
        return target > 0 ? target : nil
    }

    /// A stop beyond the forced close would never get its turn.
    public var stopWorks: Bool {
        guard let stopPrice else { return false }
        guard let liquidationPrice else { return true }
        return side.sign * (stopPrice - liquidationPrice) > 0
    }

    /// The largest loss share a stop can be set to and still act first,
    /// leaving a little room for the price to jump.
    public var deepestStop: Double {
        guard let liquidationPrice, money > 0 else { return 0.95 }
        let lossThere = -profit(at: liquidationPrice) / money
        return max(0, min(0.95, lossThere * 0.9))
    }

    public enum Problem: Sendable, Hashable {
        case noAmount
        /// The position must be at least this many dollars.
        case tooSmall(minimumMoney: Double)
        case tooLarge(maximumMoney: Double)
        case tooMuchLeverage(highest: Int)
        case stopTooFar
    }

    public var problem: Problem? {
        guard money > 0 else { return .noAmount }
        guard price > 0 else { return .noAmount }
        if controls < instrument.minNotional {
            // Rounding down can land just under, so ask for a little more.
            return .tooSmall(minimumMoney: (instrument.minNotional * 1.01 / Double(leverage) * 100).rounded(.up) / 100)
        }
        if controls > instrument.maxMarketNotional {
            return .tooLarge(maximumMoney: (instrument.maxMarketNotional / Double(leverage)).rounded(.down))
        }
        let highest = instrument.maxLeverage(forNotional: controls)
        if leverage > highest { return .tooMuchLeverage(highest: highest) }
        if stopAtLoss != nil, !stopWorks { return .stopTooFar }
        return nil
    }
}

// MARK: - An open position

public struct PerpPosition: Sendable, Hashable, Identifiable, Decodable {
    public let instrumentId: Int
    public let symbol: String
    /// Above zero is long, below zero is short.
    public let size: Double
    public let entry: Double
    public let leverage: Int
    /// Backed by the whole account rather than its own money.
    public let sharesAccount: Bool
    /// What backs it now, profit and loss included.
    public let margin: Double
    public let liquidationPrice: Double?
    public let reportedProfit: Double
    public let value: Double
    public let funding: Double

    enum CodingKeys: String, CodingKey {
        case instrumentId = "instrument_id", symbol, size, entry = "entry_price", leverage
        case sharesAccount = "cross", margin = "initial_margin", liquidationPrice = "liquidation_price"
        case reportedProfit = "unrealized_pnl", value = "position_value", funding = "cumulative_funding"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) -> Double? {
            (try? c.decodeIfPresent(LenientDouble.self, forKey: key))??.value
        }
        instrumentId = try c.decode(Int.self, forKey: .instrumentId)
        symbol = (try? c.decodeIfPresent(String.self, forKey: .symbol)) ?? nil ?? ""
        // Never guess these: a wrong size or entry shows a wrong profit.
        guard let size = number(.size), let entry = number(.entry) else {
            throw DecodingError.dataCorruptedError(forKey: .size, in: c, debugDescription: "No size or entry")
        }
        self.size = size
        self.entry = entry
        leverage = number(.leverage).map(Int.init) ?? 1
        sharesAccount = (try? c.decodeIfPresent(LenientBool.self, forKey: .sharesAccount))??.value ?? false
        margin = number(.margin) ?? 0
        liquidationPrice = number(.liquidationPrice).flatMap { $0 > 0 ? $0 : nil }
        reportedProfit = number(.reportedProfit) ?? 0
        value = number(.value) ?? abs(size) * entry
        funding = number(.funding) ?? 0
    }

    public init(instrumentId: Int, symbol: String, size: Double, entry: Double, leverage: Int,
                sharesAccount: Bool = false, margin: Double, liquidationPrice: Double?,
                reportedProfit: Double, value: Double, funding: Double = 0) {
        self.instrumentId = instrumentId; self.symbol = symbol; self.size = size; self.entry = entry
        self.leverage = leverage; self.sharesAccount = sharesAccount; self.margin = margin
        self.liquidationPrice = liquidationPrice; self.reportedProfit = reportedProfit
        self.value = value; self.funding = funding
    }

    public var id: Int { instrumentId }
    public var side: PerpSide { size < 0 ? .short : .long }
    public var quantity: Double { abs(size) }

    public func profit(at mark: Double) -> Double { size * (mark - entry) }

    /// The money behind it before any profit or loss.
    public var putIn: Double { max(0, margin - reportedProfit) }

    public func returnShare(at mark: Double) -> Double? {
        putIn > 0.005 ? profit(at: mark) / putIn : nil
    }

    // MARK: Watching it

    /// How far the price can still move the wrong way: 0.12 is 12%. Zero once
    /// it's there.
    public func room(at mark: Double) -> Double? {
        guard let liquidationPrice, mark > 0 else { return nil }
        return max(0, side.sign * (mark - liquidationPrice) / mark)
    }

    /// What's left of the room it opened with, 0 to 1, for the bar.
    public func roomLeft(at mark: Double) -> Double? {
        guard let liquidationPrice else { return nil }
        let whole = side.sign * (entry - liquidationPrice)
        // Money added since can move the close past the entry price.
        guard whole > 0 else { return room(at: mark).map { min(1, $0 * 5) } }
        return min(1, max(0, side.sign * (mark - liquidationPrice) / whole))
    }

    public enum Health: Int, Sendable, Hashable, Comparable {
        case danger, watch, fine

        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    /// Judged two ways. Half the room gone is worth a look at any leverage;
    /// and a price 1.5% away is close however little room there was to begin
    /// with.
    public func health(at mark: Double) -> Health {
        guard let room = room(at: mark), let left = roomLeft(at: mark) else { return .fine }
        if left < 0.25 || room < 0.015 { return .danger }
        if left < 0.5 || room < 0.04 { return .watch }
        return .fine
    }

    /// Dollars to add for the forced close to move back to `room` away.
    public func moneyToRestore(room target: Double, at mark: Double, maintenanceRate: Double) -> Double {
        guard quantity > 0, let liquidationPrice, let now = room(at: mark), now < target else { return 0 }
        let wanted = mark * (1 - side.sign * target)
        let needed = side.sign * (liquidationPrice - wanted) * quantity * (1 - side.sign * maintenanceRate)
        return max(0, (needed * 100).rounded(.up) / 100)
    }
}

public struct PerpPortfolio: Sendable, Hashable, Decodable {
    public let positions: [PerpPosition]
    public let total: Double
    /// Free to put behind a new position.
    public let available: Double
    public let withdrawable: Double
    public let isBeingClosed: Bool

    private struct Margin: Decodable {
        let total: LenientDouble?
        let available: LenientDouble?
        enum CodingKeys: String, CodingKey { case total = "total_account_value", available = "available_order_margin" }
    }

    enum CodingKeys: String, CodingKey { case positions, margin, withdrawable, isBeingClosed = "in_liquidation" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One unreadable position fails the lot. Leaving it out would hide
        // something that can lose money.
        positions = try c.decode([PerpPosition].self, forKey: .positions).filter { $0.size != 0 }
        let margin = try c.decode(Margin.self, forKey: .margin)
        total = margin.total?.value ?? 0
        available = max(0, margin.available?.value ?? 0)
        withdrawable = max(0, (try? c.decodeIfPresent(LenientDouble.self, forKey: .withdrawable))??.value ?? 0)
        isBeingClosed = (try? c.decodeIfPresent(LenientBool.self, forKey: .isBeingClosed))??.value ?? false
    }

    public init(positions: [PerpPosition], total: Double, available: Double, withdrawable: Double,
                isBeingClosed: Bool = false) {
        self.positions = positions; self.total = total; self.available = available
        self.withdrawable = withdrawable; self.isBeingClosed = isBeingClosed
    }

    /// The one that needs attention first.
    public func mostAtRisk(_ mark: (Int) -> Double?) -> PerpPosition? {
        positions.min { a, b in
            // Trouble first, then whichever needs the smaller move.
            func rank(_ p: PerpPosition) -> (PerpPosition.Health, Double) {
                guard let mark = mark(p.instrumentId) else { return (.fine, .infinity) }
                return (p.health(at: mark), p.room(at: mark) ?? .infinity)
            }
            return rank(a) < rank(b)
        }
    }
}
#endif
