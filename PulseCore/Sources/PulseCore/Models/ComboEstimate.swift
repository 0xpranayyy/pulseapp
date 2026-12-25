import Foundation

/// What a combo pays: the "x", the money and the return, from one place so
/// every screen says the same thing.
public struct ComboEstimate: Hashable, Sendable {
    /// What a dollar comes back as if every pick is right.
    public let multiplier: Double
    public let dollars: Double
    public let payout: Double
    /// A trader's price, fees included. Otherwise worked out from the
    /// picks' own prices, and only a guide.
    public let isExact: Bool

    public var profit: Double { payout - dollars }
    /// 3.64 is +364%.
    public var returnRate: Double { dollars > 0 ? profit / dollars : 0 }

    /// Instant, from the picks: each price's multiplier, multiplied.
    public init(legs: [ComboLeg], dollars: Double) {
        multiplier = legs.isEmpty ? 0 : legs.reduce(1) { $0 * $1.multiplier }
        self.dollars = dollars
        payout = dollars * multiplier
        isExact = false
    }

    /// From a price to buy at.
    public init(quote: ComboQuote) {
        dollars = quote.dollars
        payout = quote.shares
        multiplier = quote.dollars > 0 ? quote.shares / quote.dollars : 0
        isExact = true
    }
}

/// Keeps price requests under what Polymarket allows a wallet, fifteen in
/// any sixty seconds, with a few spare for a retry or another phone.
public struct ComboPace: Sendable {
    public static let limit = 12
    public static let window: TimeInterval = 60
    private var asked: [Date] = []

    public init() {}

    /// How long to wait before asking again. Zero means now.
    public func wait(at now: Date = Date()) -> TimeInterval {
        let recent = asked.filter { now.timeIntervalSince($0) < Self.window }
        guard recent.count >= Self.limit else { return 0 }
        return max(0, Self.window - now.timeIntervalSince(recent[recent.count - Self.limit]))
    }

    public mutating func record(at now: Date = Date()) {
        asked = asked.filter { now.timeIntervalSince($0) < Self.window } + [now]
    }
}

public extension ComboPosition {
    /// The "x" it was bought at.
    var multiplier: Double { paid > 0 ? fullPayout / paid : 0 }
    /// Against what was paid: 0.12 is +12%.
    var returnRate: Double { paid > 0 ? (roughValue - paid) / paid : 0 }
}
