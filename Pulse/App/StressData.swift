import Foundation
import PulseCore

/// Worst-case data, for trying to break the app before anyone else does.
///
/// Launched with `-PulseData stress`, every Polymarket request is answered
/// from the fixtures below instead of the network: a 200-character
/// question, a 30-outcome market, a title with no spaces, accents, emoji
/// and right-to-left text, odds at 1% and 99%, a billion-dollar volume and
/// a zero one, missing and broken pictures, a 95-point move, a market
/// ending in a minute, games with long team names, triple-digit scores and
/// overtime, an order book with absurd sizes, and a price line that swings
/// end to end. `-PulseData offline` fails every request as if there were no
/// connection.
///
/// Debug builds only: in Release `mode` is always nil and nothing is
/// installed. `Supporting/screenshots/capture.sh` photographs the screens in
/// both modes and at the largest text size.
enum StressData {
    static var mode: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "PulseData")
        #else
        nil
        #endif
    }

    static func install() {
        #if DEBUG
        guard let mode else { return }
        // Demo answers only the account's own requests; the others stub
        // every Polymarket request.
        NetworkCache.interceptors = mode == "demo" ? [DemoURLProtocol.self] : [StressURLProtocol.self]
        #endif
    }
}

#if DEBUG
/// Answers Polymarket requests from `StressFixtures`, or fails them offline.
final class StressURLProtocol: URLProtocol, @unchecked Sendable {
    private static let hosts: Set<String> = [
        "gamma-api.polymarket.com", "clob.polymarket.com", "data-api.polymarket.com"
    ]

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host else { return false }
        return StressData.mode == "offline" || hosts.contains(host)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        if StressData.mode == "offline" {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let (status, body) = StressFixtures.response(for: url)
        let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// The fixtures, as Polymarket's own JSON.
enum StressFixtures {
    static func response(for url: URL) -> (Int, Data) {
        let query = Dictionary(
            (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
                .map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { a, _ in a }
        )
        switch (url.host ?? "", url.path) {
        case ("gamma-api.polymarket.com", "/events"):
            if StressData.mode == "ticket" {
                let question = "Will Bitcoin reach $100,000 this month?"
                return ok([event("ticket", title: question,
                                 markets: [market("demo", question: question, yes: 0.35)],
                                 image: "https://polymarket-upload.s3.us-east-2.amazonaws.com/BTC+fullsize.png",
                                 volume: 420_000, tag: "crypto")])
            }
            if let id = query["id"] { return ok(events.filter { $0["id"] as? String == id }) }
            if query["live"] == "true" { return ok(games) }
            if query["start_time_min"] != nil { return ok(upcoming) }
            if query["tag_slug"] == "15M" { return ok(rounds) }
            if query["start_date_min"] != nil {
                return ok(events.enumerated().map { i, event in
                    event.merging(["startDate": date(in: -3_600 * Double(i * 9 + 1))]) { _, new in new }
                })
            }
            if query["featured"] == "true" { return ok(Array(events.prefix(3))) }
            return ok(events + games)
        case ("gamma-api.polymarket.com", "/markets"):
            let all = (events + games).flatMap { $0["markets"] as? [[String: Any]] ?? [] }
            return ok(all.filter { $0["id"] as? String == query["id"] })
        case ("gamma-api.polymarket.com", "/public-search"):
            return ok(["events": events])
        case ("clob.polymarket.com", "/midpoints"), ("clob.polymarket.com", "/spreads"):
            return ok([String: String]())
        case ("clob.polymarket.com", "/last-trades-prices"):
            return ok([] as [Any])
        case ("clob.polymarket.com", let path) where path.hasPrefix("/clob-markets/"):
            return ok(["fd": ["r": 0, "e": 1]])
        case ("clob.polymarket.com", let path) where path.hasPrefix("/fees/builder-fees/"):
            return ok(["builder_maker_fee_rate_bps": 0, "builder_taker_fee_rate_bps": 0])
        case ("clob.polymarket.com", "/book"):
            return ok(book)
        case ("data-api.polymarket.com", "/v2/prices-history"):
            return ok(["data": history(seed: query["token_id"] ?? "")])
        case (_, let path) where path.hasPrefix("/v1/") || path.contains("positions") || path.contains("activity"):
            return ok([] as [Any])
        default:
            return (500, Data(#"{"error":"stress mode: no fixture"}"#.utf8))
        }
    }

    private static func ok(_ object: Any) -> (Int, Data) {
        (200, (try? JSONSerialization.data(withJSONObject: object)) ?? Data("[]".utf8))
    }

    // MARK: Builders

    nonisolated(unsafe) private static let iso = ISO8601DateFormatter()
    private static func date(in seconds: TimeInterval) -> String {
        iso.string(from: Date().addingTimeInterval(seconds))
    }
    private static func json(_ strings: [String]) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: strings), encoding: .utf8)!
    }

    private static func market(
        _ id: String, question: String, yes: Double, title: String? = nil,
        dayChange: Double = 0, volume: Double = 1_000, endsIn: TimeInterval = 86_400 * 30,
        sportsType: String? = nil, outcomes: [String] = ["Yes", "No"]
    ) -> [String: Any] {
        var m: [String: Any] = [
            "id": id, "question": question, "conditionId": "0x" + String(repeating: "ab", count: 32),
            "slug": "stress-\(id)",
            "outcomes": json(outcomes),
            "outcomePrices": json([String(format: "%.4f", yes), String(format: "%.4f", 1 - yes)]),
            "clobTokenIds": json(["\(id)1", "\(id)2"]),
            "active": true, "closed": false, "acceptingOrders": true, "enableOrderBook": true,
            "endDate": date(in: endsIn),
            "volume": volume, "volumeNum": volume, "volume24hr": volume / 3,
            "liquidity": volume / 10, "liquidityNum": volume / 10,
            "bestBid": max(0.001, yes - 0.005), "bestAsk": min(0.999, yes + 0.005), "spread": 0.01,
            "lastTradePrice": yes, "oneDayPriceChange": dayChange,
            "orderPriceMinTickSize": 0.001, "orderMinSize": 5
        ]
        if let title { m["groupItemTitle"] = title }
        if let sportsType { m["sportsMarketType"] = sportsType }
        if sportsType != nil {
            m["comboStatus"] = "enabled"
            m["positionIds"] = ["\(m["id"] ?? "")1", "\(m["id"] ?? "")2"]
        }
        return m
    }

    private static func event(
        _ id: String, title: String, markets: [[String: Any]], image: String? = nil,
        volume: Double, endsIn: TimeInterval = 86_400 * 30, tag: String = "politics",
        extra: [String: Any] = [:]
    ) -> [String: Any] {
        var e: [String: Any] = [
            "id": id, "slug": "stress-\(id)", "title": title,
            "description": String(repeating: "This market resolves according to an unusually long and winding rule that keeps going well past where anyone would stop reading. ", count: 12),
            "endDate": date(in: endsIn), "active": true, "closed": false, "archived": false,
            "volume": volume, "volume24hr": volume / 4, "liquidity": volume / 20,
            "negRisk": markets.count > 1, "markets": markets,
            "tags": [["id": tag, "label": tag.capitalized, "slug": tag]]
        ]
        if let image { e["image"] = image; e["icon"] = image }
        for (key, value) in extra { e[key] = value }
        return e
    }

    // MARK: Fixtures

    private static let longQuestion = "Will the combined market capitalisation of every publicly traded company headquartered in a country whose name begins with a vowel exceed the GDP of the next forty economies by the end of the decade?"

    private static let manyNames = [
        "Alexandria Ocasio-Cortez", "Bartholomew Featherstonehaugh-Smythe", "Chen", "Dorothea Ngozi Okonkwo-Adeyemi",
        "Émilie du Châtelet-Lomont", "Fitzwilliam", "Guðrún Ósk Sigurðardóttir", "Hiroshi Yamamoto",
        "Isabella Montgomery-Wellington III", "José María Fernández de la Cruz", "Kwame", "Lorenzo",
        "Maximilian Alexander von Habsburg-Lothringen", "Nur", "Oluwaseun", "Priyanka Chandrasekhar",
        "Quentin", "Rasmus", "Siobhán Ní Bhriain", "Theodora", "Ulrich", "Valentina", "Wiremu",
        "Xochitl", "Yevgeny Aleksandrovich Konstantinopolsky", "Zoë", "Other", "Nobody", "Someone else entirely", "Abstain"
    ]

    nonisolated(unsafe) static let events: [[String: Any]] = {
        var list: [[String: Any]] = []
        // Thirty outcomes, a 200-character question, a billion in volume, no picture.
        let shares = manyNames.indices.map { i in i == 0 ? 0.62 : max(0.001, 0.3 / pow(1.35, Double(i))) }
        list.append(event(
            "s1", title: longQuestion,
            markets: manyNames.enumerated().map { i, name in
                market("s1m\(i)", question: "Will \(name) win?", yes: shares[i], title: name,
                       dayChange: i == 1 ? -0.18 : (i == 2 ? 0.27 : 0), volume: 41_234_567)
            },
            volume: 1_234_567_890
        ))
        // No spaces anywhere: the worst case for wrapping.
        list.append(event(
            "s2", title: "Supercalifragilisticexpialidociousantidisestablishmentarianismpneumonoultramicroscopicsilicovolcanoconiosis?",
            markets: [market("s2m", question: "Long word?", yes: 0.01, dayChange: -0.95, volume: 812_000)],
            image: "https://example.invalid/broken.png", volume: 812_000
        ))
        // Accents, emoji and right-to-left text.
        list.append(event(
            "s3", title: "Will Zürich's Ølstykke-Stenløse 🇩🇰 beat «القاهرة» and 東京 in the Ñandú Cup? 🏆🔥",
            markets: [market("s3m", question: "Ñandú?", yes: 0.99, dayChange: 0.95, volume: 99_999_999)],
            volume: 99_999_999, tag: "sports"
        ))
        // Ends in a minute.
        list.append(event(
            "s4", title: "Ends in a minute?",
            markets: [market("s4m", question: "Ends in a minute?", yes: 0.5, dayChange: 0.04, volume: 25_000, endsIn: 60)],
            volume: 25_000, endsIn: 60, tag: "crypto"
        ))
        // Nothing traded.
        list.append(event(
            "s5", title: "A market nobody has traded",
            markets: [market("s5m", question: "Anyone?", yes: 0.5, volume: 0)],
            volume: 0, tag: "culture"
        ))
        // Two outcomes, named, both mid-range.
        list.append(event(
            "s6", title: "Short",
            markets: [
                market("s6a", question: "A?", yes: 0.501, title: "A", dayChange: 0.12, volume: 12_345),
                market("s6b", question: "B?", yes: 0.499, title: "B", dayChange: -0.12, volume: 12_345)
            ],
            volume: 24_690
        ))
        return list
    }()

    nonisolated(unsafe) static let games: [[String: Any]] = {
        let longTeams: [[String: Any]] = [
            ["name": "Borussia Mönchengladbach Fußball-Club Nordrhein-Westfalen", "abbreviation": "bmg", "league": "bun", "ordering": "home"],
            ["name": "Wolverhampton Wanderers Football Club", "alias": "Wolverhampton Wanderers", "abbreviation": "wol", "league": "epl", "ordering": "away"]
        ]
        return [
            event("g1", title: "Borussia Mönchengladbach vs. Wolverhampton Wanderers",
                  markets: [market("g1m", question: "Who wins?", yes: 0.93,
                                   sportsType: "moneyline",
                                   outcomes: ["Borussia Mönchengladbach Fußball-Club Nordrhein-Westfalen", "Wolverhampton Wanderers"])],
                  volume: 5_400_000, tag: "sports",
                  extra: ["live": true, "ended": false, "score": "123-118", "period": "OT2", "elapsed": "120",
                          "gameId": 9001, "teams": longTeams]),
            event("g2", title: "Team Liquid vs. Natus Vincere",
                  markets: [market("g2m", question: "Who wins?", yes: 0.5, sportsType: "moneyline",
                                   outcomes: ["Team Liquid", "Natus Vincere"])],
                  volume: 3_000, tag: "esports",
                  extra: ["live": true, "ended": false, "score": "25-12|1-0|Bo3", "period": "2/3",
                          "gameId": 9002,
                          "teams": [["name": "Team Liquid", "ordering": "home"], ["name": "Natus Vincere", "abbreviation": "navi", "ordering": "away"]]])
        ]
    }()

    /// Games to come: a draw between two long names in one colour with no
    /// logos, and an even game with no colours at all.
    nonisolated(unsafe) static let upcoming: [[String: Any]] = {
        let long = "Lokomotive Leipzig-Probstheida Traditionsverein", other = "Sint-Truidense Voetbalvereniging"
        return [
            event("u1", title: "\(long) vs. \(other)",
                  markets: [
                      market("u1a", question: "Will \(long) win?", yes: 0.13, title: long, sportsType: "moneyline"),
                      market("u1d", question: "Will it end in a draw?", yes: 0.31, title: "Draw", sportsType: "moneyline"),
                      market("u1b", question: "Will \(other) win?", yes: 0.56, title: other, sportsType: "moneyline")
                  ],
                  volume: 8_000_000, tag: "soccer",
                  extra: ["gameId": 9101, "startTime": date(in: 5_400),
                          "teams": [["name": long, "league": "bun", "color": "#FFE600", "ordering": "home"],
                                    ["name": other, "league": "bun", "color": "#FFE600", "ordering": "away"]]]),
            event("u2", title: "A vs. B",
                  markets: [market("u2m", question: "Who wins?", yes: 0.5, sportsType: "moneyline", outcomes: ["A", "B"])],
                  volume: 900, tag: "tennis",
                  extra: ["gameId": 9102, "startTime": date(in: 86_400),
                          "teams": [["name": "A", "ordering": "home"], ["name": "B", "ordering": "away"]]])
        ]
    }()

    /// One up-or-down window nearly certain, with minutes to go.
    nonisolated(unsafe) static let rounds: [[String: Any]] = [
        event("r1", title: "Bitcoin Up or Down - 15 minutes",
              markets: [market("r1m", question: "Bitcoin up or down?", yes: 0.99, endsIn: 400, outcomes: ["Up", "Down"])],
              volume: 50_000, endsIn: 400, tag: "crypto", extra: ["startTime": date(in: -500)])
    ]

    /// Absurd sizes on both sides, prices at the edges.
    nonisolated(unsafe) static let book: [String: Any] = [
        "bids": (1...12).map { i in ["price": String(format: "%.3f", 0.62 - Double(i) * 0.01), "size": String(9_999_999.99 / Double(i))] },
        "asks": (1...12).map { i in ["price": String(format: "%.3f", 0.62 + Double(i) * 0.01), "size": String(0.01 * Double(i))] }
    ]

    /// A line that swings from 1% to 99% and back, every hour for a month.
    /// A month of hourly prices swinging 1–99%, out of phase per token,
    /// so a chart of several outcomes draws lines that cross everywhere.
    static func history(seed: String) -> [[String: Any]] {
        let now = Int(Date().timeIntervalSince1970)
        let phase = Double(seed.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % 360) / 57.3
        return (0..<720).map { i in
            let t = now - (720 - i) * 3_600
            let p = 0.5 + 0.49 * sin(Double(i) / 9 + phase) * (i % 97 == 0 ? -1 : 1)
            return ["t": t, "p": (p * 1000).rounded() / 1000]
        }
    }
}
#endif
