import XCTest
@testable import PulseCore

/// The match cards and tabs on Home, on events shaped like Gamma's real
/// responses of 2026-12-24.
final class HomeMatchesTests: XCTestCase {
    private let now = PolyDate.parse("2026-12-24T16:46:00Z")!
    private var dubai: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Dubai")!; return c
    }

    private func decode(_ json: String) throws -> Event { try JSONDecoder().decode(Event.self, from: Data(json.utf8)) }

    private func game(_ id: String, _ a: String = "Texans", _ b: String = "Eagles", p: Double = 0.6,
                      volume: Double = 1_000, start: String = "2026-12-25T01:15:00Z", live: Bool = false,
                      extra: String = "") throws -> Event {
        try decode("""
        {"id": "\(id)", "title": "\(a) vs. \(b)", "gameId": \(abs(id.hashValue % 1_000_000)), "volume24hr": \(volume),
         "live": \(live), "ended": false, "startTime": "\(start)", "startDate": "2026-12-10T05:15:13Z",
         "teams": [{"name": "\(a)", "color": "#2144A2"}, {"name": "\(b)", "color": "#008282"}], \(extra)
         "markets": [{"id": "\(id)m", "question": "Who?", "outcomes": "[\\"\(a)\\", \\"\(b)\\"]",
           "outcomePrices": "[\\"\(p)\\", \\"\(1 - p)\\"]", "active": true, "closed": false,
           "sportsMarketType": "moneyline"}]}
        """)
    }

    private func question(_ id: String, title: String = "Will it?", yes: Double = 0.4, volume: Double = 5_000,
                          listed: String = "2026-12-23T10:00:00Z", tags: [String] = ["politics"]) throws -> Event {
        try decode("""
        {"id": "\(id)", "title": "\(title)", "startDate": "\(listed)", "endDate": "2027-04-01T00:00:00Z", "volume": \(volume),
         "tags": [\(tags.map { "{\"id\": \"\($0)\", \"slug\": \"\($0)\"}" }.joined(separator: ","))],
         "markets": [{"id": "\(id)m", "question": "Q", "outcomes": "[\\"Yes\\", \\"No\\"]",
           "outcomePrices": "[\\"\(yes)\\", \\"\(1 - yes)\\"]", "active": true, "closed": false}]}
        """)
    }

    // MARK: Matches

    func testLiveGamesLeadThenTheMostTraded() throws {
        let cards = HomeFeed.matches(
            live: [try game("over", p: 0.99, volume: 900, live: true), try game("on", p: 0.46, volume: 50, live: true)],
            upcoming: [try game("small", volume: 10), try game("fight", volume: 1_692_460, start: "2026-12-24T18:30:00Z"),
                       try game("started", volume: 9_999_999, start: "2026-12-24T16:00:00Z")],
            now: now)
        XCTAssertEqual(cards.map(\.id), ["on", "fight", "small"])
    }

    func testAnAlmostFinishedGameOnlyShowsAlone() throws {
        let done = try game("over", p: 0.99, live: true)
        XCTAssertEqual(HomeFeed.matches(live: [done], upcoming: [], now: now).map(\.id), ["over"])
        XCTAssertTrue(HomeFeed.matches(live: [], upcoming: [], now: now).isEmpty)
    }

    func testARefreshKeepsTheOrderOnScreen() throws {
        let a = try game("a"), b = try game("b"), c = try game("c")
        XCTAssertEqual(HomeFeed.steady([a, b], [b, a]).map(\.id), ["a", "b"])
        XCTAssertEqual(HomeFeed.steady([a, b], [c, a]).map(\.id), ["c", "a"])
    }

    func testOnePriceQuestionPerCoin() throws {
        let tags = ["crypto", "crypto-prices"]
        let events = [try question("y", title: "What price will Bitcoin hit in 2026?", tags: tags),
                      try question("e", title: "What price will Ethereum hit in 2026?", tags: tags),
                      try question("m", title: "What price will Bitcoin hit in December?", tags: tags),
                      try question("s", title: "Will Satoshi move any Bitcoin?", tags: ["crypto"])]
        XCTAssertEqual(HomeFeed.onePricePerCoin(events).map(\.id), ["y", "e", "s"])
    }

    func testLimits() throws {
        let live = try (0..<7).map { try game("l\($0)", live: true) }
        let soon = try (0..<20).map { try game("s\($0)") }
        let cards = HomeFeed.matches(live: live, upcoming: soon, now: now)
        XCTAssertEqual(cards.count, 8)
        XCTAssertEqual(cards.filter(\.isLiveGame).count, 4)
    }

    func testFixturesGroupByTheReadersDay() throws {
        // 01:15 UTC on the 25th is 5:15 AM in Dubai; 19:30 UTC on the 24th is still tonight.
        let days = HomeFeed.fixtures([try game("nfl"), try game("cfb", start: "2026-12-24T19:30:00Z"),
                                      try game("box", start: "2026-12-24T18:30:00Z")], now: now, calendar: dubai)
        XCTAssertEqual(days.map { $0.games.map(\.id) }, [["box", "cfb"], ["nfl"]])
        XCTAssertEqual(MatchDay(days[0].games[0].gameStart!, now: now, calendar: dubai), .tonight)
        XCTAssertEqual(MatchDay(days[1].games[0].gameStart!, now: now, calendar: dubai), .tomorrow)
        XCTAssertEqual(MatchDay(now.addingTimeInterval(3 * 86_400), now: now, calendar: dubai), .later)
        XCTAssertEqual(MatchDay(PolyDate.parse("2026-12-24T09:00:00Z")!, now: now, calendar: dubai), .today)
    }

    func testListingDateIsNeverTheKickOff() throws {
        let event = try decode(#"{"id": "1", "title": "A vs B", "startDate": "2026-12-10T05:15:13Z"}"#)
        XCTAssertNil(event.gameStart)
    }

    func testScores() throws {
        XCTAssertEqual(try game("cs", live: true, extra: #""score": "25-12|1-0|Bo3","#).matchScore, "1–0")
        XCTAssertEqual(try game("t", live: true, extra: #""score": "3-6, 4-5", "tags": [{"id": "1", "slug": "tennis"}],"#).matchScore, "4–5")
        XCTAssertNil(try game("n", live: true).matchScore)
    }

    // MARK: New

    func testNewestLeavesOutRoundsGamesAndUntraded() throws {
        let events = [try question("old", listed: "2026-12-21T10:00:00Z"), try question("fresh"),
                      try question("daily", tags: ["crypto", "recurring"]), try question("quiet", volume: 20),
                      try question("done", yes: 0.995), try game("g")]
        XCTAssertEqual(HomeFeed.newest(events, now: now).map(\.id), ["fresh", "old"])
    }

    func testNewLeadIsTheBusiestOpenQuestion() throws {
        let events = [try question("sure", yes: 0.97, volume: 90_000), try question("a", volume: 9_000), try question("b", volume: 4_000)]
        XCTAssertEqual(HomeFeed.newLead(events)?.id, "a")
        XCTAssertNil(HomeFeed.newLead([]))
    }

    // MARK: Crypto

    private func round(_ coin: String, _ start: String, _ end: String) throws -> Event {
        try decode("""
        {"id": "\(coin)\(start)", "title": "\(coin) Up or Down - December 24", "startTime": "\(start)", "endDate": "\(end)",
         "markets": [{"id": "\(coin)\(end)", "outcomes": "[\\"Up\\", \\"Down\\"]", "outcomePrices": "[\\"0.48\\", \\"0.52\\"]",
         "active": true, "closed": false}]}
        """)
    }

    func testUpDownSkipsAWindowAboutToClose() throws {
        let rounds = [try round("Solana", "2026-12-24T16:45:00Z", "2026-12-24T17:00:00Z"),
                      try round("Gold", "2026-12-24T16:45:00Z", "2026-12-24T17:00:00Z"),
                      try round("Bitcoin", "2026-12-24T17:00:00Z", "2026-12-24T17:15:00Z"),
                      try round("Bitcoin", "2026-12-24T16:45:00Z", "2026-12-24T17:00:00Z")]
        let early = HomeFeed.upDown(rounds, now: now)
        XCTAssertEqual(early.map(\.coin), ["Bitcoin", "Solana"])
        XCTAssertEqual(early[0].opens, PolyDate.parse("2026-12-24T16:45:00Z"))
        let late = HomeFeed.upDown(rounds, now: PolyDate.parse("2026-12-24T16:59:00Z")!)
        XCTAssertEqual(late.map(\.coin), ["Bitcoin"])
        XCTAssertEqual(late[0].opens, PolyDate.parse("2026-12-24T17:00:00Z"))
    }

    func testLadderKeepsTheNearestOpenStrikesInPriceOrder() throws {
        let strikes = [("↑ 100,000", 0.004), ("↑ 55,000", 0.22), ("↑ 60,000", 0.05), ("↑ 50,000", 0.93), ("↑ 52,500", 0.49),
                       ("↓ 45,000", 0.24), ("↓ 42,500", 0.10), ("↓ 40,000", 0.04), ("↑ 48,000", 0.999)]
        let markets = strikes.enumerated().map { i, s in
            #"{"id": "\#(i)", "groupItemTitle": "\#(s.0)", "outcomes": "[\"Yes\", \"No\"]", "outcomePrices": "[\"\#(s.1)\", \"\#(1 - s.1)\"]", "active": true, "closed": false}"#
        }.joined(separator: ",")
        let event = try decode(#"{"id": "b", "title": "What price will Bitcoin hit in December?", "markets": [\#(markets)]}"#)
        XCTAssertEqual(event.ladder().map(\.strike), ["55,000", "52,500", "50,000", "45,000", "42,500"])
        XCTAssertEqual(event.ladder().map(\.rises), [true, true, true, false, false])
        XCTAssertTrue(try question("q").ladder().isEmpty)
        XCTAssertEqual(event.ladderTitle, "Bitcoin in December")
        XCTAssertEqual(try question("q", title: "Is it?").ladderTitle, "Is it?")
        let year = try decode(#"{"id": "y", "title": "What price will Bitcoin hit in 2026?", "markets": [\#(markets)]}"#)
        XCTAssertEqual(HomeFeed.ladderEvent([year, event], now: now)?.id, "b")
        XCTAssertEqual(HomeFeed.ladderEvent([year, event], now: now.addingTimeInterval(20 * 86_400))?.id, "y")
    }

    // MARK: Colours

    func testEveryPairCarriesWhiteTextAndTellsApart() {
        let real = ["#2144A2", "#008282", "#773C3C", "#107050", "#0080C0", "#8040A0", "#E04000", "#6080A0", "#E08020",
                    "#c02121", "#aa1818", "#00A040", "#c4ab1c", "#FFFFFF", "#000000", "#414141", "#e7bd5a", "#28397f", "nonsense", nil]
        for a in real {
            for b in real {
                let pair = MatchTones.pair(a, b)
                XCTAssertNotEqual(pair.first, pair.second, "\(a ?? "-") \(b ?? "-")")
                XCTAssertGreaterThanOrEqual(MatchTones.whiteContrast(on: pair.first), 4.5, "\(a ?? "-")")
                XCTAssertGreaterThanOrEqual(MatchTones.whiteContrast(on: pair.second), 4.5, "\(b ?? "-")")
            }
        }
    }

    func testAlikeColoursAndMissingOnes() {
        XCTAssertEqual(MatchTones.pair("#c02121", "#aa1818").second, MatchTones.slate)
        XCTAssertEqual(MatchTones.pair(nil, nil).first, MatchTones.house)
        XCTAssertNotEqual(MatchTones.pair("#2144A2", "#008282").second, MatchTones.slate)
    }

    func testTeamColourDecodes() throws {
        XCTAssertEqual(try game("x").teams?.map(\.color), ["#2144A2", "#008282"])
    }
}
