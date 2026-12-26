import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Hosts and shared configuration.
/// Base URLs from https://docs.polymarket.com/getting-started/api.
public enum PolymarketHost {
    public static let gamma = URL(string: "https://gamma-api.polymarket.com")!
    public static let clob = URL(string: "https://clob.polymarket.com")!
    public static let data = URL(string: "https://data-api.polymarket.com")!
    public static let marketSocket = URL(string: "wss://ws-subscriptions-clob.polymarket.com/ws/market")!
    public static let userSocket = URL(string: "wss://ws-subscriptions-clob.polymarket.com/ws/user")!
    /// Prices and trades for combos (several picks as one position).
    public static let combos = URL(string: "https://combos-rfq-gateway-requester-api.polymarket.com")!
    #if PERPS
    /// Perps: trading a price itself, with no end date.
    public static let perps = URL(string: "https://api.perpetuals.polymarket.com")!
    public static let perpsSocket = URL(string: "wss://ws.perpetuals.polymarket.com/v1/ws")!
    #endif
    /// Live scores for every game in progress. Public; no subscription.
    public static let sportsSocket = URL(string: "wss://sports-api.polymarket.com/ws")!
}

/// App-level configuration, including the builder code.
public struct PulseConfiguration: Sendable {
    /// Pulse's builder code: the `bytes32` from polymarket.com → Settings →
    /// Builders that is signed into every order, so each trade placed
    /// through Pulse is attributed to Pulse's builder profile (volume,
    /// leaderboard and builder fees).
    ///
    /// Compiled in, not only read from Info.plist, so a build whose
    /// xcconfig was not applied still attributes every order. It is a
    /// public identifier, not a secret.
    public static let pulseBuilderCode = "0xbf6c25151535c7ab13e362497953bb4dbd848abe07222e53bb075c936c179377"

    #if PERPS
    /// Pulse's builder account for perps, which goes by address instead
    /// of a code. Public too.
    public static let pulsePerpsBuilder = "0x3b72D01897B202624d90b0594e74254AFe3e96Ed"
    #endif

    /// The builder code signed into orders. `nil` (tests only) means none,
    /// and `TradingService` then refuses to submit.
    public let builderCode: String?

    /// Privy app and client identifiers. Both are public values that ship in
    /// the bundle. The Privy *app secret* is a server credential and must
    /// never reach the app — it is not represented here on purpose.
    public let privyAppId: String?
    public let privyClientId: String?
    /// The Pulse relay server (`server/pulse-relay`), which holds the Builder
    /// API credentials for gasless Deposit Wallet setup. Nil when not deployed.
    public let relayURL: URL?

    public init(
        builderCode: String? = PulseConfiguration.pulseBuilderCode,
        privyAppId: String? = nil,
        privyClientId: String? = nil,
        relayURL: URL? = nil
    ) {
        self.builderCode = builderCode?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.privyAppId = privyAppId
        self.privyClientId = privyClientId
        self.relayURL = relayURL
    }

    public static let `default` = PulseConfiguration()

    /// The value to place in an order's `builder` field: the builder code
    /// when it is a valid `bytes32`, otherwise zero (which `TradingService`
    /// will not submit).
    public var builderField: String {
        guard let builderCode, Self.isValidBuilderCode(builderCode) else {
            return PolymarketOrder.zeroBytes32
        }
        return builderCode
    }

    /// Whether orders will carry a real builder code.
    public var attributesOrders: Bool { builderField != PolymarketOrder.zeroBytes32 }

    /// `0x` and 64 hex digits, not all zero.
    public static func isValidBuilderCode(_ code: String) -> Bool {
        guard code.hasPrefix("0x") || code.hasPrefix("0X"),
              let data = Data(hexString: code), data.count == 32 else { return false }
        return data.contains { $0 != 0 }
    }

    /// The builder code to use given the value an app bundle carries:
    /// that value when it is a valid code, otherwise Pulse's own. An unset
    /// or mistyped build setting can never silently drop attribution.
    public static func resolveBuilderCode(bundleValue: String?) -> String {
        let trimmed = bundleValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return isValidBuilderCode(trimmed) ? trimmed : pulseBuilderCode
    }
}

// MARK: - Gamma

/// Market and event discovery.
///
/// Gamma is public — no credentials — and is the only source for event
/// grouping, descriptions, images and tags.
public actor GammaService {
    private let client: HTTPClient

    public init(client: HTTPClient = HTTPClient(baseURL: PolymarketHost.gamma)) {
        self.client = client
    }

    /// Sort orders accepted by `GET /events`.
    public enum Sort: String, Sendable, CaseIterable {
        case volume24hr
        case volume
        case liquidity
        case startDate
        case endDate
        case competitive

        public var displayName: String {
            switch self {
            case .volume24hr: "Trending"
            case .volume: "Total volume"
            case .liquidity: "Most liquid"
            case .startDate: "Newest"
            case .endDate: "Ending soon"
            case .competitive: "Closest call"
            }
        }

        /// Ending-soon reads ascending; everything else descending.
        public var ascending: Bool { self == .endDate }
    }

    /// Lists events, which is what the feed renders.
    public func events(
        limit: Int = 24,
        offset: Int = 0,
        sort: Sort = .volume24hr,
        tagSlug: String? = nil,
        tagIds: [Int] = [],
        byStart: Bool = false,
        closed: Bool? = false,
        active: Bool? = true,
        minVolume: Double? = nil,
        featured: Bool? = nil,
        live: Bool? = nil,
        startsAfter: Date? = nil,
        startsBefore: Date? = nil,
        listedAfter: Date? = nil,
        excludingTags: [Int] = []
    ) async throws -> [Event] {
        var query: [String: String?] = [
            "limit": String(limit),
            "offset": String(offset),
            "order": byStart ? "startTime" : sort.rawValue,
            "ascending": byStart || sort.ascending ? "true" : "false",
            "archived": "false"
        ]
        if let closed { query["closed"] = closed ? "true" : "false" }
        if let active { query["active"] = active ? "true" : "false" }
        if let tagSlug, !tagSlug.isEmpty { query["tag_slug"] = tagSlug }
        if let minVolume { query["volume_num_min"] = String(minVolume) }
        // Polymarket's editorial picks, and games in progress.
        if let featured { query["featured"] = featured ? "true" : "false" }
        if let live { query["live"] = live ? "true" : "false" }
        // Ending-soon must exclude already-expired events.
        if sort == .endDate {
            query["end_date_min"] = ISO8601DateFormatter().string(from: Date())
        }
        // A game's kick-off, and the day a market was listed. Times are
        // rounded to five minutes so a repeat request can use the cache.
        func stamp(_ date: Date) -> String {
            let step = 300.0
            let rounded = (date.timeIntervalSince1970 / step).rounded(.down) * step
            return ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: rounded))
        }
        if let startsAfter { query["start_time_min"] = stamp(startsAfter) }
        if let startsBefore { query["start_time_max"] = stamp(startsBefore) }
        if let listedAfter { query["start_date_min"] = stamp(listedAfter) }

        return try await client.get(
            "/events", query: query,
            // Several `tag_id`s mean "any of these".
            repeated: ["tag_id": tagIds, "exclude_tag_id": excludingTags]
                .filter { !$0.value.isEmpty }.mapValues { $0.map(String.init) },
            as: [Event].self, freshness: .list
        )
    }

    /// Tags Polymarket files games under, and rounds it keeps off its own
    /// "New" page (hourly prices, daily temperatures).
    public static let gamesTag = 100639
    public static let hiddenFromNewTag = 102169

    /// The most traded games starting within `window`.
    public func upcomingGames(within window: TimeInterval = 36 * 3600, limit: Int = 40) async throws -> [Event] {
        let now = Date()
        return try await events(limit: limit, tagSlug: "games", startsAfter: now,
                                startsBefore: now.addingTimeInterval(window))
    }

    /// One page of a league's coming games, the soonest first. Side listings
    /// ("Exact Score") count towards the page, so 100 can be 20 matches.
    public func leagueGames(tagIds: [Int], page: Int = 0) async throws -> [Event] {
        try await events(limit: Self.gamesPage, offset: page * Self.gamesPage, tagIds: tagIds, byStart: true,
                         startsAfter: Date())
    }

    public static let gamesPage = 100

    /// Whether anything under these tags is open to trade.
    public func hasOpenMarkets(tagIds: [Int]) async throws -> Bool {
        try await !events(limit: 1, sort: .liquidity, tagIds: tagIds).isEmpty
    }

    /// Markets listed in the last few days, most traded first.
    public func newEvents(days: Double = 4) async throws -> [Event] {
        try await events(limit: 100, listedAfter: Date().addingTimeInterval(-days * 86_400),
                         excludingTags: [Self.gamesTag, Self.hiddenFromNewTag])
    }

    /// The 15-minute "up or down" rounds, soonest to close first.
    public func upDownRounds() async throws -> [Event] {
        try await events(limit: 60, sort: .endDate, tagSlug: "15M")
    }

    /// The sub-topics Polymarket files under a category, in Polymarket's
    /// own order, with empty ones left out: NBA, NFL and EPL under Sports;
    /// Fed rates and inflation under Economy.
    public func relatedTags(slug: String) async throws -> [Tag] {
        let tags = try await client.get(
            "/tags/slug/\(slug)/related-tags/tags",
            query: ["omit_empty": "true", "status": "active"],
            as: [Tag].self, freshness: .list
        )
        var seen = Set<String>()
        return tags.filter { tag in
            guard let slug = tag.slug, !slug.isEmpty, tag.title != nil,
                  seen.insert(slug).inserted else { return false }
            return true
        }
    }

    public func event(id: String) async throws -> Event? {
        let events = try await client.get(
            "/events", query: ["id": id], as: [Event].self, freshness: .list
        )
        return events.first
    }

    public func event(slug: String) async throws -> Event? {
        let events = try await client.get(
            "/events", query: ["slug": slug], as: [Event].self, freshness: .list
        )
        return events.first
    }

    /// The listings that hang off a game: for a soccer match, "more
    /// markets" (spreads, goals, both teams to score), halftime result,
    /// exact score, first to score, corners. Gamma keeps them as separate
    /// events whose `parentEventId` is the game's id.
    public func linkedEvents(parentId: String) async throws -> [Event] {
        try await client.get(
            "/events", query: ["parent_event_id": parentId, "limit": "20"], as: [Event].self, freshness: .list
        )
    }

    /// One market, open or finished. Gamma leaves finished markets out of
    /// this list unless it's asked for them, so ask again before giving up:
    /// a market's result is only on its finished listing.
    public func market(id: String) async throws -> Market? {
        if let open = try await client.get(
            "/markets", query: ["id": id], as: [Market].self, freshness: .list
        ).first { return open }
        return try await client.get(
            "/markets", query: ["id": id, "closed": "true"], as: [Market].self, freshness: .list
        ).first
    }

    /// The Polymarket account that a signing address controls, if any.
    ///
    /// Returns the account wallet (`proxyWallet`), whose type is then read
    /// off its address with `WalletDerivation.classify`. Nil when the address
    /// has no Polymarket profile.
    public func accountWallet(forSigner address: String) async throws -> String? {
        try await publicProfile(address: address)?.proxyWallet
    }

    /// A Polymarket public profile by signer or account-wallet address, or
    /// nil when there is none.
    public func publicProfile(address: String) async throws -> PublicProfile? {
        do {
            return try await client.send(HTTPRequest(
                path: "/public-profile", query: ["address": address]
            ))
        } catch APIError.http(status: 404, _) {
            return nil
        }
    }

    public func markets(conditionIds: [String]) async throws -> [Market] {
        guard !conditionIds.isEmpty else { return [] }
        // Gamma accepts repeated condition_ids parameters; the HTTP client
        // builds one value, so fetch in a small concurrent batch instead.
        let client = client
        let batches = await concurrentMap(Array(conditionIds.prefix(20))) { id in
            (try? await client.get("/markets", query: ["condition_ids": id], as: [Market].self)) ?? []
        }
        return batches.flatMap { $0 }
    }

    /// Settled markets, for the daily paper.
    func settled(_ query: [String: String?]) async throws -> [SettledMarket] {
        try await client.get("/markets", query: query, as: [SettledMarket].self, freshness: .list)
    }

    /// Full-text search across events.
    public func search(_ term: String, limit: Int = 20) async throws -> [Event] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        // `/public-search` is Gamma's search. `/events?title_contains=` used to
        // filter too, but Gamma now ignores that parameter and returns the
        // top events whatever the query.
        struct Response: Decodable { let events: [Event]? }
        let response: Response = try await client.get(
            "/public-search",
            query: [
                "q": trimmed,
                "limit_per_type": String(limit),
                "events_status": "active"
            ],
            as: Response.self,
            freshness: .list
        )
        return response.events ?? []
    }

    /// Every league Polymarket covers, with its full name and icon.
    /// Effectively static: fetched once a session.
    public func sports() async throws -> [SportLeague] {
        try await client.get("/sports", query: [:], as: [SportLeague].self, freshness: .reference)
    }

    public func tags(limit: Int = 60) async throws -> [Tag] {
        try await client.get(
            "/tags",
            query: ["limit": String(limit), "is_carousel": "true"],
            as: [Tag].self,
            freshness: .reference
        )
    }
}

// MARK: - CLOB

/// Prices, books and order management.
///
/// Every request here is `.live`: a cached order book is a wrong order book,
/// and a trade sized against one loses money. (Price history, which may
/// come from cache, moved to the Data API: see `DataService.priceHistory`.)
public actor ClobService {
    private let client: HTTPClient
    private let authenticator: ClobAuthenticator
    private let configuration: PulseConfiguration

    public init(
        authenticator: ClobAuthenticator,
        configuration: PulseConfiguration = .default,
        session: URLSession = NetworkCache.session
    ) {
        self.authenticator = authenticator
        self.configuration = configuration
        self.client = HTTPClient(
            baseURL: PolymarketHost.clob,
            session: session,
            authorizer: authenticator
        )
    }

    // MARK: Public market data

    public func book(tokenId: String) async throws -> OrderBook {
        let fresh = try await client.get("/book", query: ["token_id": tokenId], as: OrderBook.self)
        recentBooks[tokenId] = (fresh, Date())
        if recentBooks.count > 64, let oldest = recentBooks.min(by: { $0.value.at < $1.value.at })?.key {
            recentBooks[oldest] = nil
        }
        return fresh
    }

    /// The last book read for a token, if it is recent: lets a screen show
    /// a quote at once while it fetches a fresh one. Never trade on it.
    public func recentBook(tokenId: String, maxAge: TimeInterval = 30) -> OrderBook? {
        guard let entry = recentBooks[tokenId], Date().timeIntervalSince(entry.at) <= maxAge else { return nil }
        return entry.book
    }

    private var recentBooks: [String: (book: OrderBook, at: Date)] = [:]

    /// Fetches both sides of a binary market concurrently.
    ///
    /// The "no" side is best-effort: a market can legitimately expose only one
    /// token, and failing the whole call because the complement is missing
    /// would blank a screen that has everything it needs.
    public func books(yes: String, no: String?) async throws -> (yes: OrderBook, no: OrderBook?) {
        let yesTask = Task { try await self.book(tokenId: yes) }
        let noTask = no.map { id in Task { try? await self.book(tokenId: id) } }
        let yesBook = try await yesTask.value
        let noBook = await noTask?.value ?? nil
        return (yesBook, noBook)
    }

    public func price(tokenId: String, side: OrderSide) async throws -> Double {
        try await client.get(
            "/price",
            query: ["token_id": tokenId, "side": side.rawValue],
            as: PriceResponse.self
        ).price
    }

    public func midpoint(tokenId: String) async throws -> Double {
        try await client.get("/midpoint", query: ["token_id": tokenId], as: MidpointResponse.self).mid
    }

    public func spread(tokenId: String) async throws -> Double {
        try await client.get("/spread", query: ["token_id": tokenId], as: SpreadResponse.self).spread
    }

    /// Live displayed prices for many outcome tokens at once: token id to
    /// price, by Polymarket's rule (`LivePrice.display`).
    ///
    /// Three batch calls instead of one request per token: midpoints and
    /// spreads together, then last trades for the few books wider than
    /// 10¢. Chunked so no body grows unbounded; a chunk that fails is left
    /// out, so the caller keeps its older figure for those tokens.
    public func quotes(tokenIds: [String]) async -> [String: Double] {
        let unique = Array(Set(tokenIds.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        // Most refreshes fit in one call. Keep at most one batch in flight
        // and stop between batches when a screen goes away.
        var all: [String: Double] = [:]
        for start in stride(from: 0, to: unique.count, by: Self.quoteChunk) {
            guard !Task.isCancelled else { return [:] }
            let end = min(start + Self.quoteChunk, unique.count)
            let part = await quoteChunk(Array(unique[start..<end]))
            all.merge(part) { current, _ in current }
        }
        return all
    }

    /// What a share of each outcome costs to buy right now: token id to the
    /// lowest ask. Polymarket files that under `SELL`, the side resting on
    /// the book.
    public func buyPrices(tokenIds: [String]) async -> [String: Double] {
        let unique = Array(Set(tokenIds.filter { !$0.isEmpty }))
        var all: [String: Double] = [:]
        for start in stride(from: 0, to: unique.count, by: Self.quoteChunk) {
            guard !Task.isCancelled else { return [:] }
            let part = unique[start..<min(start + Self.quoteChunk, unique.count)]
            let body = try? JSONSerialization.data(withJSONObject: part.map { ["token_id": $0, "side": "SELL"] })
            let prices = try? await client.send(HTTPRequest(method: .post, path: "/prices", body: body),
                                                as: [String: [String: LenientDouble]].self)
            for (token, sides) in prices ?? [:] {
                if let ask = sides["SELL"]?.value, ask > 0, ask < 1 { all[token] = ask }
            }
        }
        return all
    }

    static let quoteChunk = 200

    private func quoteChunk(_ tokens: [String]) async -> [String: Double] {
        let body = try? JSONSerialization.data(withJSONObject: tokens.map { ["token_id": $0] })
        async let mids = try? client.send(
            HTTPRequest(method: .post, path: "/midpoints", body: body), as: [String: LenientDouble].self)
        async let spreads = try? client.send(
            HTTPRequest(method: .post, path: "/spreads", body: body), as: [String: LenientDouble].self)
        let (midMap, spreadMap) = await (mids ?? [:], spreads ?? [:])

        // One-sided books can have no midpoint or spread at all.
        let wide = tokens.filter {
            (midMap[$0]?.value ?? 0) <= 0 || (spreadMap[$0]?.value ?? 0) > LivePrice.maxDisplaySpread + 1e-9
        }
        var lasts: [String: Double] = [:]
        if !wide.isEmpty {
            let wideBody = try? JSONSerialization.data(withJSONObject: wide.map { ["token_id": $0] })
            let trades = (try? await client.send(
                HTTPRequest(method: .post, path: "/last-trades-prices", body: wideBody),
                as: [LastTradeQuote].self
            )) ?? []
            for trade in trades { if let price = trade.price.value, price > 0, price <= 1 { lasts[trade.tokenId] = price } }
        }

        var result: [String: Double] = [:]
        for token in tokens {
            if let price = LivePrice.display(mid: midMap[token]?.value, spread: spreadMap[token]?.value,
                                             last: lasts[token]) {
                result[token] = price
            }
        }
        return result
    }

    public func tickSize(tokenId: String) async throws -> Double {
        try await client.get(
            "/tick-size",
            query: ["token_id": tokenId],
            as: TickSizeResponse.self
        ).minimumTickSize
    }

    // MARK: Authenticated

    /// Every live order of the account, across pages.
    ///
    /// `GET /data/orders` answers `{limit, next_cursor, count, data}`; pages
    /// continue until `next_cursor` is `"LTE="` (Polymarket's end marker),
    /// even when a page is short. Capped so a misbehaving cursor can't loop.
    public func openOrders() async throws -> [OpenOrder] {
        var orders: [OpenOrder] = []
        var seen = Set<String>()
        var cursor: String?
        for _ in 0..<20 {
            var query: [String: String?] = [:]
            if let cursor { query["next_cursor"] = cursor }
            let page = try await client.send(
                HTTPRequest(path: "/data/orders", query: query, requiresAuth: true),
                as: OpenOrdersPage.self
            )
            for order in page.data where seen.insert(order.id).inserted { orders.append(order) }
            guard let next = page.nextCursor, !next.isEmpty, next != OpenOrdersPage.end, next != cursor else { break }
            cursor = next
        }
        return orders
    }

    /// Submits a signed order.
    ///
    /// The body is serialized once and reused for both the L2 signature and
    /// the request, because the HMAC covers the exact bytes on the wire.
    public func submit(
        order: PolymarketOrder,
        signature: String,
        orderType: OrderType
    ) async throws -> OrderPlacementResponse {
        guard let credentials = await authenticator.credentials else {
            throw APIError.unauthorized
        }

        let submission = OrderSubmission(
            order: order,
            signature: signature,
            orderType: orderType,
            owner: credentials.apiKey
        )
        let body = try submission.serialized()

        let response: OrderPlacementResponse = try await client.send(
            HTTPRequest(method: .post, path: "/order", body: body, requiresAuth: true),
            as: OrderPlacementResponse.self
        )

        // The CLOB reports business failures inside a 200 response.
        guard response.isAccepted else {
            throw APIError.server(message: response.errorMsg ?? "Order was rejected.")
        }
        return response
    }

    public func cancel(orderId: String) async throws {
        struct CancelBody: Encodable { let orderID: String }
        let body = try JSONEncoder().encode(CancelBody(orderID: orderId))
        _ = try await client.data(
            for: HTTPRequest(method: .delete, path: "/order", body: body, requiresAuth: true)
        )
    }

    /// Refreshes the CLOB's cached balance and allowances for the account,
    /// required after approvals change.
    /// `patience` limits it to one try of that many seconds.
    public func updateBalanceAllowance(signatureType: SignatureType, patience: TimeInterval? = nil) async throws {
        _ = try await client.data(for: HTTPRequest(
            path: "/balance-allowance/update",
            query: ["asset_type": "COLLATERAL", "signature_type": String(signatureType.rawValue)],
            requiresAuth: true, patience: patience
        ))
    }

    /// Refreshes the exchange's view of an outcome-token allowance:
    /// `CONDITIONAL` for CTF positions, `CONDITIONAL-V2` for V2 positions.
    public func updateConditionalAllowance(
        tokenId: String, isProtocolV2: Bool, signatureType: SignatureType, patience: TimeInterval? = nil
    ) async throws {
        _ = try await client.data(for: HTTPRequest(
            path: "/balance-allowance/update",
            query: [
                "asset_type": isProtocolV2 ? "CONDITIONAL-V2" : "CONDITIONAL",
                "token_id": tokenId,
                "signature_type": String(signatureType.rawValue)
            ],
            requiresAuth: true, patience: patience
        ))
    }

    /// Spendable pUSD in the account wallet, in dollars.
    public func collateralBalance(signatureType: SignatureType) async throws -> Double {
        struct Response: Decodable { let balance: String }
        let response: Response = try await client.send(HTTPRequest(
            path: "/balance-allowance",
            query: ["asset_type": "COLLATERAL", "signature_type": String(signatureType.rawValue)],
            requiresAuth: true
        ))
        // pUSD has six decimals.
        return (Double(response.balance) ?? 0) / 1_000_000
    }

    /// The fees a trade on this market will pay: the market's platform fee
    /// (`/clob-markets/{conditionId}`) and the builder's rates
    /// (`/fees/builder-fees/{code}`). Either part falls back to zero if it
    /// can't be read, and the UI labels every fee an estimate.
    public func feeSchedule(conditionId: String?, builderCode: String?) async -> FeeSchedule {
        struct MarketInfo: Decodable {
            struct FeeInfo: Decodable { let r: Double?; let e: Double? }
            let fd: FeeInfo?
        }
        struct BuilderRates: Decodable {
            let builder_maker_fee_rate_bps: Int
            let builder_taker_fee_rate_bps: Int
            let enabled: Bool?
        }
        var schedule = FeeSchedule.none
        if let conditionId,
           let info: MarketInfo = try? await client.send(HTTPRequest(path: "/clob-markets/\(conditionId)", freshness: .list)),
           let fd = info.fd {
            schedule.platformRate = fd.r ?? 0
            schedule.platformExponent = fd.e ?? 1
        }
        if let builderCode, PulseConfiguration.isValidBuilderCode(builderCode),
           let rates: BuilderRates = try? await client.send(HTTPRequest(path: "/fees/builder-fees/\(builderCode)", freshness: .list)),
           rates.enabled != false {
            schedule.builderTakerBps = rates.builder_taker_fee_rate_bps
            schedule.builderMakerBps = rates.builder_maker_fee_rate_bps
        }
        return schedule
    }

    /// Session signers authorized for the authenticated owner's Deposit
    /// Wallet. A newly authorized key is usable only once it appears here.
    public func sessionSigners() async throws -> [SessionSigner] {
        struct Response: Decodable { let signers: [SessionSigner] }
        let response: Response = try await client.send(HTTPRequest(
            path: "/v1/user/session-signers", requiresAuth: true
        ))
        return response.signers
    }

    public func cancelAll() async throws {
        _ = try await client.data(
            for: HTTPRequest(method: .delete, path: "/cancel-all", requiresAuth: true)
        )
    }

    /// Exchanges an L1 wallet signature for L2 API credentials, deriving
    /// existing ones when the wallet already has a key for this nonce.
    public func deriveOrCreateCredentials(
        signer: EthereumSigner,
        nonce: UInt64 = 0
    ) async throws -> ClobCredentials {
        let headers = try await ClobAuthenticator.l1Headers(signer: signer, nonce: nonce)

        // Prefer deriving: creating twice for the same nonce is an error.
        if let existing = try? await client.send(
            HTTPRequest(path: "/auth/derive-api-key", headers: headers),
            as: ClobCredentials.self
        ) {
            return existing
        }

        return try await client.send(
            HTTPRequest(method: .post, path: "/auth/api-key", headers: headers),
            as: ClobCredentials.self
        )
    }
}

// MARK: - Data API v2

/// Positions, activity and portfolio value.
///
/// Also `.live` throughout. A stale balance makes the trade sheet allow an
/// order the wallet cannot fund.
///
/// Note this targets **v2** exclusively: v1 returns HTTP 410.
public actor DataService {
    private let client: HTTPClient

    public init(client: HTTPClient = HTTPClient(baseURL: PolymarketHost.data)) {
        self.client = client
    }

    /// An outcome token's price history for the chart, oldest first.
    ///
    /// The CLOB's `/prices-history` is retired (it answers 410); this is
    /// its replacement. The range is widened for short intervals (see
    /// `PriceHistoryInterval.requestInterval`); fit the result to the range
    /// on screen with `PriceSeries.fitted`. Immutable apart from the newest
    /// point, so it may come from cache briefly.
    ///
    /// The series records a point only when the price moves, so a quiet
    /// market can have none in a short window. Then the week (and failing
    /// that, the full history) is read instead: its last point is the price
    /// that held through the window, which `PriceSeries.fitted` carries
    /// across as a flat line up to the live price. An empty chart would
    /// suggest there is no price at all, which isn't true.
    public func priceHistory(
        tokenId: String,
        interval: PriceHistoryInterval
    ) async throws -> [PricePoint] {
        let points = try await historyPage(tokenId: tokenId, interval: interval)
        guard Self.needsEarlierPoint(points, interval: interval) else { return points }
        for wider in [PriceHistoryInterval.oneWeek, .max] where wider != interval {
            let earlier = (try? await historyPage(tokenId: tokenId, interval: wider)) ?? []
            if !earlier.isEmpty {
                let cutoff = points.first?.t ?? .max
                return (earlier.filter { $0.t < cutoff } + points).sorted { $0.t < $1.t }
            }
        }
        return points
    }

    private func historyPage(tokenId: String, interval: PriceHistoryInterval) async throws -> [PricePoint] {
        let envelope = try await client.get(
            "/v2/prices-history",
            query: Self.priceHistoryQuery(tokenId: tokenId, interval: interval),
            as: DataEnvelope<[PricePoint]>.self,
            freshness: .list
        )
        return (envelope.data ?? []).sorted { $0.t < $1.t }
    }

    /// Whether the page lacks a price at or before the window's start, so the
    /// line would start late or not at all.
    static func needsEarlierPoint(_ points: [PricePoint], interval: PriceHistoryInterval,
                                  now: Date = Date()) -> Bool {
        guard let span = interval.span else { return points.isEmpty }
        guard let first = points.first else { return true }
        return first.t > Int(now.timeIntervalSince1970) - span
    }

    /// The query for `priceHistory`, apart so the parameters are testable.
    static func priceHistoryQuery(
        tokenId: String,
        interval: PriceHistoryInterval
    ) -> [String: String?] {
        [
            "token_id": tokenId,
            "interval": interval.requestInterval.rawValue,
            "bucket_seconds": String(interval.bucketSeconds)
        ]
    }

    /// Combos the wallet holds, or held, with every pick's own state.
    ///
    /// `redeemable` can't be mixed with other statuses, so it is its own call.
    public func combos(user: String, statuses: [ComboPosition.Status]) async throws -> [ComboPosition] {
        var collected: [ComboPosition] = []
        var cursor: String?
        for _ in 0..<5 {
            var query: [String: String?] = [
                "user": user, "limit": "100",
                "status": statuses.map(\.rawValue).joined(separator: ",")
            ]
            if let cursor { query["cursor"] = cursor }
            let page = try await client.get("/v2/positions/combos", query: query,
                                            as: DataEnvelope<[ComboPosition]>.self)
            collected += page.data ?? []
            guard page.pagination?.hasMore == true, let next = page.pagination?.nextCursor else { break }
            cursor = next
        }
        return collected
    }

    public func positions(
        user: String,
        status: PositionStatus = .open,
        limit: Int = 50,
        cursor: String? = nil
    ) async throws -> Page<Position> {
        var query: [String: String?] = [
            "user": user,
            "status": status.rawValue,
            "limit": String(limit)
        ]
        if let cursor { query["cursor"] = cursor }

        let envelope = try await client.get(
            "/v2/positions",
            query: query,
            as: DataEnvelope<[Position]>.self
        )
        return Page(
            items: envelope.data ?? [],
            nextCursor: envelope.pagination?.nextCursor,
            hasMore: envelope.pagination?.hasMore ?? false
        )
    }

    public func activity(
        user: String,
        limit: Int = 50,
        cursor: String? = nil
    ) async throws -> Page<ActivityItem> {
        var query: [String: String?] = ["user": user, "limit": String(limit)]
        if let cursor { query["cursor"] = cursor }

        let envelope = try await client.get(
            "/v2/activity",
            query: query,
            as: DataEnvelope<[ActivityItem]>.self
        )
        return Page(
            items: envelope.data ?? [],
            nextCursor: envelope.pagination?.nextCursor,
            hasMore: envelope.pagination?.hasMore ?? false
        )
    }

    /// Total current value of a wallet's positions.
    public func portfolioValue(user: String) async throws -> Double {
        let envelope = try await client.get(
            "/v2/value",
            query: ["user": user],
            as: DataEnvelope<PortfolioValue>.self
        )
        return envelope.data?.value ?? 0
    }

    public func userStats(user: String) async throws -> UserStats? {
        let envelope = try await client.get(
            "/v2/user-stats",
            query: ["user": user],
            as: DataEnvelope<UserStats>.self
        )
        return envelope.data
    }

    /// Recent public trades on a market.
    public func trades(
        conditionId: String,
        limit: Int = 20,
        cursor: String? = nil
    ) async throws -> Page<MarketTrade> {
        var query: [String: String?] = ["condition": conditionId, "limit": String(limit)]
        if let cursor { query["cursor"] = cursor }

        let envelope = try await client.get(
            "/v2/trades",
            query: query,
            as: DataEnvelope<[MarketTrade]>.self
        )
        return Page(
            items: envelope.data ?? [],
            nextCursor: envelope.pagination?.nextCursor,
            hasMore: envelope.pagination?.hasMore ?? false
        )
    }

    public func holders(conditionId: String, limit: Int = 20) async throws -> [TokenHolders] {
        let envelope = try await client.get(
            "/v2/holders",
            query: ["condition": conditionId, "limit": String(limit)],
            as: DataEnvelope<[TokenHolders]>.self
        )
        return envelope.data ?? []
    }
}
