import Foundation

// MARK: - CLOB API models
//
// Verified against live https://clob.polymarket.com responses on 2026-11-27.
// The CLOB returns prices and sizes as decimal *strings* throughout.

/// One level of the order book.
public struct OrderBookLevel: Codable, Hashable, Sendable {
    public let price: Double
    public let size: Double

    public init(price: Double, size: Double) {
        self.price = price
        self.size = size
    }

    private enum CodingKeys: String, CodingKey { case price, size }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        price = try c.decode(LenientDouble.self, forKey: .price).value ?? 0
        size = try c.decode(LenientDouble.self, forKey: .size).value ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(String(price), forKey: .price)
        try c.encode(String(size), forKey: .size)
    }
}

/// A full order book snapshot for one outcome token.
///
/// The API returns `bids` ascending and `asks` descending. We normalise both
/// into "best first" order so the UI never has to care.
public struct OrderBook: Codable, Hashable, Sendable {
    public let market: String?
    public let assetId: String?
    public let minimumOrderSize: Double?
    public let tickSize: Double?
    public let timestamp: String?
    public let hash: String?
    /// Highest price first.
    public let bids: [OrderBookLevel]
    /// Lowest price first.
    public let asks: [OrderBookLevel]

    private enum CodingKeys: String, CodingKey {
        case market
        case assetId = "asset_id"
        case minimumOrderSize = "min_order_size"
        case tickSize = "tick_size"
        case timestamp, hash, bids, asks
    }

    public init(
        market: String? = nil,
        assetId: String? = nil,
        minimumOrderSize: Double? = nil,
        tickSize: Double? = nil,
        timestamp: String? = nil,
        hash: String? = nil,
        bids: [OrderBookLevel],
        asks: [OrderBookLevel]
    ) {
        self.market = market
        self.assetId = assetId
        self.minimumOrderSize = minimumOrderSize
        self.tickSize = tickSize
        self.timestamp = timestamp
        self.hash = hash
        self.bids = bids.sorted { $0.price > $1.price }
        self.asks = asks.sorted { $0.price < $1.price }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        market = try c.decodeIfPresent(String.self, forKey: .market)
        assetId = try c.decodeIfPresent(String.self, forKey: .assetId)
        let minimum = try c.decodeIfPresent(LenientDouble.self, forKey: .minimumOrderSize)?.value
        minimumOrderSize = minimum.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let tick = try c.decodeIfPresent(LenientDouble.self, forKey: .tickSize)?.value
        tickSize = tick.flatMap { $0.isFinite && $0 > 0 && $0 < 1 ? $0 : nil }
        timestamp = try c.decodeIfPresent(String.self, forKey: .timestamp)
        hash = try c.decodeIfPresent(String.self, forKey: .hash)
        let rawBids = try c.decodeIfPresent([OrderBookLevel].self, forKey: .bids) ?? []
        let rawAsks = try c.decodeIfPresent([OrderBookLevel].self, forKey: .asks) ?? []
        bids = rawBids.filter { $0.size > 0 }.sorted { $0.price > $1.price }
        asks = rawAsks.filter { $0.size > 0 }.sorted { $0.price < $1.price }
    }

    /// Whether two snapshots hold the same prices and sizes. The exchange
    /// stamps every response with a new timestamp and hash, so `==` is
    /// almost never true between two fetches; screens compare levels so an
    /// unchanged book doesn't redraw them.
    public func hasSameLevels(as other: OrderBook) -> Bool {
        bids == other.bids && asks == other.asks
            && minimumOrderSize == other.minimumOrderSize && tickSize == other.tickSize
    }

    public static let empty = OrderBook(bids: [], asks: [])

    public var bestBid: Double? { bids.first?.price }
    public var bestAsk: Double? { asks.first?.price }

    public var midpoint: Double? {
        guard let b = bestBid, let a = bestAsk else { return bestBid ?? bestAsk }
        return (b + a) / 2
    }

    public var spread: Double? {
        guard let b = bestBid, let a = bestAsk else { return nil }
        return a - b
    }

    /// Total shares resting on each side — used for the depth visualisation.
    public var bidDepth: Double { bids.reduce(0) { $0 + $1.size } }
    public var askDepth: Double { asks.reduce(0) { $0 + $1.size } }

    public var timestampDate: Date? {
        guard let timestamp, let ms = Double(timestamp) else { return nil }
        return Date(timeIntervalSince1970: ms / 1000)
    }
}

// MARK: - Simple scalar responses

public struct PriceResponse: Codable, Sendable {
    public let price: Double
    private enum CodingKeys: String, CodingKey { case price }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        price = try c.decode(LenientDouble.self, forKey: .price).value ?? 0
    }
}

/// One entry of `/last-trades-prices`.
public struct LastTradeQuote: Decodable, Sendable {
    public let tokenId: String
    public let price: LenientDouble
    private enum CodingKeys: String, CodingKey {
        case tokenId = "token_id", price
    }
}

public struct MidpointResponse: Codable, Sendable {
    public let mid: Double
    private enum CodingKeys: String, CodingKey { case mid }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mid = try c.decode(LenientDouble.self, forKey: .mid).value ?? 0
    }
}

public struct SpreadResponse: Codable, Sendable {
    public let spread: Double
    private enum CodingKeys: String, CodingKey { case spread }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        spread = try c.decode(LenientDouble.self, forKey: .spread).value ?? 0
    }
}

public struct TickSizeResponse: Codable, Sendable {
    public let minimumTickSize: Double
    private enum CodingKeys: String, CodingKey { case minimumTickSize = "minimum_tick_size" }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        minimumTickSize = try c.decode(LenientDouble.self, forKey: .minimumTickSize).value ?? 0.001
    }
}

// MARK: - Price history

/// One point of an outcome's price history.
///
/// Decodes the Data API's `{"timestamp", "price"}` and, for older cached
/// payloads, the retired CLOB endpoint's `{"t", "p"}`.
public struct PricePoint: Codable, Hashable, Sendable, Identifiable {
    /// Unix seconds.
    public let t: Int
    public let p: Double

    public var id: Int { t }
    public var date: Date { Date(timeIntervalSince1970: TimeInterval(t)) }

    public init(t: Int, p: Double) {
        self.t = t
        self.p = p
    }

    private enum CodingKeys: String, CodingKey { case t, p, timestamp, price }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let time = try c.decodeIfPresent(LenientInt.self, forKey: .timestamp)?.value
            ?? c.decodeIfPresent(LenientInt.self, forKey: .t)?.value
        let price = try c.decodeIfPresent(LenientDouble.self, forKey: .price)?.value
            ?? c.decodeIfPresent(LenientDouble.self, forKey: .p)?.value
        t = time ?? 0
        p = price ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(t, forKey: .t)
        try c.encode(p, forKey: .p)
    }
}

/// The chart's time ranges, as `GET /v2/prices-history` takes them.
public enum PriceHistoryInterval: String, CaseIterable, Sendable {
    case oneHour = "1h"
    case sixHours = "6h"
    case oneDay = "1d"
    case oneWeek = "1w"
    case oneMonth = "1m"
    case max

    public var displayName: String {
        switch self {
        case .oneHour: "1H"
        case .sixHours: "6H"
        case .oneDay: "1D"
        case .oneWeek: "1W"
        case .oneMonth: "1M"
        case .max: "ALL"
        }
    }

    /// How far back the chart shows, in seconds; nil for the whole history.
    public var span: Int? {
        switch self {
        case .oneHour: 3_600
        case .sixHours: 21_600
        case .oneDay: 86_400
        case .oneWeek: 604_800
        case .oneMonth: 2_592_000
        case .max: nil
        }
    }

    /// The window actually requested.
    ///
    /// The two short ranges ask for the next one up and are clipped
    /// locally: the series runs behind real time, and a quiet market can
    /// go an hour without a point, so a bare one-hour request is often
    /// empty. The wider request supplies the last price *before* the
    /// window, which the chart carries in to its left edge.
    public var requestInterval: PriceHistoryInterval {
        switch self {
        case .oneHour: .sixHours
        case .sixHours: .oneDay
        default: self
        }
    }

    /// Bucket width in seconds: a few hundred points per range at most.
    ///
    /// Only widths the API keeps for at least the range are used — one
    /// minute for a week, five for sixty days, three and twelve hours
    /// forever — and none below the documented floors (300 for `1w`, 600
    /// for `1m` and `max`). A width the store cannot fill comes back empty.
    public var bucketSeconds: Int {
        switch self {
        case .oneHour: 60
        case .sixHours: 300
        // Five-minute buckets are kept for 60 days; ten-minute ones are
        // not a stored width and can come back empty.
        case .oneDay: 300
        case .oneWeek: 3_600
        case .oneMonth: 10_800
        case .max: 43_200
        }
    }
}

/// Fits a fetched history to the range on screen.
public enum PriceSeries {
    /// The points inside the range, with the last earlier price carried in
    /// to the range's start and the current price placed at `now`.
    ///
    /// Both additions are prices the market actually had: the carried-in
    /// point is the last trade before the window, still standing when it
    /// opened, and the end point is the live price. Together they stop a
    /// quiet window from drawing nothing, and stop a series that lags real
    /// time from ending in the past.
    public static func fitted(
        _ points: [PricePoint],
        span: Int?,
        now: Date,
        current: Double?
    ) -> [PricePoint] {
        let sorted = points
            .filter { (0...1).contains($0.p) && $0.t > 0 }
            .sorted { $0.t < $1.t }
        let end = Int(now.timeIntervalSince1970)

        var series: [PricePoint]
        if let span {
            let start = end - span
            series = sorted.filter { $0.t >= start && $0.t <= end }
            if let prior = sorted.last(where: { $0.t < start }),
               series.first.map({ $0.t > start }) ?? true {
                series.insert(PricePoint(t: start, p: prior.p), at: 0)
            }
        } else {
            series = sorted.filter { $0.t <= end }
        }

        if let current, (0...1).contains(current) {
            if let last = series.last, last.t >= end {
                series[series.count - 1] = PricePoint(t: last.t, p: current)
            } else if !series.isEmpty {
                series.append(PricePoint(t: end, p: current))
            }
        }
        return series
    }
}

// MARK: - Orders

public enum OrderSide: String, Codable, Hashable, Sendable {
    case buy = "BUY"
    case sell = "SELL"
}

/// Time-in-force for a CLOB order.
public enum OrderType: String, Codable, Hashable, Sendable {
    /// Good 'til cancelled — a resting limit order.
    case gtc = "GTC"
    /// Good 'til date — resting with an expiry.
    case gtd = "GTD"
    /// Fill or kill — all of it immediately, or nothing. Used for market buys.
    case fok = "FOK"
    /// Fill and kill — fill what you can immediately, cancel the rest.
    case fak = "FAK"
}

/// An open order as returned by `GET /data/orders`.
public struct OpenOrder: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let status: String?
    public let market: String?
    public let assetId: String?
    public let side: OrderSide?
    public let originalSize: Double?
    public let sizeMatched: Double?
    public let price: Double?
    public let outcome: String?
    public let createdAt: Int?
    public let expiration: String?
    public let orderType: String?

    private enum CodingKeys: String, CodingKey {
        case id, status, market, side, outcome, price, expiration
        case assetId = "asset_id"
        case originalSize = "original_size"
        case sizeMatched = "size_matched"
        case createdAt = "created_at"
        case orderType = "order_type"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        status = try c.decodeIfPresent(String.self, forKey: .status)
        market = try c.decodeIfPresent(String.self, forKey: .market)
        assetId = try c.decodeIfPresent(String.self, forKey: .assetId)
        side = try c.decodeIfPresent(OrderSide.self, forKey: .side)
        originalSize = try c.decodeIfPresent(LenientDouble.self, forKey: .originalSize)?.value
        sizeMatched = try c.decodeIfPresent(LenientDouble.self, forKey: .sizeMatched)?.value
        price = try c.decodeIfPresent(LenientDouble.self, forKey: .price)?.value
        outcome = try c.decodeIfPresent(String.self, forKey: .outcome)
        createdAt = try c.decodeIfPresent(LenientInt.self, forKey: .createdAt)?.value
        expiration = try c.decodeIfPresent(String.self, forKey: .expiration)
        orderType = try c.decodeIfPresent(String.self, forKey: .orderType)
    }

    /// Shares still resting on the book.
    public var remainingSize: Double {
        max(0, (originalSize ?? 0) - (sizeMatched ?? 0))
    }

    public var fillFraction: Double {
        guard let o = originalSize, o > 0 else { return 0 }
        return min(1, (sizeMatched ?? 0) / o)
    }
}

/// One page of `GET /data/orders`.
///
/// Also accepts a bare array, the shape this endpoint used to return, so an
/// older answer reads as one final page instead of an error.
public struct OpenOrdersPage: Decodable, Sendable {
    /// The cursor Polymarket returns on the last page.
    public static let end = "LTE="

    public let data: [OpenOrder]
    public let nextCursor: String?

    private enum CodingKeys: String, CodingKey {
        case data
        case nextCursor = "next_cursor"
    }

    public init(from decoder: Decoder) throws {
        if let list = try? decoder.singleValueContainer().decode([OpenOrder].self) {
            data = list
            nextCursor = nil
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        data = try c.decodeIfPresent([OpenOrder].self, forKey: .data) ?? []
        nextCursor = try c.decodeIfPresent(String.self, forKey: .nextCursor)
    }
}

/// What happened to an order the exchange accepted.
public enum OrderFill: String, Sendable, Equatable {
    case filled, resting, delayed, unmatched, partial, unconfirmed
}

/// Response from `POST /order`.
public struct OrderPlacementResponse: Codable, Sendable {
    public let success: Bool?
    public let errorMsg: String?
    public let orderId: String?
    public let orderHashes: [String]?
    public let status: String?
    /// What the account gave and got for the part that matched at once:
    /// dollars and shares on a buy, shares and dollars on a sell.
    public let makingAmount: Double?
    public let takingAmount: Double?

    private enum CodingKeys: String, CodingKey {
        case success, status, makingAmount, takingAmount
        case errorMsg = "errorMsg"
        case orderId = "orderID"
        case orderHashes = "orderHashes"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        success = try c.decodeIfPresent(LenientBool.self, forKey: .success)?.value
        errorMsg = try c.decodeIfPresent(String.self, forKey: .errorMsg)
        orderId = try c.decodeIfPresent(String.self, forKey: .orderId)
        orderHashes = try c.decodeIfPresent([String].self, forKey: .orderHashes)
        status = try c.decodeIfPresent(String.self, forKey: .status)
        makingAmount = Self.amount(c, .makingAmount)
        takingAmount = Self.amount(c, .takingAmount)
    }

    public init(orderId: String?, status: String?, makingAmount: Double? = nil, takingAmount: Double? = nil) {
        success = true
        errorMsg = nil
        self.orderId = orderId
        orderHashes = nil
        self.status = status
        self.makingAmount = makingAmount
        self.takingAmount = takingAmount
    }

    /// The CLOB sends amounts as strings ("10.5") or numbers, or "".
    private static func amount(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Double? {
        if let text = try? c.decodeIfPresent(String.self, forKey: key) { return Double(text).flatMap { $0.isFinite && $0 > 0 ? $0 : nil } }
        if let number = try? c.decodeIfPresent(Double.self, forKey: key) { return number > 0 ? number : nil }
        return nil
    }

    /// What became of an accepted order, from the exchange's `status`
    /// (docs.polymarket.com, "Place order"): matched at once, resting on
    /// the book, held for a live game's matching delay, or not matched.
    /// Compare cash for market buys and shares for every other order.
    /// A price improvement can change the other leg without reducing the fill.
    public func fill(isMarketOrder: Bool, side: OrderSide = .buy, requestedAmount: Double? = nil) -> OrderFill {
        guard isAccepted else { return .unconfirmed }
        switch status?.lowercased() {
        case "matched", "live":
            if let requestedAmount {
                let actual = side == .buy && !isMarketOrder ? takingAmount : makingAmount
                if let actual, actual.isFinite, actual > 0, actual + 0.0000005 < requestedAmount {
                    return .partial
                }
            }
            return status?.lowercased() == "live" ? .resting : .filled
        case "delayed": return .delayed
        case "unmatched": return .unmatched
        default: return .unconfirmed
        }
    }

    /// The CLOB signals failure with `success: false` plus `errorMsg` while
    /// still returning HTTP 200, so callers must check this rather than status.
    public var isAccepted: Bool {
        if let success { return success }
        return orderId != nil
    }
}

/// CLOB API credentials derived from an L1 wallet signature.
/// These are secrets — they live in the Keychain, never in UserDefaults.
public struct ClobCredentials: Codable, Hashable, Sendable {
    public let apiKey: String
    public let secret: String
    public let passphrase: String

    public init(apiKey: String, secret: String, passphrase: String) {
        self.apiKey = apiKey
        self.secret = secret
        self.passphrase = passphrase
    }

    // Synthesised Codable conformance matches the wire shape exactly:
    // {"apiKey": "...", "secret": "...", "passphrase": "..."}
}
