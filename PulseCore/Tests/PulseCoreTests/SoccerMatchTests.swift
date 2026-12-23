import XCTest
@testable import PulseCore

final class SoccerMatchTests: XCTestCase {
    // MARK: Sports feed

    func testParsesAFeedUpdate() {
        let json = #"{"slug":"mci-liv-2025-02-03","live":true,"ended":false,"score":"1-0","period":"1H","elapsed":"32:15","last_update":"2025-02-03T19:50:16.939Z"}"#
        let results = SportResult.parse(Data(json.utf8))
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].score, "1-0")
        XCTAssertEqual(results[0].period, "1H")
        XCTAssertEqual(results[0].live, true)
    }

    func testIgnoresPingsAndJunk() {
        XCTAssertTrue(SportResult.parse(Data("ping".utf8)).isEmpty)
        XCTAssertTrue(SportResult.parse(Data(#"{"type":"hello"}"#.utf8)).isEmpty)
    }

    func testMatchesEventSlugsWithOrWithoutLeagueAndSuffix() {
        let feed = SportResult(slug: "eve-mac-2026-12-29")
        XCTAssertTrue(feed.matches(eventSlug: "epl-eve-mac-2026-12-29"))
        XCTAssertTrue(feed.matches(eventSlug: "epl-eve-mac-2026-12-29-exact-score"))
        XCTAssertTrue(SportResult(slug: "epl-eve-mac-2026-12-29").matches(eventSlug: "epl-eve-mac-2026-12-29"))
        // Another game, another day, or a team code that merely ends the same.
        XCTAssertFalse(feed.matches(eventSlug: "epl-eve-mac-2026-12-30"))
        XCTAssertFalse(feed.matches(eventSlug: "epl-eve-ars-2026-12-29"))
        XCTAssertFalse(SportResult(slug: "ve-mac-2026-12-29").matches(eventSlug: "epl-eve-mac-2026-12-29"))
        XCTAssertFalse(feed.matches(eventSlug: "will-it-rain"))
    }

    func testMatchesByGameIdWhenTheFeedSendsNoSlug() {
        let json = #"{"gameId":1885399,"leagueAbbreviation":"cs2","score":"000-000|0-0|Bo1","period":"1/1","live":true,"ended":false}"#
        let result = SportResult.parse(Data(json.utf8)).first
        XCTAssertEqual(result?.gameId, 1885399)
        XCTAssertEqual(result?.matches(eventSlug: "cs2-ww-y27-2026-12-23", gameId: 1885399), true)
        XCTAssertEqual(result?.matches(eventSlug: "cs2-ww-y27-2026-12-23", gameId: 7), false)
        // Neither slug nor game: not a result.
        XCTAssertTrue(SportResult.parse(Data(#"{"score":"1-0"}"#.utf8)).isEmpty)
    }

    // MARK: Score and clock

    func testReadsScores() {
        XCTAssertEqual(MatchScore("2-1"), MatchScore(home: 2, away: 1))
        XCTAssertEqual(MatchScore(" 0 - 3 "), MatchScore(home: 0, away: 3))
        XCTAssertNil(MatchScore("1-6, 0-0"))
        XCTAssertNil(MatchScore(nil))
    }

    func testFindsGoalsBetweenReadings() {
        XCTAssertEqual(MatchScore.goals(from: MatchScore("0-0"), to: MatchScore("1-0")!), [.home])
        XCTAssertEqual(MatchScore.goals(from: MatchScore("1-0"), to: MatchScore("2-1")!), [.home, .away])
        // First reading, or a goal ruled out: nothing to celebrate.
        XCTAssertEqual(MatchScore.goals(from: nil, to: MatchScore("1-0")!), [])
        XCTAssertEqual(MatchScore.goals(from: MatchScore("2-0"), to: MatchScore("1-0")!), [])
    }

    func testMinuteOfPlay() {
        XCTAssertEqual(MatchClock.minute(period: "1H", elapsed: "32:15"), 32.25)
        XCTAssertEqual(MatchClock.minute(period: "2H", elapsed: "68"), 68)
        XCTAssertEqual(MatchClock.minute(period: "2H", elapsed: "12:00"), 57)
        XCTAssertEqual(MatchClock.minute(period: "1H", elapsed: "45+2"), 47)
        XCTAssertEqual(MatchClock.minute(period: "HT", elapsed: ""), 45)
        XCTAssertEqual(MatchClock.minute(period: "FT", elapsed: nil), 90)
        XCTAssertNil(MatchClock.minute(period: nil, elapsed: nil))
        XCTAssertTrue(MatchClock.isRunning(period: "2H"))
        XCTAssertFalse(MatchClock.isRunning(period: "HT"))
        XCTAssertFalse(MatchClock.isRunning(period: "FT"))
    }

    // MARK: Three-way lines

    private func event() throws -> Event {
        let json = #"""
        {"id":"1","slug":"epl-eve-mac-2026-12-29","gameId":90114243,
         "teams":[{"name":"Everton FC","abbreviation":"eve"},{"name":"Manchester City FC","abbreviation":"mac"}],
         "markets":[
          {"id":"a","sportsMarketType":"moneyline","groupItemTitle":"Everton FC","clobTokenIds":"[\"h1\",\"h0\"]","outcomes":"[\"Yes\",\"No\"]"},
          {"id":"b","sportsMarketType":"moneyline","groupItemTitle":"Draw (Everton FC vs. Manchester City FC)","clobTokenIds":"[\"d1\",\"d0\"]","outcomes":"[\"Yes\",\"No\"]"},
          {"id":"c","sportsMarketType":"moneyline","groupItemTitle":"Manchester City FC","clobTokenIds":"[\"a1\",\"a0\"]","outcomes":"[\"Yes\",\"No\"]"},
          {"id":"d","sportsMarketType":"totals","groupItemTitle":"O/U 2.5","clobTokenIds":"[\"t1\",\"t0\"]","outcomes":"[\"Over\",\"Under\"]"}
         ]}
        """#
        return try JSONDecoder().decode(Event.self, from: Data(json.utf8))
    }

    func testPairsTheMoneylineWithTheTeams() throws {
        let lines = try XCTUnwrap(ThreeWayLines(event: try event()))
        XCTAssertEqual(lines.home.id, "a")
        XCTAssertEqual(lines.draw.id, "b")
        XCTAssertEqual(lines.away.id, "c")
        XCTAssertEqual(lines.yesTokens, ["h1", "d1", "a1"])
    }

    func testTradesBackASide() throws {
        let lines = try XCTUnwrap(ThreeWayLines(event: try event()))
        XCTAssertEqual(lines.backing(token: "h1", side: .buy), .home)
        XCTAssertEqual(lines.backing(token: "h1", side: .sell), .away)
        XCTAssertEqual(lines.backing(token: "h0", side: .buy), .away)
        XCTAssertEqual(lines.backing(token: "a1", side: .buy), .away)
        XCTAssertEqual(lines.backing(token: "a0", side: .buy), .home)
        XCTAssertEqual(lines.backing(token: "d1", side: .sell), .draw)
        XCTAssertNil(lines.backing(token: "t1", side: .buy))
    }

    func testNoLinesWithoutAllThree() throws {
        let json = #"{"id":"2","teams":[{"name":"A"},{"name":"B"}],"markets":[{"id":"a","sportsMarketType":"moneyline","groupItemTitle":"A"}]}"#
        let event = try JSONDecoder().decode(Event.self, from: Data(json.utf8))
        XCTAssertNil(ThreeWayLines(event: event))
    }
}
