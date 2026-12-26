import XCTest
@testable import PulseCore

/// Live games as Gamma sent them on 2026-12-19: a J1 League match (three
/// Yes/No moneylines), an ITF tennis match and a Dota 2 series (one
/// moneyline with the two sides as outcomes).
final class GamesTests: XCTestCase {

    private func event(_ json: String) throws -> Event {
        try JSONDecoder().decode(Event.self, from: Data(json.utf8))
    }

    private let soccer = """
    {"id": "1", "title": "Nagoya Grampus vs. Sanfrecce Hiroshima", "live": true, "ended": false,
     "score": "0-4", "period": "2H", "elapsed": "58", "gameId": 1,
     "tags": [{"id": "1", "slug": "sports"}, {"id": "2", "slug": "games"}, {"id": "3", "slug": "soccer"}],
     "teams": [{"name": "Nagoya Grampus", "alias": "Nagoya Grampus", "abbreviation": "ngr", "league": "jap"},
               {"name": "Sanfrecce Hiroshima", "abbreviation": "san", "league": "jap"}],
     "markets": [
       {"id": "a", "question": "Will Nagoya Grampus win on 2026-12-19?", "groupItemTitle": "Nagoya Grampus",
        "outcomes": "[\\"Yes\\", \\"No\\"]", "outcomePrices": "[\\"0.0005\\", \\"0.9995\\"]", "sportsMarketType": "moneyline"},
       {"id": "c", "question": "Will Sanfrecce Hiroshima win on 2026-12-19?", "groupItemTitle": "Sanfrecce Hiroshima",
        "outcomes": "[\\"Yes\\", \\"No\\"]", "outcomePrices": "[\\"0.9955\\", \\"0.0045\\"]", "sportsMarketType": "moneyline"},
       {"id": "b", "question": "Will Nagoya Grampus vs. Sanfrecce Hiroshima end in a draw?",
        "groupItemTitle": "Draw (Nagoya Grampus vs. Sanfrecce Hiroshima)",
        "outcomes": "[\\"Yes\\", \\"No\\"]", "outcomePrices": "[\\"0.005\\", \\"0.995\\"]", "sportsMarketType": "moneyline"},
       {"id": "d", "question": "O/U 4.5", "outcomes": "[\\"Over\\", \\"Under\\"]",
        "outcomePrices": "[\\"0.4\\", \\"0.6\\"]", "sportsMarketType": "totals"}]}
    """

    private let tennis = """
    {"id": "2", "title": "M15 Singapore: Maximilian Marterer vs Pierre Yves Bailly", "live": true,
     "score": "3-6, 6-4, 5-5", "period": "S3",
     "tags": [{"id": "9", "slug": "tennis"}, {"id": "1", "slug": "sports"}],
     "teams": [{"name": "Maximilian Marterer", "abbreviation": "marter1", "league": "itf"},
               {"name": "Pierre Yves Bailly", "abbreviation": "bailly1", "league": "itf"}],
     "markets": [{"id": "t", "question": "M15 Singapore", "sportsMarketType": "moneyline",
       "outcomes": "[\\"Pierre Yves Bailly\\", \\"Maximilian Marterer\\"]",
       "outcomePrices": "[\\"0.315\\", \\"0.685\\"]"}]}
    """

    private let dota = """
    {"id": "3", "title": "Dota 2: Mongolia vs Belarus (BO3)", "live": true,
     "score": "000-000|1-1|Bo3", "period": "3/3",
     "tags": [{"id": "5", "slug": "esports"}, {"id": "6", "slug": "dota-2"}, {"id": "1", "slug": "sports"}],
     "teams": [{"name": "Mongolia", "abbreviation": "mgl", "league": "dota2"},
               {"name": "Belarus", "abbreviation": "blr", "league": "dota2"}],
     "markets": [{"id": "m", "question": "Match Winner", "sportsMarketType": "moneyline",
       "outcomes": "[\\"Mongolia\\", \\"Belarus\\"]", "outcomePrices": "[\\"0.34\\", \\"0.66\\"]"}]}
    """

    func testFamiliesComeFromTags() throws {
        XCTAssertEqual(try event(soccer).sportFamily, .soccer)
        XCTAssertEqual(try event(tennis).sportFamily, .tennis)
        // Tagged "sports" too, but esports wins.
        XCTAssertEqual(try event(dota).sportFamily, .esports)
        XCTAssertEqual(try event(soccer).leagueCode, "jap")
    }

    func testLiveStatusReadsLikeAScoreboard() throws {
        XCTAssertEqual(try event(soccer).liveStatus, "58′")
        XCTAssertEqual(try event(tennis).liveStatus, "Set 3")
        XCTAssertEqual(try event(dota).liveStatus, "Map 3 of 3")
        let halfTime = soccer.replacingOccurrences(of: #""period": "2H", "elapsed": "58""#,
                                                   with: #""period": "HT""#)
        XCTAssertEqual(try event(halfTime).liveStatus, "Half time")
        XCTAssertEqual(try event(halfTime.replacingOccurrences(of: "\"HT\"", with: "\"SUS\"")).liveStatus, "Suspended")
    }

    func testTennisSetsSplitPerPlayer() throws {
        let sets = try XCTUnwrap(event(tennis).setScores)
        XCTAssertEqual(sets[0], ["3", "6", "5"])
        XCTAssertEqual(sets[1], ["6", "4", "5"])
        XCTAssertNil(try event(soccer).setScores)
    }

    func testThreeWayGameOrdersTeamDrawTeam() throws {
        let sides = try event(soccer).gameSides
        XCTAssertEqual(sides.map(\.kind), [.team(0), .draw, .team(1)])
        XCTAssertEqual(sides.map(\.label), ["Nagoya Grampus", "Draw", "Sanfrecce Hiroshima"])
        XCTAssertEqual(sides[2].probability, 0.9955, accuracy: 1e-9)
        XCTAssertEqual(sides.map(\.market.id), ["a", "b", "c"])
        XCTAssertTrue(sides.allSatisfy(\.buysFirstOutcome))
    }

    func testNamedOutcomesFollowTeamOrder() throws {
        // The market lists Bailly first; the scoreboard lists Marterer.
        let sides = try event(tennis).gameSides
        XCTAssertEqual(sides.map(\.label), ["Maximilian Marterer", "Pierre Yves Bailly"])
        XCTAssertEqual(sides[0].probability, 0.685, accuracy: 1e-9)
        XCTAssertFalse(sides[0].buysFirstOutcome)
        XCTAssertTrue(sides[1].buysFirstOutcome)
        XCTAssertEqual(try event(dota).gameSides.map(\.label), ["Mongolia", "Belarus"])
    }

    func testOddsFormats() {
        XCTAssertEqual(OddsFormat.percent.format(0.27), "27%")
        XCTAssertEqual(OddsFormat.cents.format(0.27), "27¢")
        XCTAssertEqual(OddsFormat.payout.format(0.27), "3.70x")
        XCTAssertEqual(Format.payout(0.05), "20.0x")
        XCTAssertEqual(Format.payout(0.001), "999x")
        XCTAssertEqual(Format.payout(1), "—")
    }

    func testLeaguesDecode() throws {
        let json = #"[{"id": 1, "sport": "nba", "name": "NBA", "image": "https://x/nba.png", "tags": "1,2"}]"#
        let leagues = try JSONDecoder().decode([SportLeague].self, from: Data(json.utf8))
        XCTAssertEqual(leagues.first?.name, "NBA")
        XCTAssertEqual(leagues.first?.imageURL?.absoluteString, "https://x/nba.png")
    }
}
