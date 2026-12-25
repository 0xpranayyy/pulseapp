import Foundation

/// A signed-in account with positions, orders, history and cash, for
/// photographing the screens a simulator otherwise only shows signed out.
///
/// Launched with `-PulseData demo`. The session starts ready to trade on a
/// made-up wallet (`SessionStore.enterDemo`), and only the requests about
/// that wallet are answered here: positions, activity, open orders, value,
/// stats and the exchange balance. Everything else (markets, prices, order
/// books, charts) is Polymarket's live data, and the positions are built on
/// live markets, so opening one, selling it or buying more works against
/// real books. Nothing is ever signed or sent: the session has no key.
///
/// Debug builds only: in Release `isOn` is always false and nothing is
/// installed. `Supporting/screenshots/capture.sh` (`ONLY=demo`) shoots it.
enum DemoAccount {
    static var isOn: Bool { StressData.mode == "demo" }

    static let owner = "0x5e1f0000000000000000000000000000d3e0a11c"
    static let wallet = "0x9a4b00000000000000000000000000000000beef"
    static let sessionKey = "0x7c2d0000000000000000000000000000000c0ffe"
    static let cash = 15.85
}

#if DEBUG
/// Answers the account's requests from `DemoFixtures`; lets the rest through.
final class DemoURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        guard DemoAccount.isOn, let url = request.url else { return false }
        return DemoFixtures.handles(url)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        Task {
            let (status, body) = await DemoFixtures.shared.response(for: url)
            let response = HTTPURLResponse(
                url: url, statusCode: status, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

/// The demo account's holdings, built once from live markets.
actor DemoFixtures {
    static let shared = DemoFixtures()

    static func handles(_ url: URL) -> Bool {
        switch (url.host ?? "", url.path) {
        case ("data-api.polymarket.com", "/v2/positions"), ("data-api.polymarket.com", "/v2/activity"),
             ("data-api.polymarket.com", "/v2/positions/combos"),
             ("data-api.polymarket.com", "/v2/value"), ("data-api.polymarket.com", "/v2/user-stats"),
             ("clob.polymarket.com", "/data/orders"), ("clob.polymarket.com", "/balance-allowance"):
            true
        default:
            false
        }
    }

    /// One outcome of a live market.
    private struct Leg {
        let event: [String: Any]
        let market: [String: Any]
        let index: Int
        let tokens: [String]
        let outcomes: [String]
        let prices: [Double]

        var token: String { tokens[index] }
        var price: Double { prices[index] }
    }

    private var built: (open: [[String: Any]], won: [[String: Any]], lost: [[String: Any]],
                        activity: [[String: Any]], orders: [[String: Any]], value: Double)?

    func response(for url: URL) async -> (Int, Data) {
        let query = Dictionary(
            (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
                .map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { a, _ in a }
        )
        let book = await build()
        switch url.path {
        case "/v2/positions":
            let rows: [[String: Any]] = switch query["status"] ?? "OPEN" {
            case "OPEN": book.open
            case "REDEEMABLE": book.won
            case "REDEEMABLE_LOST": book.lost
            default: []
            }
            return ok(["data": rows, "pagination": ["limit": 100, "has_more": false]])
        case "/v2/positions/combos":
            let statuses = query["status"] ?? ""
            let rows = await combos().filter { statuses.contains($0["demo_status"] as? String ?? "") }
            return ok(["data": rows, "pagination": ["limit": 100, "has_more": false]])
        case "/v2/activity":
            return ok(["data": book.activity, "pagination": ["limit": 50, "has_more": false]])
        case "/v2/value":
            // Polymarket's figure counts the combos held, so this one does.
            let held = await combos().filter { $0["demo_status"] as? String == "PARTIAL" }.reduce(0.0) { sum, combo in
                let chances = (combo["legs"] as? [[String: Any]] ?? []).compactMap { ($0["leg_current_price"] as? NSNumber)?.doubleValue }
                return sum + (combo["current_size"] as? Double ?? 0) * chances.reduce(1, *)
            }
            return ok(["data": ["proxy_wallet": DemoAccount.wallet, "value": book.value + held]])
        case "/v2/user-stats":
            return ok(["data": [
                "proxy_wallet": DemoAccount.wallet, "trades": 23, "biggest_win": 41.20,
                "join_date": Int(Date().timeIntervalSince1970) - 86_400 * 74,
                "all_time_pnl": ["realized_pnl": -0.46, "unrealized_pnl": -22.65,
                                 "volume": 318.40, "trade_count": 23, "fees_paid": 0.82]
            ]])
        case "/data/orders":
            return ok(["limit": 100, "next_cursor": "LTE=", "count": book.orders.count, "data": book.orders])
        case "/balance-allowance":
            return ok(["balance": String(Int(DemoAccount.cash * 1_000_000)), "allowances": [String: String]()])
        default:
            return (404, Data(#"{"error":"demo: no fixture"}"#.utf8))
        }
    }

    private func ok(_ object: Any) -> (Int, Data) {
        (200, (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8))
    }

    // MARK: Combos

    private var builtCombos: [[String: Any]]?

    /// Two combos on real games: one with a pick already right, one that won.
    private func combos() async -> [[String: Any]] {
        if let builtCombos { return builtCombos }
        guard let url = URL(string: "https://gamma-api.polymarket.com/events?active=true&closed=false&tag_slug=games&order=volume24hr&ascending=false&limit=30"),
              let (data, _) = try? await URLSession(configuration: .ephemeral).data(from: url),
              let events = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        var legs: [[String: Any]] = []
        for event in events where legs.count < 5 {
            guard let market = (event["markets"] as? [[String: Any]])?.first(where: {
                $0["sportsMarketType"] as? String == "moneyline" && $0["comboStatus"] as? String == "enabled"
            }), let ids = Self.strings(market["positionIds"]), ids.count == 2,
                let outcomes = Self.strings(market["outcomes"]), outcomes.count == 2,
                let prices = Self.strings(market["outcomePrices"])?.compactMap(Double.init), prices.count == 2,
                prices[0] > 0.05, prices[0] < 0.95 else { continue }
            let side = prices[0] >= 0.5 ? 0 : 1
            legs.append([
                "leg_index": legs.count, "leg_position_id": ids[side], "leg_outcome_index": side,
                "leg_outcome_label": outcomes[side], "leg_status": "OPEN", "leg_current_price": prices[side],
                "market": ["question": market["question"] as? String ?? "", "outcomes": outcomes,
                           "sports_market_type": "moneyline", "slug": market["slug"] as? String ?? "",
                           "event": ["event_title": event["title"] as? String ?? ""]]
            ])
        }
        guard legs.count >= 5 else { return [] }
        func row(_ picks: [[String: Any]], id: String, status: String, shares: Double, paid: Double) -> [String: Any] {
            ["proxy_wallet": DemoAccount.wallet, "combo_condition_id": "0x03" + String(repeating: id, count: 60),
             "combo_position_id": "10\(id)", "outcome_index": 0, "current_size": shares, "gross_entry_cost_usdc": paid,
             "status": status == "REDEEMABLE" ? "RESOLVED_WIN" : status, "demo_status": status,
             "redeemable": status == "REDEEMABLE", "legs": picks]
        }
        func right(_ leg: [String: Any]) -> [String: Any] {
            leg.merging(["leg_status": "RESOLVED_WIN", "leg_current_price": 1]) { _, new in new }
        }
        let made = [
            row([right(legs[0]), legs[1], legs[2]], id: "1", status: "PARTIAL", shares: 29.4, paid: 10),
            row([right(legs[3]), right(legs[4])], id: "2", status: "REDEEMABLE", shares: 13.2, paid: 5)
        ]
        builtCombos = made
        return made
    }

    // MARK: Building

    private func build() async -> (open: [[String: Any]], won: [[String: Any]], lost: [[String: Any]],
                                   activity: [[String: Any]], orders: [[String: Any]], value: Double) {
        if let built { return built }
        let live = await legs(query: "active=true&closed=false&order=volume24hr&ascending=false&limit=50", tradable: true) { $0 > 0.06 && $0 < 0.94 }
        let resolved = await legs(query: "closed=true&order=endDate&ascending=false&limit=40") { $0 > 0.99 }

        // Distinct events, so every row is a different market.
        var seen = Set<String>()
        let picks = live.filter { seen.insert($0.event["id"] as? String ?? "").inserted }
        let now = Int(Date().timeIntervalSince1970)
        var open: [[String: Any]] = []
        var activity: [[String: Any]] = []
        // (shares, paid relative to now): up, down, a long shot, and a holding
        // worth under $1, which can't be sold at market.
        let shapes: [(Double, Double)] = [(10.02, -0.12), (25, 0.18), (40, -0.03), (1.4, 0.05)]
        for (leg, shape) in zip(picks, shapes) {
            let paid = min(max(leg.price + shape.1, 0.02), 0.98)
            let shares = shape.0 < 2 ? (0.8 / max(leg.price, 0.01)).rounded(toPlaces: 2) : shape.0
            open.append(position(leg, shares: shares, paid: paid, mark: leg.price, status: "OPEN"))
            activity.append(trade(leg, side: "BUY", shares: shares, price: paid, at: now - 3_600 * (open.count * 9)))
        }
        var won: [[String: Any]] = []
        var lost: [[String: Any]] = []
        if let win = resolved.first {
            won.append(position(win, shares: 12, paid: 0.41, mark: 1, status: "REDEEMABLE"))
            activity.append(trade(win, side: "BUY", shares: 12, price: 0.41, at: now - 86_400 * 6))
            if win.outcomes.count == 2 {
                let loser = Leg(event: win.event, market: win.market, index: 1 - win.index,
                                tokens: win.tokens, outcomes: win.outcomes, prices: win.prices)
                lost.append(position(loser, shares: 8, paid: 0.37, mark: 0, status: "REDEEMABLE_LOST"))
            }
        }
        if let first = picks.first {
            activity.append(trade(first, side: "SELL", shares: 4, price: first.price + 0.02, at: now - 86_400 * 2))
        }
        // Resting orders: one untouched, one half filled, one sell.
        var orders: [[String: Any]] = []
        for (i, leg) in picks.dropFirst(1).prefix(3).enumerated() {
            let below = (leg.price - 0.05 - Double(i) * 0.02).clamped(0.01, 0.99)
            orders.append([
                "id": "0xdemo\(i)", "status": "LIVE", "market": leg.market["conditionId"] as? String ?? "",
                "asset_id": leg.token, "side": i == 2 ? "SELL" : "BUY",
                "original_size": i == 1 ? "50" : "20", "size_matched": i == 1 ? "24.5" : "0",
                "price": String(format: "%.2f", i == 2 ? (leg.price + 0.06).clamped(0.01, 0.99) : below),
                "outcome": leg.outcomes[leg.index], "created_at": now - 3_600 * (i + 2),
                "expiration": "0", "order_type": "GTC"
            ])
        }
        activity.sort { ($0["timestamp"] as? Int ?? 0) > ($1["timestamp"] as? Int ?? 0) }
        let value = open.reduce(0) { $0 + ($1["current_value"] as? Double ?? 0) }
        let result = (open, won, lost, activity, orders, value)
        // An empty result is a network failure; try again next time.
        if !open.isEmpty { built = result }
        return result
    }

    /// `tradable` keeps only markets that take orders and run for at least
    /// two more days, and skips games: a game can end mid-session, and the
    /// trade screens can't be shown for a market that's stopped trading.
    private func legs(query: String, tradable: Bool = false, keep: (Double) -> Bool) async -> [Leg] {
        guard let url = URL(string: "https://gamma-api.polymarket.com/events?\(query)") else { return [] }
        // A plain session: this one must not loop back into the demo stub.
        let session = URLSession(configuration: .ephemeral)
        guard let (data, _) = try? await session.data(from: url),
              let events = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        var found: [Leg] = []
        for event in events {
            for market in (event["markets"] as? [[String: Any]] ?? []) {
                if tradable, !Self.isOpenForDemo(market) { continue }
                guard let tokens = Self.strings(market["clobTokenIds"]),
                      let outcomes = Self.strings(market["outcomes"]),
                      let prices = Self.strings(market["outcomePrices"])?.compactMap(Double.init),
                      tokens.count == outcomes.count, prices.count == outcomes.count,
                      let index = prices.indices.first(where: { keep(prices[$0]) }) else { continue }
                found.append(Leg(event: event, market: market, index: index,
                                 tokens: tokens, outcomes: outcomes, prices: prices))
                break
            }
        }
        return found
    }

    private static func isOpenForDemo(_ market: [String: Any]) -> Bool {
        func flag(_ key: String) -> Bool? {
            if let value = market[key] as? Bool { return value }
            if let text = market[key] as? String { return text == "true" }
            return nil
        }
        guard flag("acceptingOrders") == true, flag("enableOrderBook") != false,
              flag("closed") != true, market["gameStartTime"] == nil,
              let end = (market["endDate"] as? String).flatMap(Self.date),
              end > Date().addingTimeInterval(2 * 86_400) else { return false }
        return true
    }

    private static func date(_ text: String) -> Date? {
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return full.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    private static func strings(_ value: Any?) -> [String]? {
        if let list = value as? [String] { return list }
        guard let text = value as? String, let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String]
    }

    private func position(_ leg: Leg, shares: Double, paid: Double, mark: Double, status: String) -> [String: Any] {
        let cost = shares * paid, value = shares * mark
        var row: [String: Any] = [
            "proxy_wallet": DemoAccount.wallet, "token_id": leg.token,
            "condition_id": leg.market["conditionId"] as? String ?? "",
            "current_size": shares, "total_size": shares, "avg_price": paid,
            "entry_cost_usdc": cost, "entry_fees_usdc": 0, "total_cost_usdc": cost,
            "current_price": mark, "current_value": value,
            "realized_pnl": 0, "unrealized_pnl": value - cost, "total_pnl": value - cost,
            "percent_pnl": cost > 0 ? (value - cost) / cost * 100 : 0, "percent_realized_pnl": 0,
            "status": status, "redeemable": status.hasPrefix("REDEEMABLE"),
            "mergeable": false, "negative_risk": leg.event["negRisk"] as? Bool ?? false, "archived": false,
            "title": leg.market["question"] as? String ?? "", "slug": leg.market["slug"] as? String ?? "",
            "icon": leg.market["icon"] as? String ?? leg.event["image"] as? String ?? "",
            "event_id": leg.event["id"] as? String ?? "", "event_slug": leg.event["slug"] as? String ?? "",
            "event_title": leg.event["title"] as? String ?? "",
            "outcome": leg.outcomes[leg.index], "outcome_index": leg.index,
            "first_entry_at": Int(Date().timeIntervalSince1970) - 86_400 * 3
        ]
        if let group = leg.market["groupItemTitle"] as? String, !group.isEmpty { row["group_item_title"] = group }
        if leg.outcomes.count == 2 {
            row["opposite_outcome"] = leg.outcomes[1 - leg.index]
            row["opposite_token_id"] = leg.tokens[1 - leg.index]
        }
        if let end = leg.market["endDate"] as? String { row["end_date"] = end }
        return row
    }

    private func trade(_ leg: Leg, side: String, shares: Double, price: Double, at time: Int) -> [String: Any] {
        [
            "proxy_wallet": DemoAccount.wallet, "timestamp": time,
            "condition_id": leg.market["conditionId"] as? String ?? "", "type": "TRADE",
            "size": shares, "usdc_size": shares * price, "price": price,
            "transaction_hash": "0x" + String(repeating: "d3", count: 32),
            "token_id": leg.token, "side": side, "outcome_index": leg.index,
            "title": leg.market["question"] as? String ?? "", "slug": leg.market["slug"] as? String ?? "",
            "icon": leg.market["icon"] as? String ?? leg.event["image"] as? String ?? "",
            "event_slug": leg.event["slug"] as? String ?? "", "outcome": leg.outcomes[leg.index]
        ]
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let scale = pow(10, Double(places))
        return (self * scale).rounded() / scale
    }

    func clamped(_ low: Double, _ high: Double) -> Double { min(max(self, low), high) }
}
#endif
