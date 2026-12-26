import Foundation

/// Why the exchange turned an order down, read from its `error` text.
///
/// Polymarket's rejections are developer messages ("not enough balance /
/// allowance: the allowance is not enough -> spender: 0x…, missing
/// approvals: …"). This sorts them into the handful of cases a trader can
/// act on, each with a plain explanation, and says which ones Pulse can
/// put right by itself before trying once more. Prefixes follow
/// docs.polymarket.com/resources/error-codes.
public enum OrderRejection: Equatable, Sendable {
    /// The wallet lacks an on-chain trading approval for this exchange.
    case missingApproval
    /// Not enough pUSD (or shares, on a sell) for the order.
    case insufficientFunds
    /// Polymarket's combined message: balance or allowance, not saying which.
    case balanceOrAllowance
    case belowMinimum(minimum: String?)
    case offTick
    case precision
    case crossesBook
    case notFilled
    case duplicated
    case closedOnly
    case banned
    case regionRestricted
    case accountUnavailable
    case tooLarge
    case openOrderLimit
    case marketClosed
    case tradingPaused
    case other(String?)

    public init(reason: String?) {
        let text = (reason ?? "").lowercased()
        func has(_ needles: String...) -> Bool { needles.contains { text.contains($0) } }

        if has("allowance is not enough", "missing approvals") {
            self = .missingApproval
        } else if has("balance is not enough", "not enough shares", "insufficient balance") {
            self = .insufficientFunds
        } else if has("not enough balance", "balance / allowance") {
            self = .balanceOrAllowance
        } else if has("lower than the minimum", "below the minimum", "min size", "minimum order") {
            self = .belowMinimum(minimum: Self.number(after: "minimum:", in: text))
        } else if has("tick size") {
            self = .offTick
        } else if has("accuracy", "invalid amount", "precision", "decimals") {
            self = .precision
        } else if has("crosses book", "crosses the book") {
            self = .crossesBook
        } else if has("no orders found to match", "couldn't be fully filled", "could not be fully filled",
                      "fok", "no match", "fully filled or killed") {
            self = .notFilled
        } else if has("duplicated") {
            self = .duplicated
        } else if has("closed only mode", "close only", "closed-only") {
            self = .closedOnly
        } else if has("banned") {
            self = .banned
        } else if has("geoblock", "region", "restricted in your", "not available in your") {
            self = .regionRestricted
        } else if has("account is frozen", "account is paused", "not registered") {
            self = .accountUnavailable
        } else if has("matching work limit") {
            self = .tooLarge
        } else if has("open order limit") {
            self = .openOrderLimit
        } else if has("market is closed", "not accepting orders", "market closed", "market not found", "resolved") {
            self = .marketClosed
        } else if has("cancel-only", "post-only mode", "trading is currently disabled", "trading is disabled") {
            self = .tradingPaused
        } else {
            self = .other(reason)
        }
    }

    /// Cases Pulse can fix itself: refresh the exchange's view of the
    /// wallet and grant any missing approvals, then try once more.
    public var isRepairable: Bool {
        switch self {
        case .missingApproval, .balanceOrAllowance: true
        default: false
        }
    }

    public var title: String {
        switch self {
        case .missingApproval: "Trading isn’t switched on"
        case .insufficientFunds, .balanceOrAllowance: "Not enough funds"
        case .belowMinimum: "Order too small"
        case .notFilled: "Not filled"
        case .regionRestricted, .closedOnly, .banned, .accountUnavailable: "Account can’t trade"
        case .marketClosed: "Market closed"
        case .tradingPaused: "Trading paused"
        default: "Order not placed"
        }
    }

    public var message: String {
        switch self {
        case .missingApproval:
            "This wallet hasn’t approved Polymarket’s exchange yet. Pulse tried to switch it on; try again in a moment."
        case .insufficientFunds, .balanceOrAllowance:
            "There isn’t enough cash in this account for the order. Add money or lower the amount."
        case .belowMinimum(let minimum):
            (minimum.map { "This market’s minimum is \($0) shares." }
                ?? "This order is below the market’s minimum size.")
                + " Raise the amount, or keep the shares: winning shares pay $1 each when the market ends."
        case .offTick:
            "That price isn’t on this market’s price steps. Pick a price from the order book."
        case .precision:
            "Polymarket couldn’t take that amount at this price. Change the amount slightly and try again."
        case .crossesBook:
            "That limit price would trade straight away. Use a market order, or move the price."
        case .notFilled:
            "There wasn’t enough on the order book to fill this at once. Nothing was spent. Try a smaller amount or a limit order."
        case .duplicated:
            "This order was already sent. Check Activity before trying again."
        case .closedOnly:
            "Polymarket has limited this account to closing positions. New buys aren’t allowed."
        case .banned:
            "Polymarket doesn’t allow this account to trade."
        case .regionRestricted:
            "Polymarket doesn’t allow trading from your current location."
        case .accountUnavailable:
            "Polymarket can’t take orders from this account right now. Check it on polymarket.com."
        case .tooLarge:
            "This order is too large to match in one go. Split it into smaller orders."
        case .openOrderLimit:
            "This account has too many open orders. Cancel some in Activity, then try again."
        case .marketClosed:
            "This market has stopped taking orders."
        case .tradingPaused:
            "Polymarket has paused new orders for a moment. Try again shortly."
        case .other(let reason):
            Self.readable(reason) ?? "Polymarket declined this order. Nothing was spent. Check the amount and try again."
        }
    }

    /// A server reason short and plain enough to show as it is.
    private static func readable(_ reason: String?) -> String? {
        guard let reason = reason?.trimmingCharacters(in: .whitespacesAndNewlines),
              !reason.isEmpty, reason.count <= 160, !reason.contains("0x") else { return nil }
        let sentence = reason.prefix(1).uppercased() + reason.dropFirst()
        return "Polymarket said: " + sentence + (sentence.hasSuffix(".") ? "" : ".")
    }

    private static func number(after marker: String, in text: String) -> String? {
        guard let range = text.range(of: marker) else { return nil }
        let tail = text[range.upperBound...].drop { $0 == " " }
        let digits = tail.prefix { $0.isNumber || $0 == "." }
        guard !digits.isEmpty else { return nil }
        let value = Double(digits) ?? 0
        return value == value.rounded() ? String(value.whole) : String(digits)
    }
}

/// What an order that didn't come back with a receipt means for the person.
/// The line that matters is between "it wasn't placed", which is safe to try
/// again, and "it may have been", which isn't.
public enum OrderProblem: Equatable, Sendable {
    /// They turned down Face ID. Nothing left the phone.
    case cancelled
    /// Nothing was placed, for a reason on this side.
    case notPlaced(String)
    /// Polymarket answered, and said no.
    case refused(OrderRejection)
    /// No clear answer: it may have gone through.
    case unknown

    public init(_ error: Error) {
        switch error {
        case TradingService.TradingError.cancelled:
            self = .cancelled
        case let error as TradingService.TradingError:
            self = .notPlaced(error.userMessage)
        case let error as APIError:
            switch error {
            case .http(let status, _) where (400..<500).contains(status) && status != 408:
                self = .refused(OrderRejection(reason: error.rawReason))
            case .server:
                self = .refused(OrderRejection(reason: error.rawReason))
            // Being offline is known before anything is sent. A connection
            // lost on the way isn't, and stays unknown.
            case .unauthorized, .rateLimited, .invalidURL, .offline:
                self = .notPlaced(error.userMessage)
            default:
                self = .unknown
            }
        default:
            self = .unknown
        }
    }
}
