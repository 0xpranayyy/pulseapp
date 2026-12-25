import Foundation

// MARK: - Gamma API models
//
// Field names and nullability verified against live responses from
// https://gamma-api.polymarket.com on 2026-11-27. Almost everything is
// optional: Gamma omits fields freely depending on market type and lifecycle,
// and a missing field must never fail the whole page of results.

/// A tradable binary outcome market. In Polymarket's model an `Event` groups
/// one or more `Market`s; a single-market event is the familiar Yes/No market,
/// while a multi-market event is a mutually exclusive set (e.g. "who wins?").
public struct Market: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let question: String?
    public let conditionId: String?
    public let slug: String?
    public let description: String?
    public let resolutionSource: String?

    public let image: String?
    public let icon: String?

    /// Display title when this market is one leg of a multi-outcome event,
    /// e.g. "<50,000" or "54,000".
    public let groupItemTitle: String?

    // Outcomes. Gamma encodes these as JSON *strings*.
    public let outcomes: JSONStringArray?
    public let outcomePrices: JSONStringArray?
    public let clobTokenIds: JSONStringArray?

    // Lifecycle
    public let active: Bool?
    public let closed: Bool?
    public let archived: Bool?
    public let acceptingOrders: Bool?
    public let enableOrderBook: Bool?
    public let restricted: Bool?

    // Dates
    public let startDate: String?
    public let endDate: String?
    public let endDateIso: String?

    // Economics — note the string/number split.
    public let liquidity: LenientDouble?
    public let liquidityNum: LenientDouble?
    public let volume: LenientDouble?
    public let volumeNum: LenientDouble?
    public let volume24hr: LenientDouble?
    public let volume1wk: LenientDouble?
    public let volume1mo: LenientDouble?

    // Order book state
    public let bestBid: LenientDouble?
    public let bestAsk: LenientDouble?
    public let lastTradePrice: LenientDouble?
    public let spread: LenientDouble?
    public let oneDayPriceChange: LenientDouble?
    public let oneHourPriceChange: LenientDouble?

    // Trading constraints
    public let orderPriceMinTickSize: LenientDouble?
    public let orderMinSize: LenientDouble?

    // Protocol: "v1" markets trade CTF token ids (`clobTokenIds`); "v2"
    // (Polymarket Protocol V2) markets trade position ids (`positionIds`).
    public let version: String?
    public let positionIds: [String]?
    /// "enabled" when this market can be one pick of a combo.
    public let comboStatus: String?
    /// The number a spread or a total is set at.
    public let line: LenientDouble?

    // Negative risk (multi-outcome capital efficiency)
    public let negRisk: Bool?
    public let negRiskMarketID: String?

    // Fees
    public let feesEnabled: Bool?
    public let feeType: String?

    public let competitive: LenientDouble?
    public let umaResolutionStatuses: JSONStringArray?

    /// Sports only: "moneyline", "spreads", "totals" and so on. The
    /// moneyline is the market that says who wins.
    public let sportsMarketType: String?

    /// The Yes price straight from the CLOB (`ClobService.quotes`), which
    /// leads Gamma's figures by seconds to minutes. Never decoded: set by
    /// `Event.withLivePrices`.
    public var livePrice: Double?

    public init(
        id: String,
        question: String? = nil,
        conditionId: String? = nil,
        slug: String? = nil,
        description: String? = nil,
        resolutionSource: String? = nil,
        image: String? = nil,
        icon: String? = nil,
        groupItemTitle: String? = nil,
        outcomes: JSONStringArray? = nil,
        outcomePrices: JSONStringArray? = nil,
        clobTokenIds: JSONStringArray? = nil,
        active: Bool? = nil,
        closed: Bool? = nil,
        archived: Bool? = nil,
        acceptingOrders: Bool? = nil,
        enableOrderBook: Bool? = nil,
        restricted: Bool? = nil,
        startDate: String? = nil,
        endDate: String? = nil,
        endDateIso: String? = nil,
        liquidity: LenientDouble? = nil,
        liquidityNum: LenientDouble? = nil,
        volume: LenientDouble? = nil,
        volumeNum: LenientDouble? = nil,
        volume24hr: LenientDouble? = nil,
        volume1wk: LenientDouble? = nil,
        volume1mo: LenientDouble? = nil,
        bestBid: LenientDouble? = nil,
        bestAsk: LenientDouble? = nil,
        lastTradePrice: LenientDouble? = nil,
        spread: LenientDouble? = nil,
        oneDayPriceChange: LenientDouble? = nil,
        oneHourPriceChange: LenientDouble? = nil,
        orderPriceMinTickSize: LenientDouble? = nil,
        orderMinSize: LenientDouble? = nil,
        version: String? = nil,
        positionIds: [String]? = nil,
        comboStatus: String? = nil,
        line: LenientDouble? = nil,
        negRisk: Bool? = nil,
        negRiskMarketID: String? = nil,
        feesEnabled: Bool? = nil,
        feeType: String? = nil,
        competitive: LenientDouble? = nil,
        umaResolutionStatuses: JSONStringArray? = nil,
        sportsMarketType: String? = nil
    ) {
        self.id = id
        self.question = question
        self.conditionId = conditionId
        self.slug = slug
        self.description = description
        self.resolutionSource = resolutionSource
        self.image = image
        self.icon = icon
        self.groupItemTitle = groupItemTitle
        self.outcomes = outcomes
        self.outcomePrices = outcomePrices
        self.clobTokenIds = clobTokenIds
        self.active = active
        self.closed = closed
        self.archived = archived
        self.acceptingOrders = acceptingOrders
        self.enableOrderBook = enableOrderBook
        self.restricted = restricted
        self.startDate = startDate
        self.endDate = endDate
        self.endDateIso = endDateIso
        self.liquidity = liquidity
        self.liquidityNum = liquidityNum
        self.volume = volume
        self.volumeNum = volumeNum
        self.volume24hr = volume24hr
        self.volume1wk = volume1wk
        self.volume1mo = volume1mo
        self.bestBid = bestBid
        self.bestAsk = bestAsk
        self.lastTradePrice = lastTradePrice
        self.spread = spread
        self.oneDayPriceChange = oneDayPriceChange
        self.oneHourPriceChange = oneHourPriceChange
        self.orderPriceMinTickSize = orderPriceMinTickSize
        self.orderMinSize = orderMinSize
        self.version = version
        self.positionIds = positionIds
        self.comboStatus = comboStatus
        self.line = line
        self.negRisk = negRisk
        self.negRiskMarketID = negRiskMarketID
        self.feesEnabled = feesEnabled
        self.feeType = feeType
        self.competitive = competitive
        self.umaResolutionStatuses = umaResolutionStatuses
        self.sportsMarketType = sportsMarketType
    }

    /// Gamma returns `id` as a string, but be tolerant of a number.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let s = try? c.decode(String.self, forKey: .id) {
            id = s
        } else if let i = try? c.decode(Int.self, forKey: .id) {
            id = String(i)
        } else {
            throw DecodingError.dataCorruptedError(
                forKey: .id, in: c, debugDescription: "Market.id missing or not a string/int"
            )
        }
        question = try c.decodeIfPresent(String.self, forKey: .question)
        conditionId = try c.decodeIfPresent(String.self, forKey: .conditionId)
        slug = try c.decodeIfPresent(String.self, forKey: .slug)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        resolutionSource = try c.decodeIfPresent(String.self, forKey: .resolutionSource)
        image = try c.decodeIfPresent(String.self, forKey: .image)
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        groupItemTitle = try c.decodeIfPresent(String.self, forKey: .groupItemTitle)
        outcomes = try c.decodeIfPresent(JSONStringArray.self, forKey: .outcomes)
        outcomePrices = try c.decodeIfPresent(JSONStringArray.self, forKey: .outcomePrices)
        clobTokenIds = try c.decodeIfPresent(JSONStringArray.self, forKey: .clobTokenIds)
        active = try c.decodeIfPresent(LenientBool.self, forKey: .active)?.value
        closed = try c.decodeIfPresent(LenientBool.self, forKey: .closed)?.value
        archived = try c.decodeIfPresent(LenientBool.self, forKey: .archived)?.value
        acceptingOrders = try c.decodeIfPresent(LenientBool.self, forKey: .acceptingOrders)?.value
        enableOrderBook = try c.decodeIfPresent(LenientBool.self, forKey: .enableOrderBook)?.value
        restricted = try c.decodeIfPresent(LenientBool.self, forKey: .restricted)?.value
        startDate = try c.decodeIfPresent(String.self, forKey: .startDate)
        endDate = try c.decodeIfPresent(String.self, forKey: .endDate)
        endDateIso = try c.decodeIfPresent(String.self, forKey: .endDateIso)
        liquidity = try c.decodeIfPresent(LenientDouble.self, forKey: .liquidity)
        liquidityNum = try c.decodeIfPresent(LenientDouble.self, forKey: .liquidityNum)
        volume = try c.decodeIfPresent(LenientDouble.self, forKey: .volume)
        volumeNum = try c.decodeIfPresent(LenientDouble.self, forKey: .volumeNum)
        volume24hr = try c.decodeIfPresent(LenientDouble.self, forKey: .volume24hr)
        volume1wk = try c.decodeIfPresent(LenientDouble.self, forKey: .volume1wk)
        volume1mo = try c.decodeIfPresent(LenientDouble.self, forKey: .volume1mo)
        bestBid = try c.decodeIfPresent(LenientDouble.self, forKey: .bestBid)
        bestAsk = try c.decodeIfPresent(LenientDouble.self, forKey: .bestAsk)
        lastTradePrice = try c.decodeIfPresent(LenientDouble.self, forKey: .lastTradePrice)
        spread = try c.decodeIfPresent(LenientDouble.self, forKey: .spread)
        oneDayPriceChange = try c.decodeIfPresent(LenientDouble.self, forKey: .oneDayPriceChange)
        oneHourPriceChange = try c.decodeIfPresent(LenientDouble.self, forKey: .oneHourPriceChange)
        orderPriceMinTickSize = try c.decodeIfPresent(LenientDouble.self, forKey: .orderPriceMinTickSize)
        orderMinSize = try c.decodeIfPresent(LenientDouble.self, forKey: .orderMinSize)
        version = try c.decodeIfPresent(String.self, forKey: .version)
        // A real array today; tolerate the JSON-string form Gamma uses for
        // its other id lists.
        positionIds = (try? c.decodeIfPresent([String].self, forKey: .positionIds))
            ?? (try? c.decodeIfPresent(JSONStringArray.self, forKey: .positionIds))?.values
        comboStatus = try? c.decodeIfPresent(String.self, forKey: .comboStatus)
        line = try? c.decodeIfPresent(LenientDouble.self, forKey: .line)
        negRisk = try c.decodeIfPresent(LenientBool.self, forKey: .negRisk)?.value
        negRiskMarketID = try c.decodeIfPresent(String.self, forKey: .negRiskMarketID)
        feesEnabled = try c.decodeIfPresent(LenientBool.self, forKey: .feesEnabled)?.value
        feeType = try c.decodeIfPresent(String.self, forKey: .feeType)
        competitive = try c.decodeIfPresent(LenientDouble.self, forKey: .competitive)
        umaResolutionStatuses = try c.decodeIfPresent(JSONStringArray.self, forKey: .umaResolutionStatuses)
        sportsMarketType = try? c.decodeIfPresent(String.self, forKey: .sportsMarketType)
    }
}

// MARK: - Market conveniences

public extension Market {
    /// Human label for the market, preferring the per-leg title inside a
    /// multi-outcome event.
    var displayTitle: String {
        if let g = groupItemTitle, !g.isEmpty { return g }
        return question ?? slug ?? id
    }

    /// The two sides' names, always at least two: a market that arrives
    /// with no outcomes, or only one, falls back to Yes and No for the
    /// missing side instead of leaving screens to index past the end.
    var outcomeLabels: [String] {
        let names = (outcomes?.values ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let fallback = ["Yes", "No"]
        return names.count >= 2
            ? names.enumerated().map { $0.element.isEmpty ? (fallback[safe: $0.offset] ?? "Outcome \($0.offset + 1)") : $0.element }
            : (0..<2).map { i in names[safe: i].flatMap { $0.isEmpty ? nil : $0 } ?? fallback[i] }
    }
    /// A Polymarket Protocol V2 market: signed against ExchangeV3 (domain
    /// version "3") and traded by position id.
    var isProtocolV2: Bool { version?.lowercased() == "v2" }

    /// The ids orders, books and prices use, chosen by `version` even when
    /// both lists are present (per the Protocol V2 migration docs).
    var tokenIds: [String] {
        isProtocolV2 ? (positionIds ?? []) : (clobTokenIds?.values ?? [])
    }

    /// The CLOB token id for the "Yes" (index 0) outcome, if present.
    var yesTokenId: String? { token(at: 0) }

    // Preserve outcome positions even when a listing has a blank token.
    private func token(at index: Int) -> String? {
        let ids = tokenIds
        guard ids.indices.contains(index) else { return nil }
        let id = ids[index].trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty ? nil : id
    }
    /// The CLOB token id for the "No" (index 1) outcome, if present.
    var noTokenId: String? { token(at: 1) }

    /// Probability of the first ("Yes") outcome, 0...1, as Polymarket
    /// displays it.
    ///
    /// The CLOB's live price when there is one. Otherwise Gamma's book, by
    /// Polymarket's rule: the midpoint of best bid and ask, unless the
    /// spread is wider than 10¢, when the last trade is the better guide.
    /// Then `outcomePrices`, which can lag, then whatever is left.
    var yesProbability: Double? {
        if let livePrice { return livePrice }
        if let bid = bestBid?.value, let ask = bestAsk?.value, bid > 0, ask > 0 {
            // A one-sided book reports 0 on its empty side; that isn't a mid.
            return LivePrice.display(mid: (bid + ask) / 2, spread: ask - bid, last: lastTradePrice?.value)
        }
        if let p = outcomePrices?.doubles.first { return p }
        if let l = lastTradePrice?.value { return l }
        if let bid = bestBid?.value, bid > 0 { return bid }
        if let ask = bestAsk?.value, ask > 0 { return ask }
        return nil
    }

    var noProbability: Double? { yesProbability.map { 1 - $0 } }

    /// 24h change in the Yes probability, in absolute probability points.
    var dayChange: Double? { oneDayPriceChange?.value }

    var volumeTotal: Double? { volumeNum?.value ?? volume?.value }
    var liquidityTotal: Double? { liquidityNum?.value ?? liquidity?.value }

    var resolvedEndDate: Date? { PolyDate.parse(endDate) ?? PolyDate.parse(endDateIso) }

    var tickSize: Double { orderPriceMinTickSize?.value ?? 0.001 }
    var minimumOrderSize: Double? {
        orderMinSize?.value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    }

    /// Whether the app should allow placing an order. Gamma exposes several
    /// independent flags and all of them must agree.
    var isTradable: Bool {
        (active ?? false)
            && !(closed ?? false)
            && !(archived ?? false)
            && (acceptingOrders ?? false)
            && (enableOrderBook ?? false)
            && yesTokenId != nil
    }
}

// MARK: - Event

/// A group of related markets. Single-market events are rendered as a plain
/// binary market; multi-market events get the outcome list treatment.
public struct Event: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let ticker: String?
    public let slug: String?
    public let title: String?
    public let description: String?
    public let resolutionSource: String?

    public let startDate: String?
    public let endDate: String?
    public let creationDate: String?

    public let image: String?
    public let icon: String?

    public let active: Bool?
    public let closed: Bool?
    public let archived: Bool?
    public let new: Bool?
    public let featured: Bool?
    public let restricted: Bool?

    public let liquidity: LenientDouble?
    public let volume: LenientDouble?
    public let volume24hr: LenientDouble?
    public let volume1wk: LenientDouble?
    public let openInterest: LenientDouble?
    public let competitive: LenientDouble?
    public let commentCount: LenientInt?

    public let negRisk: Bool?
    public let enableNegRisk: Bool?
    public let showAllOutcomes: Bool?
    public let showMarketImages: Bool?

    public private(set) var markets: [Market]?
    public let tags: [Tag]?

    // Games. Verified against live responses on 2026-12-18: a game in
    // progress has `live: true`, `score` "0-6" (teams in `teams` order),
    // `period` "2H" and `elapsed` "68". Side markets for the same game are
    // separate events that point back with `parentEventId`.
    public private(set) var live: Bool?
    public private(set) var ended: Bool?
    public private(set) var score: String?
    public private(set) var period: String?
    public private(set) var elapsed: String?
    public let startTime: String?
    public let gameId: LenientInt?
    public let parentEventId: LenientInt?
    public let teams: [Team]?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let s = try? c.decode(String.self, forKey: .id) {
            id = s
        } else if let i = try? c.decode(Int.self, forKey: .id) {
            id = String(i)
        } else {
            throw DecodingError.dataCorruptedError(
                forKey: .id, in: c, debugDescription: "Event.id missing or not a string/int"
            )
        }
        ticker = try c.decodeIfPresent(String.self, forKey: .ticker)
        slug = try c.decodeIfPresent(String.self, forKey: .slug)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        resolutionSource = try c.decodeIfPresent(String.self, forKey: .resolutionSource)
        startDate = try c.decodeIfPresent(String.self, forKey: .startDate)
        endDate = try c.decodeIfPresent(String.self, forKey: .endDate)
        creationDate = try c.decodeIfPresent(String.self, forKey: .creationDate)
        image = try c.decodeIfPresent(String.self, forKey: .image)
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        active = try c.decodeIfPresent(LenientBool.self, forKey: .active)?.value
        closed = try c.decodeIfPresent(LenientBool.self, forKey: .closed)?.value
        archived = try c.decodeIfPresent(LenientBool.self, forKey: .archived)?.value
        new = try c.decodeIfPresent(LenientBool.self, forKey: .new)?.value
        featured = try c.decodeIfPresent(LenientBool.self, forKey: .featured)?.value
        restricted = try c.decodeIfPresent(LenientBool.self, forKey: .restricted)?.value
        liquidity = try c.decodeIfPresent(LenientDouble.self, forKey: .liquidity)
        volume = try c.decodeIfPresent(LenientDouble.self, forKey: .volume)
        volume24hr = try c.decodeIfPresent(LenientDouble.self, forKey: .volume24hr)
        volume1wk = try c.decodeIfPresent(LenientDouble.self, forKey: .volume1wk)
        openInterest = try c.decodeIfPresent(LenientDouble.self, forKey: .openInterest)
        competitive = try c.decodeIfPresent(LenientDouble.self, forKey: .competitive)
        commentCount = try c.decodeIfPresent(LenientInt.self, forKey: .commentCount)
        negRisk = try c.decodeIfPresent(LenientBool.self, forKey: .negRisk)?.value
        enableNegRisk = try c.decodeIfPresent(LenientBool.self, forKey: .enableNegRisk)?.value
        showAllOutcomes = try c.decodeIfPresent(LenientBool.self, forKey: .showAllOutcomes)?.value
        showMarketImages = try c.decodeIfPresent(LenientBool.self, forKey: .showMarketImages)?.value
        markets = try c.decodeIfPresent([Market].self, forKey: .markets)
        tags = try c.decodeIfPresent([Tag].self, forKey: .tags)
        // A malformed game field never costs the event.
        live = (try? c.decodeIfPresent(LenientBool.self, forKey: .live))??.value
        ended = (try? c.decodeIfPresent(LenientBool.self, forKey: .ended))??.value
        score = try? c.decodeIfPresent(String.self, forKey: .score)
        period = try? c.decodeIfPresent(String.self, forKey: .period)
        elapsed = try? c.decodeIfPresent(String.self, forKey: .elapsed)
        startTime = try? c.decodeIfPresent(String.self, forKey: .startTime)
        gameId = (try? c.decodeIfPresent(LenientInt.self, forKey: .gameId)) ?? nil
        parentEventId = (try? c.decodeIfPresent(LenientInt.self, forKey: .parentEventId)) ?? nil
        teams = try? c.decodeIfPresent([Team].self, forKey: .teams)
    }
}

/// One side of a game.
public struct Team: Codable, Hashable, Sendable {
    public let name: String?
    /// Short name as shown on scoreboards, e.g. "UConn".
    public let alias: String?
    public let abbreviation: String?
    public let logo: String?
    public let league: String?
    /// The team's own colour, "#2144A2". Missing for many players.
    public let color: String?

    public init(name: String? = nil, alias: String? = nil, abbreviation: String? = nil,
                logo: String? = nil, league: String? = nil, color: String? = nil) {
        self.name = name
        self.alias = alias
        self.abbreviation = abbreviation
        self.logo = logo
        self.league = league
        self.color = color
    }

    public var displayName: String { alias ?? name ?? abbreviation?.uppercased() ?? "" }
    public var logoURL: URL? { logo.flatMap(URL.init(string:)) }
}

public extension Event {
    /// Polymarket names a strike ladder with a blank: "Bitcoin above ___ on
    /// December 19?". Each market in it is one strike.
    var isLadder: Bool { (title ?? "").contains("___") }

    /// The title with a ladder's blank filled by `label` (a strike such as
    /// "115,000"), or by an ellipsis when there is none. Other titles are
    /// returned as they are.
    func title(filling label: String?) -> String {
        guard let title, title.contains("___") else { return title ?? slug ?? id }
        let fill = label.flatMap { $0.isEmpty || $0 == "Yes" ? nil : $0 } ?? "…"
        return title.replacingOccurrences(of: "___", with: fill)
    }

    /// The title to show: a ladder reads with its closest-to-even strike,
    /// the one its row's number belongs to.
    var displayTitle: String {
        let shown = isLadder ? title(filling: favourite?.label) : (title ?? slug ?? id)
        // "launch a token by ... ?" would wrap with "... ?" on its own line.
        // A ladder's empty blank leaves the same gap: "by … ?".
        guard shown.contains("...") || shown.contains("…") else { return shown }
        return shown.replacingOccurrences(of: "\\s*(\\.\\.\\.|…)\\s*\\?", with: "…?", options: .regularExpression)
    }
    var tradableMarkets: [Market] { (markets ?? []).filter(\.isTradable) }

    /// True when the event should be shown as a list of competing outcomes
    /// rather than a single Yes/No market.
    var isMultiOutcome: Bool { (markets ?? []).count > 1 }

    /// The market that stands for the event: the one market, or for a
    /// game who wins (its moneyline), or else the likeliest open outcome.
    var primaryMarket: Market? {
        guard let markets, !markets.isEmpty else { return nil }
        if markets.count == 1 { return markets[0] }
        // A leg that already resolved at 100% would otherwise always win.
        let open = markets.filter { $0.closed != true }
        let pool = open.isEmpty ? markets : open
        // A game's likeliest leg is some line priced near 99% (O/U 195.5),
        // which says nothing about the game. Who wins does.
        let moneylines = pool.filter { $0.sportsMarketType == "moneyline" }
        return (moneylines.isEmpty ? pool : moneylines)
            .max { ($0.yesProbability ?? 0) < ($1.yesProbability ?? 0) }
    }

    var volumeTotal: Double? { volume?.value }
    var volume24h: Double? { volume24hr?.value }
    var liquidityTotal: Double? { liquidity?.value }
    var resolvedEndDate: Date? { PolyDate.parse(endDate) }

    var imageURL: URL? {
        if let image, let u = URL(string: image) { return u }
        if let icon, let u = URL(string: icon) { return u }
        return nil
    }
}

// MARK: - Tag

extension Tag {
    /// The label as a chip shows it: emoji and stray symbols removed
    /// ("Today 🚀" reads "Today"), nil when nothing is left.
    public var title: String? {
        guard let label else { return nil }
        let kept = label.unicodeScalars.filter { scalar in
            !(scalar.properties.isEmojiPresentation || scalar.properties.isEmoji && scalar.value > 0x238C)
                && scalar.value != 0xFE0F && scalar.value != 0x200D
        }
        let text = String(String.UnicodeScalarView(kept))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.isEmpty ? nil : text
    }
}

public struct Tag: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String?
    public let slug: String?
    public let forceShow: Bool?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let s = try? c.decode(String.self, forKey: .id) {
            id = s
        } else if let i = try? c.decode(Int.self, forKey: .id) {
            id = String(i)
        } else {
            throw DecodingError.dataCorruptedError(
                forKey: .id, in: c, debugDescription: "Tag.id missing"
            )
        }
        label = try c.decodeIfPresent(String.self, forKey: .label)
        slug = try c.decodeIfPresent(String.self, forKey: .slug)
        forceShow = try c.decodeIfPresent(LenientBool.self, forKey: .forceShow)?.value
    }

    public init(id: String, label: String?, slug: String?, forceShow: Bool? = nil) {
        self.id = id
        self.label = label
        self.slug = slug
        self.forceShow = forceShow
    }

    public var displayName: String { label ?? slug ?? id }
}


/// Polymarket's public profile: who an account is, as shown on polymarket.com.
public struct PublicProfile: Decodable, Sendable, Hashable {
    public let proxyWallet: String?
    public let name: String?
    public let pseudonym: String?
    public let profileImage: String?
    public let displayUsernamePublic: Bool?

    /// The name polymarket.com would show.
    public var displayName: String? {
        if displayUsernamePublic != false, let name, !name.isEmpty, !name.hasPrefix("0x") { return name }
        return pseudonym
    }

    public var imageURL: URL? { profileImage.flatMap(URL.init(string:)) }
}

// MARK: - Live prices

/// Polymarket's rule for the price it shows.
public enum LivePrice {
    /// The spread beyond which a midpoint stops meaning much.
    public static let maxDisplaySpread = 0.10

    /// The midpoint of the book, or the last trade when the spread is
    /// wider than 10¢ (docs.polymarket.com, "Get midpoint price").
    public static func display(mid: Double?, spread: Double?, last: Double?) -> Double? {
        if let spread, spread > maxDisplaySpread + 1e-9, let last, last > 0 { return last }
        if let mid, mid > 0 { return mid }
        return last
    }
}

public extension Event {
    /// Every outcome token whose Yes price this event shows.
    var yesTokenIds: [String] { (markets ?? []).compactMap(\.yesTokenId) }

    /// The tokens a list row or card for this event shows a price for:
    /// every outcome of an ordinary event, but only who-wins for a game,
    /// whose hundreds of lines no card shows.
    var displayedTokenIds: [String] {
        // Gamma can still advertise a finished event after its books disappear.
        // Live sports commonly pass their scheduled end while still trading.
        guard ended != true else { return [] }
        let now = Date()
        let markets = openMarkets.filter { market in
            guard market.enableOrderBook != false, market.acceptingOrders != false else { return false }
            return isLiveGame || ((market.resolvedEndDate ?? resolvedEndDate).map { $0 > now } ?? true)
        }
        let moneylines = markets.filter { $0.sportsMarketType == "moneyline" }
        let shown = markets.count > 30 ? (moneylines.isEmpty ? Array(markets.prefix(1)) : moneylines) : markets
        return shown.compactMap(\.yesTokenId)
    }

    /// True when a game's other markets live in linked listings rather than
    /// in the event itself: a soccer match carries only its three results,
    /// with spreads, goals and the rest one level down, and an NFL game
    /// keeps its player props there. An NBA game already lists its few
    /// hundred lines inline, and its linked listings repeat them, so those
    /// are left alone.
    public var mayHaveLinkedMarkets: Bool {
        let types = (markets ?? []).compactMap(\.sportsMarketType).filter { !$0.isEmpty }
        let hasProps = types.contains { ["points", "rebounds", "assists", "passing_yards", "rushing_yards"].contains($0) }
        return parentEventId?.value == nil && !types.isEmpty && !hasProps
    }

    /// The event with only the markets that pass.
    func keepingMarkets(_ passes: (Market) -> Bool) -> Event {
        var copy = self
        copy.markets = (markets ?? []).filter(passes)
        return copy
    }

    /// The event with its linked listings' markets added after its own,
    /// each market once.
    public func mergingLinked(_ linked: [Event]) -> Event {
        var seen = Set((markets ?? []).map(\.id))
        var all = markets ?? []
        for child in linked where child.id != id {
            for market in child.markets ?? [] where seen.insert(market.id).inserted {
                all.append(market)
            }
        }
        var copy = self
        copy.markets = all
        return copy
    }

    /// The event with each market's Yes price taken from `prices` (token
    /// id to price), where it has one.
    func withLivePrices(_ prices: [String: Double]) -> Event {
        guard !prices.isEmpty, let markets else { return self }
        var copy = self
        copy.markets = markets.map { market in
            guard let token = market.yesTokenId, let price = prices[token] else { return market }
            var updated = market
            updated.livePrice = price
            return updated
        }
        return copy
    }
}


/// Where a game stood when its market page last heard from the sports feed.
///
/// The feed runs ahead of the event lists, so a list shown again after a
/// market would step the score back. This carries the newer one over.
public struct SeenScore: Sendable, Hashable {
    public let score: String
    public let period: String?
    public let elapsed: String?
    public let live: Bool
    public let ended: Bool
    public let at: Date

    public init(score: String, period: String?, elapsed: String?, live: Bool, ended: Bool, at: Date) {
        self.score = score
        self.period = period
        self.elapsed = elapsed
        self.live = live
        self.ended = ended
        self.at = at
    }
}

public extension Event {
    /// The event with a score seen on its market page, when that is the
    /// later of the two. More points means later, for two minutes, by when
    /// the list has caught up; otherwise only a score seen in the last 20
    /// seconds is taken, since the list may have moved on.
    func withSeenScore(_ seen: SeenScore?, now: Date = Date()) -> Event {
        guard let seen else { return self }
        let age = now.timeIntervalSince(seen.at)
        guard age < 120 else { return self }
        if let mine = MatchScore(score), let theirs = MatchScore(seen.score), mine != theirs {
            guard theirs.home + theirs.away > mine.home + mine.away else { return self }
        } else if age > 20 {
            return self
        }
        var copy = self
        copy.score = seen.score
        copy.period = seen.period
        copy.elapsed = seen.elapsed
        copy.live = seen.live
        copy.ended = seen.ended
        return copy
    }
}

public extension Event {
    /// Match the actual order token, never a sibling market or a retired protocol ID.
    func marketHolding(_ token: String) -> Market? {
        guard !token.isEmpty else { return nil }
        return markets?.first { $0.yesTokenId == token || $0.noTokenId == token }
    }
}
