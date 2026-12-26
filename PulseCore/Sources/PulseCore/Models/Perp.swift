#if PERPS
import Foundation

// Polymarket Perps: markets on a price itself, with no end date. Shapes from
// https://docs.polymarket.com/perps/market-data, checked against all 89 live
// markets on 2026-12-25.

// MARK: - Categories

public enum PerpCategory: String, Sendable, Hashable, CaseIterable, Identifiable {
    case crypto, stocks, preIPO, indexes, commodities, compute

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .crypto: "Crypto"
        case .stocks: "Stocks"
        case .preIPO: "Pre-IPO"
        case .indexes: "Indexes"
        case .commodities: "Commodities"
        case .compute: "AI chips"
        }
    }

    /// Polymarket files GPU rental prices under commodities. They're nothing
    /// like oil or gold, so Pulse gives them a group of their own.
    init?(api: String, base: String) {
        switch api {
        case "crypto": self = .crypto
        case "equity": self = .stocks
        case "pre_ipo": self = .preIPO
        case "index": self = .indexes
        case "commodity": self = PerpNames.chips.contains(base) ? .compute : .commodities
        default: return nil
        }
    }
}

// MARK: - Instrument

public struct PerpInstrument: Sendable, Hashable, Identifiable, Decodable {
    public struct Tier: Sendable, Hashable, Decodable {
        public let from: Double
        public let maxLeverage: Int

        enum CodingKeys: String, CodingKey { case from = "lower_bound", maxLeverage = "max_leverage" }

        public init(from: Double, maxLeverage: Int) {
            self.from = from
            self.maxLeverage = maxLeverage
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            from = try c.decode(LenientDouble.self, forKey: .from).value ?? 0
            maxLeverage = try c.decode(LenientInt.self, forKey: .maxLeverage).value ?? 1
        }
    }

    public let id: Int
    public let symbol: String
    public let base: String
    public let category: PerpCategory
    public let maxLeverage: Int
    public let isolatedOnly: Bool
    public let closeOnly: Bool
    /// Only resting limit orders are taken: a buy can't fill straight away.
    public let postOnly: Bool
    public let quantityDecimals: Int
    public let priceDecimals: Int
    /// Smallest order, in dollars of position.
    public let minNotional: Double
    /// Largest order that fills straight away, in dollars of position.
    public let maxMarketNotional: Double
    public let tiers: [Tier]
    /// When it appeared on Polymarket.
    public let listed: Date?
    public let opens: Date?

    enum CodingKeys: String, CodingKey {
        case id = "instrument_id", symbol, category, tiers = "risk_tiers"
        case base = "base_asset", maxLeverage = "max_leverage", isolatedOnly = "isolated_only"
        case closeOnly = "close_only", postOnly = "post_only"
        case quantityDecimals = "quantity_decimals", priceDecimals = "price_decimals"
        case minNotional = "min_notional", maxMarketNotional = "max_market_notional"
        case listed = "ui_live_time", opens = "opens_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        symbol = try c.decode(String.self, forKey: .symbol)
        base = try c.decode(String.self, forKey: .base)
        let kind = try c.decode(String.self, forKey: .category)
        guard let category = PerpCategory(api: kind, base: base) else {
            throw DecodingError.dataCorruptedError(forKey: .category, in: c, debugDescription: "Unknown category")
        }
        self.category = category
        maxLeverage = max(1, try c.decode(LenientInt.self, forKey: .maxLeverage).value ?? 1)
        isolatedOnly = (try? c.decodeIfPresent(LenientBool.self, forKey: .isolatedOnly))??.value ?? false
        closeOnly = (try? c.decodeIfPresent(LenientBool.self, forKey: .closeOnly))??.value ?? false
        postOnly = (try? c.decodeIfPresent(LenientBool.self, forKey: .postOnly))??.value ?? false
        // Rounding an order wrongly gets it refused, so these must be there.
        quantityDecimals = try c.decode(Int.self, forKey: .quantityDecimals)
        priceDecimals = try c.decode(Int.self, forKey: .priceDecimals)
        minNotional = (try? c.decodeIfPresent(LenientDouble.self, forKey: .minNotional))??.value ?? 10
        maxMarketNotional = (try? c.decodeIfPresent(LenientDouble.self, forKey: .maxMarketNotional))??.value ?? .infinity
        tiers = ((try? c.decodeIfPresent([Tier].self, forKey: .tiers)) ?? nil ?? []).sorted { $0.from < $1.from }
        listed = Self.date((try? c.decodeIfPresent(LenientDouble.self, forKey: .listed))??.value)
        opens = Self.date((try? c.decodeIfPresent(LenientDouble.self, forKey: .opens))??.value)
    }

    static func date(_ milliseconds: Double?) -> Date? {
        milliseconds.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0 / 1000) : nil }
    }

    public var name: String { PerpNames.name(for: base) }

    /// The share of a position's value that must stay behind it. Flat for a
    /// market, whatever the size or leverage chosen.
    public var maintenanceRate: Double { 0.5 / Double(maxLeverage) }

    /// Larger positions are allowed less leverage.
    public func maxLeverage(forNotional notional: Double) -> Int {
        tiers.last { $0.from <= notional }?.maxLeverage ?? maxLeverage
    }
}

// MARK: - Prices

public struct PerpTicker: Sendable, Hashable, Decodable {
    public let id: Int
    /// The price profit, stop losses and forced closes are worked out from.
    public let mark: Double
    public let index: Double?
    public let mid: Double?
    /// In units of the asset, not dollars.
    public let openInterest: Double?
    public let longs: Int?
    public let shorts: Int?
    /// Charged each hour. Above zero, longs pay shorts.
    public let fundingRate: Double?
    public let nextFunding: Date?
    public let isFrozen: Bool

    private struct Status: Decodable { let mode: String? }

    enum CodingKeys: String, CodingKey {
        case id = "instrument_id", mark = "mark_price", index = "index_price", mid = "mid_price"
        case openInterest = "open_interest", longs = "long_count", shorts = "short_count"
        case fundingRate = "funding_rate", nextFunding = "next_funding", frozen
        // The live feed's short names.
        case iid, m = "mark", idx, md = "mid", oi, fr, nxf, lc, sc
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ keys: CodingKeys...) -> Double? {
            for key in keys {
                if let value = (try? c.decodeIfPresent(LenientDouble.self, forKey: key))??.value, value.isFinite { return value }
            }
            return nil
        }
        guard let id = number(.id, .iid).map(Int.init) else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "No market")
        }
        guard let mark = number(.mark, .m), mark > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .mark, in: c, debugDescription: "No price")
        }
        self.id = id
        self.mark = mark
        index = number(.index, .idx)
        mid = number(.mid, .md)
        openInterest = number(.openInterest, .oi)
        longs = number(.longs, .lc).map(Int.init)
        shorts = number(.shorts, .sc).map(Int.init)
        fundingRate = number(.fundingRate, .fr)
        nextFunding = PerpInstrument.date(number(.nextFunding, .nxf))
        isFrozen = (try? c.decodeIfPresent(LenientBool.self, forKey: .frozen))??.value ?? false
    }

    public init(id: Int, mark: Double, index: Double? = nil, mid: Double? = nil, openInterest: Double? = nil,
                longs: Int? = nil, shorts: Int? = nil, fundingRate: Double? = nil, nextFunding: Date? = nil,
                isFrozen: Bool = false) {
        self.id = id; self.mark = mark; self.index = index; self.mid = mid
        self.openInterest = openInterest; self.longs = longs; self.shorts = shorts
        self.fundingRate = fundingRate; self.nextFunding = nextFunding; self.isFrozen = isFrozen
    }

    /// A live update leaves out what hasn't been counted again, such as how
    /// many people are long. Those keep their last value.
    public func updated(by new: PerpTicker) -> PerpTicker {
        guard new.id == id else { return self }
        return PerpTicker(id: id, mark: new.mark, index: new.index ?? index, mid: new.mid ?? mid,
                          openInterest: new.openInterest ?? openInterest, longs: new.longs ?? longs,
                          shorts: new.shorts ?? shorts, fundingRate: new.fundingRate ?? fundingRate,
                          nextFunding: new.nextFunding ?? nextFunding, isFrozen: new.isFrozen)
    }
}

/// One bar of a price chart: `[openTime, open, high, low, close, volume, trades]`.
public struct PerpCandle: Sendable, Hashable, Decodable {
    public let time: Date
    public let open: Double
    public let high: Double
    public let low: Double
    public let close: Double

    public init(time: Date, open: Double, high: Double, low: Double, close: Double) {
        self.time = time; self.open = open; self.high = high; self.low = low; self.close = close
    }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        func next() throws -> Double {
            guard let value = try c.decode(LenientDouble.self).value else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a number")
            }
            return value
        }
        time = Date(timeIntervalSince1970: try next() / 1000)
        open = try next(); high = try next(); low = try next(); close = try next()
    }
}

public struct PerpStatistics: Sendable, Hashable, Decodable {
    public let id: Int
    /// Dollars traded in the last 24 hours.
    public let volume: Double
    /// The price 24 hours ago.
    public let open: Double?
    public let candles: [PerpCandle]

    enum CodingKeys: String, CodingKey {
        case id = "instrument_id", volume, open = "open_price", candles = "klines", iid, vol, o = "open"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(Int.self, forKey: .id) ?? c.decode(Int.self, forKey: .iid)
        func number(_ a: CodingKeys, _ b: CodingKeys) -> Double? {
            (try? c.decodeIfPresent(LenientDouble.self, forKey: a))??.value
                ?? (try? c.decodeIfPresent(LenientDouble.self, forKey: b))??.value
        }
        volume = number(.volume, .vol) ?? 0
        open = number(.open, .o).flatMap { $0 > 0 ? $0 : nil }
        candles = (try? c.decodeIfPresent([PerpCandle].self, forKey: .candles)) ?? nil ?? []
    }
}

// MARK: - Market

public struct PerpMarket: Sendable, Hashable, Identifiable {
    public let instrument: PerpInstrument
    public var ticker: PerpTicker
    public var statistics: PerpStatistics?

    public init(instrument: PerpInstrument, ticker: PerpTicker, statistics: PerpStatistics?) {
        self.instrument = instrument
        self.ticker = ticker
        self.statistics = statistics
    }

    public var id: Int { instrument.id }
    public var name: String { instrument.name }
    public var category: PerpCategory { instrument.category }
    public var price: Double { ticker.mark }
    public var volume: Double { statistics?.volume ?? 0 }

    /// How far the price has moved in 24 hours: 0.021 is up 2.1%.
    public var change: Double? {
        statistics?.open.map { price / $0 - 1 }
    }

    /// Dollars held in open positions.
    public var openValue: Double? { ticker.openInterest.map { $0 * price } }

    /// The share of open accounts betting on a rise.
    public var longShare: Double? {
        guard let longs = ticker.longs, let shorts = ticker.shorts, longs + shorts > 0 else { return nil }
        return Double(longs) / Double(longs + shorts)
    }

    /// The last day, one price an hour. Quiet hours have no bar, so they
    /// repeat the hour before: leaving them out would squeeze time.
    public var dayLine: [Double] {
        guard let candles = statistics?.candles, let first = candles.first else { return [] }
        var line: [Double] = []
        var last = first
        for candle in candles.dropFirst() {
            line.append(last.close)
            let gap = (candle.time.timeIntervalSince(last.time) / 3600).whole - 1
            if gap > 0 { line.append(contentsOf: repeatElement(last.close, count: min(gap, 24))) }
            last = candle
        }
        line.append(last.close)
        line.append(price)
        return line
    }

    // MARK: Trading state

    public enum Availability: Sendable, Hashable {
        case open
        case opens(Date)
        /// Positions can be closed but not opened.
        case closeOnly
        /// Too few traders right now for an order to fill straight away.
        case thin
        case paused
    }

    public func availability(now: Date = Date()) -> Availability {
        if let opens = instrument.opens, opens > now { return .opens(opens) }
        if ticker.isFrozen { return .paused }
        if instrument.closeOnly { return .closeOnly }
        if instrument.postOnly { return .thin }
        return .open
    }

    // MARK: Wording

    /// Pre-IPO prices are the company's value in billions of dollars.
    public var valuation: Double? { category == .preIPO ? price * 1_000_000_000 : nil }

    public var priceText: String { text(for: price) }

    /// Any price in this market's own units, such as a stop or an entry.
    public func text(for price: Double) -> String {
        if category == .preIPO { return PerpFormat.valuation(price * 1_000_000_000) }
        return PerpFormat.price(price, decimals: instrument.priceDecimals)
    }

    /// What the price is a price of, when it isn't obvious.
    public var priceNote: String? {
        switch category {
        case .preIPO: "company value"
        case .compute: "per hour of rental"
        default: instrument.base == "KPEPE" ? "for 1,000 Pepe" : nil
        }
    }

    public func isNew(now: Date = Date()) -> Bool {
        guard let listed = instrument.listed, listed <= now else { return false }
        return now.timeIntervalSince(listed) < 21 * 86_400
    }

    public func matches(_ query: String) -> Bool {
        let words = query.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard !words.isEmpty else { return true }
        let text = "\(name) \(instrument.base) \(category.title)".lowercased()
        return words.allSatisfy { text.contains($0) }
    }
}

// MARK: - Browsing

public enum PerpSort: String, Sendable, Hashable, CaseIterable, Identifiable {
    case volume, gainers, fallers, newest, openValue, leverage, name

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .volume: "Most traded"
        case .gainers: "Biggest risers"
        case .fallers: "Biggest fallers"
        case .newest: "Newest"
        case .openValue: "Most money in"
        case .leverage: "Highest leverage"
        case .name: "A to Z"
        }
    }

    public func apply(_ markets: [PerpMarket]) -> [PerpMarket] {
        markets.sorted { a, b in
            func descending(_ x: Double?, _ y: Double?) -> Bool {
                switch (x, y) {
                case let (x?, y?) where x != y: x > y
                case (_?, nil): true
                case (nil, _?): false
                // Ties go by volume, then ID, so the order never shuffles.
                default: a.volume != b.volume ? a.volume > b.volume : a.id < b.id
                }
            }
            switch self {
            case .volume: return descending(a.volume, b.volume)
            case .gainers: return descending(a.change, b.change)
            case .fallers: return descending(a.change.map { -$0 }, b.change.map { -$0 })
            case .newest: return descending(a.instrument.listed?.timeIntervalSince1970,
                                            b.instrument.listed?.timeIntervalSince1970)
            case .openValue: return descending(a.openValue, b.openValue)
            case .leverage: return descending(Double(a.instrument.maxLeverage), Double(b.instrument.maxLeverage))
            case .name: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
    }
}

/// Every perps market, and the ones worth showing first.
public struct PerpBoard: Sendable, Hashable {
    public private(set) var markets: [PerpMarket]
    private var places: [Int: Int]

    public init(instruments: [PerpInstrument], tickers: [PerpTicker], statistics: [PerpStatistics]) {
        let tickers = Dictionary(tickers.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let statistics = Dictionary(statistics.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        self.init(markets: PerpSort.volume.apply(instruments.compactMap { instrument in
            tickers[instrument.id].map {
                PerpMarket(instrument: instrument, ticker: $0, statistics: statistics[instrument.id])
            }
        }))
    }

    public init(markets: [PerpMarket] = []) {
        self.markets = markets
        // A market listed twice keeps its first place; it must not stop the app.
        places = Dictionary(markets.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public subscript(id: Int) -> PerpMarket? { places[id].map { markets[$0] } }
    public var isEmpty: Bool { markets.isEmpty }

    /// Moves prices without moving markets: the order on screen only changes
    /// when the list is loaded again.
    public mutating func apply(_ tickers: [PerpTicker]) {
        for ticker in tickers {
            guard let place = places[ticker.id] else { continue }
            markets[place].ticker = markets[place].ticker.updated(by: ticker)
        }
    }

    public var categories: [(category: PerpCategory, count: Int)] {
        let counts = Dictionary(grouping: markets, by: \.category).mapValues(\.count)
        return PerpCategory.allCases.compactMap { category in counts[category].map { (category, $0) } }
    }

    public func popular(_ limit: Int = 4) -> [PerpMarket] {
        Array(PerpSort.volume.apply(markets.filter { $0.availability() == .open }).prefix(limit))
    }

    /// The day's biggest moves either way, among markets with enough trading
    /// for the move to mean something.
    public func trending(_ limit: Int = 8, minimumVolume: Double = 100_000) -> [PerpMarket] {
        Array(markets
            .filter { $0.volume >= minimumVolume && $0.change != nil && $0.availability() == .open }
            .sorted { (abs($0.change ?? 0), $1.id) > (abs($1.change ?? 0), $0.id) }
            .prefix(limit))
    }

    public func newest(now: Date = Date(), limit: Int = 8) -> [PerpMarket] {
        Array(PerpSort.newest.apply(markets.filter { $0.isNew(now: now) }).prefix(limit))
    }

    public func list(_ category: PerpCategory? = nil, sort: PerpSort = .volume, query: String = "") -> [PerpMarket] {
        sort.apply(markets.filter { (category == nil || $0.category == category) && $0.matches(query) })
    }
}

// MARK: - Names

enum PerpNames {
    static let chips: Set<String> = ["H100", "H200", "B200", "B300"]

    /// Polymarket's API gives tickers only. These match the names on its own
    /// market pages; anything newer shows its ticker.
    static func name(for base: String) -> String { names[base] ?? base }

    static let names: [String: String] = [
        "BTC": "Bitcoin", "ETH": "Ethereum", "SOL": "Solana", "HYPE": "Hyperliquid", "PUMP": "Pump.fun",
        "ZEC": "Zcash", "XRP": "XRP", "LIT": "Lighter", "KPEPE": "Pepe", "AAVE": "Aave", "UNI": "Uniswap",
        "WLD": "Worldcoin", "NEAR": "Near", "FARTCOIN": "Fartcoin", "DOGE": "Dogecoin", "ENA": "Ethena",
        "VVV": "Venice", "ZRO": "LayerZero", "BNB": "BNB", "PONS": "Pons", "CASHCAT": "Cashcat",
        "ARB": "Arbitrum", "AVAX": "Avalanche", "XMR": "Monero", "LINK": "Chainlink", "JUP": "Jupiter",
        "MORPHO": "Morpho", "PRL": "Pearl",
        "SP500": "S&P 500", "NAS100": "Nasdaq 100", "DRAM": "Memory chip ETF", "EWY": "South Korea ETF",
        "NCLD": "Neocloud ETF", "SOXL": "Semiconductor 3x ETF",
        "GOLD": "Gold", "SILVER": "Silver", "WTIOIL": "US oil", "BRENTOIL": "Brent oil",
        "H100": "Nvidia H100", "H200": "Nvidia H200", "B200": "Nvidia B200", "B300": "Nvidia B300",
        "SPCX": "SpaceX", "MU": "Micron", "SKHY": "SK Hynix (US)", "SKHYNIX": "SK Hynix (Korea)",
        "AAPL": "Apple", "MSFT": "Microsoft", "GOOGL": "Google", "AMZN": "Amazon", "NVDA": "Nvidia",
        "META": "Meta", "TSLA": "Tesla", "AMD": "AMD", "INTC": "Intel", "AVGO": "Broadcom",
        "QCOM": "Qualcomm", "ARM": "Arm", "TSM": "TSMC", "ASML": "ASML", "SNDK": "Sandisk",
        "HOOD": "Robinhood", "MSTR": "Strategy", "CRCL": "Circle", "COIN": "Coinbase",
        "RKLB": "Rocket Lab", "NBIS": "Nebius", "ORCL": "Oracle", "PLTR": "Palantir", "BABA": "Alibaba",
        "ZM": "Zoom", "DELL": "Dell", "CXMT": "CXMT", "SAMSUNG": "Samsung", "CRWV": "CoreWeave",
        "CBRS": "Cerebras", "MRVL": "Marvell", "UNITREE": "Unitree Robotics", "ANT": "Anthropic",
        "NET": "Cloudflare",
        "OPENAI": "OpenAI", "DATABRICKS": "Databricks", "PERPLEXITY": "Perplexity",
        "COGNITION": "Cognition", "ANDURIL": "Anduril", "RAMP": "Ramp", "REVOLUT": "Revolut",
        "STRIPE": "Stripe", "DEEPSEEK": "DeepSeek"
    ]
}

public enum PerpFormat {
    /// "$49,533", "$187.42", "$0.0713". Never more digits than the market
    /// trades in, and none that don't help.
    public static func price(_ value: Double, decimals: Int) -> String {
        guard value.isFinite else { return "–" }
        let size = abs(value)
        let shown: Int
        switch size {
        case 10_000...: shown = 0
        case 1...: shown = 2
        case 0: shown = 2
        default:
            // Three meaningful digits.
            shown = max(2, Int(-floor(log10(size))) + 2)
        }
        return "$" + grouped(value, places: min(shown, max(decimals, 0)))
    }

    /// "$1.49T", "$67.1B".
    public static func valuation(_ value: Double) -> String {
        guard value.isFinite, value > 0 else { return "–" }
        switch value {
        case 999.5e9...: return "$" + grouped(value / 1e12, places: 2) + "T"
        case 100e9...: return "$" + grouped(value / 1e9, places: 0) + "B"
        case 1e9...: return "$" + grouped(value / 1e9, places: 1) + "B"
        default: return "$" + grouped(value / 1e6, places: 0) + "M"
        }
    }

    /// "+2.1%", "−0.4%".
    public static func change(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "–" }
        let places = abs(value) >= 1 ? 0 : 1
        let text = grouped(abs(value) * 100, places: places)
        guard Double(text.replacingOccurrences(of: ",", with: "")) != 0 else { return "0.0%" }
        return (value < 0 ? "−" : "+") + text + "%"
    }

    static func grouped(_ value: Double, places: Int) -> String {
        value.formatted(.number.precision(.fractionLength(places)).grouping(.automatic).locale(Locale(identifier: "en_US")))
    }
}
#endif
