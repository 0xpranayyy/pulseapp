import XCTest
@testable import PulseCore

/// The market page's layout rules, on events shaped like Gamma's real
/// responses of 2026-12-18 (an NBA game carried 508 markets).
final class MarketBoardTests: XCTestCase {

    private func event(_ json: String) throws -> Event {
        try JSONDecoder().decode(Event.self, from: Data(json.utf8))
    }

    private func market(
        id: String, question: String? = nil, title: String? = nil, yes: Double,
        volume: Double = 1000, closed: Bool = false, type: String? = nil,
        outcomes: String = #"[\"Yes\", \"No\"]"#
    ) -> String {
        """
        {"id": "\(id)", "question": "\(question ?? "Q\(id)")",
         \(title.map { "\"groupItemTitle\": \"\($0)\"," } ?? "")
         "outcomes": "\(outcomes)", "outcomePrices": "[\\\"\(yes)\\\", \\\"\(1 - yes)\\\"]",
         "active": true, "closed": \(closed), "volumeNum": \(volume)
         \(type.map { ", \"sportsMarketType\": \"\($0)\"" } ?? "")}
        """
    }

    private let teams = #"[\"Lakers\", \"Timberwolves\"]"#
    private let overUnder = #"[\"Over\", \"Under\"]"#

    private var nbaGame: String {
        """
        {"id": "g", "title": "Lakers vs. Timberwolves", "markets": [
          \(market(id: "ml", question: "Lakers vs. Timberwolves", yes: 0.465, type: "moneyline", outcomes: teams)),
          \(market(id: "s1", title: "Spread -1.5", yes: 0.445, type: "spreads", outcomes: teams)),
          \(market(id: "t1", title: "O/U 223.5", yes: 0.525, type: "totals", outcomes: overUnder)),
          \(market(id: "s9", title: "Spread -9.5", yes: 0.23, type: "spreads", outcomes: teams)),
          \(market(id: "t9", title: "O/U 195.5", yes: 0.96, type: "totals", outcomes: overUnder)),
          \(market(id: "p1", title: "Luka: Points O/U 32.5", yes: 0.5, volume: 10, type: "points")),
          \(market(id: "p2", title: "Reaves: Points O/U 20.5", yes: 0.6, volume: 900, type: "points")),
          \(market(id: "h1", title: "1H Spread -0.5", yes: 0.5, type: "first_half_spreads", outcomes: teams)),
          \(market(id: "hm", title: "1H Moneyline", yes: 0.45, type: "first_half_moneyline", outcomes: teams)),
          \(market(id: "q2", title: "2Q O/U 57.5", yes: 0.5, type: "q2_totals", outcomes: overUnder)),
          \(market(id: "q1", title: "1Q O/U 58.5", yes: 0.7, type: "q1_totals", outcomes: overUnder)),
          \(market(id: "oe", title: "Odd/Even Score", yes: 0.5, type: "basketball_odd_even",
                   outcomes: #"[\"Odd\", \"Even\"]"#))
        ]}
        """
    }

    // MARK: Games

    func testGameOpensOnWhoWinsNotTheLikeliestLine() throws {
        let game = try event(nbaGame)
        XCTAssertTrue(MarketBoard.isSports(game))
        // The O/U 195.5 line is at 96%; the page must still open on the game.
        XCTAssertEqual(MarketBoard.headline(for: game)?.id, "ml")
        XCTAssertEqual(game.primaryMarket?.id, "ml", "Home cards and links agree with the page")
    }

    func testGameSectionsFollowSportsbookOrder() throws {
        let groups = MarketBoard.groups(for: try event(nbaGame))
        XCTAssertEqual(groups.map(\.id),
                       ["game", "spreads", "totals", "first_half", "quarters", "points", "more"])
        // At a glance: who wins, the main spread, the main total.
        XCTAssertEqual(groups[0].markets.map(\.id), ["ml", "s1", "t1"])
        XCTAssertEqual(groups[0].title, "Game")
    }

    func testLinesListTheMainLineFirst() throws {
        let groups = MarketBoard.groups(for: try event(nbaGame))
        XCTAssertEqual(groups.first { $0.id == "totals" }?.markets.map(\.id), ["t1", "t9"])
        XCTAssertEqual(groups.first { $0.id == "spreads" }?.markets.map(\.id), ["s1", "s9"])
    }

    func testHalfLeadsWithItsWinnerAndQuartersRunInOrder() throws {
        let groups = MarketBoard.groups(for: try event(nbaGame))
        XCTAssertEqual(groups.first { $0.id == "first_half" }?.markets.map(\.id), ["hm", "h1"])
        // 1Q before 2Q, although the 2Q line is the more balanced one.
        XCTAssertEqual(groups.first { $0.id == "quarters" }?.markets.map(\.id), ["q1", "q2"])
    }

    func testPlayerPropsListTheBusiestFirst() throws {
        let groups = MarketBoard.groups(for: try event(nbaGame))
        XCTAssertEqual(groups.first { $0.id == "points" }?.markets.map(\.id), ["p2", "p1"])
    }

    func testEveryMarketAppearsOnceOutsideTheGameSummary() throws {
        let game = try event(nbaGame)
        let groups = MarketBoard.groups(for: game).filter { $0.id != "game" }
        let ids = groups.flatMap(\.markets).map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "no market listed twice")
        // Everything but the moneyline, which only the summary shows.
        XCTAssertEqual(Set(ids), Set((game.markets ?? []).map(\.id)).subtracting(["ml"]))
    }

    func testSoccerResultIsOneListInHomeDrawAwayOrder() throws {
        let match = try event("""
            {"id": "m", "title": "Arsenal vs. Chelsea", "markets": [
              \(market(id: "h", title: "Arsenal", yes: 0.55, type: "moneyline")),
              \(market(id: "d", title: "Draw (Arsenal vs. Chelsea)", yes: 0.25, type: "moneyline")),
              \(market(id: "a", title: "Chelsea", yes: 0.2, type: "moneyline"))
            ]}
            """)
        let groups = MarketBoard.groups(for: match)
        XCTAssertEqual(groups.map(\.title), ["Result"])
        XCTAssertEqual(groups[0].markets.map(\.id), ["h", "d", "a"])
        XCTAssertEqual(MarketBoard.headline(for: match)?.id, "h")
        XCTAssertEqual(MarketBoard.rowTitle(groups[0].markets[1], in: match), "Draw")
        // The three results race each other, so the chart draws them all.
        let chart = MarketBoard.chartMarkets(for: match, selected: groups[0].markets[1])
        XCTAssertEqual(Set(chart.map(\.id)), ["h", "d", "a"])
    }

    // MARK: Outcomes

    func testOutcomesSortLikeliestFirstWithClosedLast() throws {
        let election = try event("""
            {"id": "e", "title": "Who wins?", "markets": [
              \(market(id: "x", title: "X", yes: 0.1)),
              \(market(id: "won", title: "Won", yes: 1, closed: true)),
              \(market(id: "y", title: "Y", yes: 0.6)),
              \(market(id: "z", title: "Z", yes: 0.3))
            ]}
            """)
        XCTAssertEqual(MarketBoard.groups(for: election).first?.markets.map(\.id), ["y", "z", "x", "won"])
        XCTAssertFalse(MarketBoard.isSports(election))
    }

    func testChartDrawsTheLeadersAndKeepsTheSelection() throws {
        let field = (1...8).map { market(id: "o\($0)", title: "O\($0)", yes: Double(9 - $0) / 40) }
        let election = try event(#"{"id": "e", "title": "Field", "markets": [\#(field.joined(separator: ","))]}"#)
        let last = try XCTUnwrap(election.markets?.first { $0.id == "o8" })

        let chart = MarketBoard.chartMarkets(for: election, selected: last)
        XCTAssertEqual(chart.count, MarketBoard.chartLimit)
        XCTAssertEqual(chart.prefix(3).map(\.id), ["o1", "o2", "o3"])
        XCTAssertEqual(chart.last?.id, "o8", "the outcome being looked at is always drawn")
    }

    func testTwoSidedLinesAndPropsAreChartedAlone() throws {
        let game = try event(nbaGame)
        let spread = try XCTUnwrap(game.markets?.first { $0.id == "s1" })
        let prop = try XCTUnwrap(game.markets?.first { $0.id == "p1" })
        XCTAssertTrue(spread.isTwoSided)
        XCTAssertFalse(prop.isTwoSided)
        XCTAssertEqual(MarketBoard.chartMarkets(for: game, selected: spread).map(\.id), ["s1"])
        XCTAssertEqual(MarketBoard.chartMarkets(for: game, selected: prop).map(\.id), ["p1"])
    }

    func testRowTitlesDropTheRepeatedEventTitle() throws {
        let game = try event("""
            {"id": "g", "title": "Lakers vs. Timberwolves", "markets": [
              \(market(id: "ml", question: "Lakers vs. Timberwolves", yes: 0.5, type: "moneyline", outcomes: teams)),
              \(market(id: "x", question: "Lakers vs. Timberwolves: Overtime?", yes: 0.1, type: "basketball_game_overtime"))
            ]}
            """)
        XCTAssertEqual(MarketBoard.rowTitle(game.markets![0], in: game), "Winner")
        XCTAssertEqual(MarketBoard.rowTitle(game.markets![1], in: game), "Overtime?")
    }

    func testSpreadRowsNameTheTeam() throws {
        let game = try event("""
            {"id": "g", "title": "Lakers vs. Timberwolves", "markets": [
              \(market(id: "s", question: "Spread: Timberwolves (-1.5)", title: "Spread -1.5", yes: 0.5,
                       type: "spreads", outcomes: teams)),
              \(market(id: "h", question: "1H Spread: Lakers (-0.5)", title: "1H Spread -0.5", yes: 0.5,
                       type: "first_half_spreads", outcomes: teams))
            ]}
            """)
        XCTAssertEqual(MarketBoard.rowTitle(game.markets![0], in: game), "Timberwolves -1.5")
        XCTAssertEqual(MarketBoard.rowTitle(game.markets![1], in: game), "1H Lakers -0.5")
    }

    func testSingleMarketEventHasNoSections() throws {
        let single = try event(#"{"id": "s", "title": "Rain?", "markets": [\#(market(id: "r", yes: 0.4))]}"#)
        XCTAssertTrue(MarketBoard.groups(for: single).isEmpty)
        XCTAssertEqual(MarketBoard.headline(for: single)?.id, "r")
    }
}
