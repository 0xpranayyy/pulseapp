import XCTest
@testable import PulseCore

final class GameScenesTests: XCTestCase {
    private func game(outcomes list: [String], teams: (String, String) = ("Spurs", "Nets")) throws -> Event {
        // The outcomes field is itself a JSON array, sent as a string.
        let inner = String(decoding: try JSONEncoder().encode(list), as: UTF8.self)
        let outcomes = String(decoding: try JSONEncoder().encode(inner), as: UTF8.self).dropFirst().dropLast()
        let json = """
        {"id":"1","slug":"nba-sas-bkn-2026-12-23","title":"Spurs vs. Nets",
         "teams":[{"name":"\(teams.0)","abbreviation":"sas"},{"name":"\(teams.1)","abbreviation":"bkn"}],
         "markets":[
          {"id":"m1","question":"Spurs vs. Nets","sportsMarketType":"moneyline","outcomes":"\(outcomes)",
           "outcomePrices":"[\\"0.6\\",\\"0.4\\"]","clobTokenIds":"[\\"y\\",\\"n\\"]"},
          {"id":"m2","question":"Spread","sportsMarketType":"spreads","outcomes":"[\\"Spurs\\",\\"Nets\\"]",
           "clobTokenIds":"[\\"s1\\",\\"s2\\"]"}
         ]}
        """
        return try JSONDecoder().decode(Event.self, from: Data(json.utf8))
    }

    func testTwoWayLinesFollowTheOutcomeOrder() throws {
        let lines = try XCTUnwrap(TwoWayLines(event: game(outcomes: ["Spurs", "Nets"])))
        XCTAssertEqual(lines.market.id, "m1")
        XCTAssertTrue(lines.yesIsHome)
        XCTAssertEqual(lines.homeChance(yes: 0.6), 0.6, accuracy: 1e-9)
        XCTAssertEqual(lines.backing(token: "y", side: .buy), .home)
        XCTAssertEqual(lines.backing(token: "y", side: .sell), .away)
        XCTAssertEqual(lines.backing(token: "n", side: .buy), .away)
        XCTAssertNil(lines.backing(token: "s1", side: .buy))

        let flipped = try XCTUnwrap(TwoWayLines(event: game(outcomes: ["Nets", "Spurs"])))
        XCTAssertFalse(flipped.yesIsHome)
        XCTAssertEqual(flipped.homeChance(yes: 0.6), 0.4, accuracy: 1e-9)
        XCTAssertEqual(flipped.backing(token: "y", side: .buy), .away)
    }

    func testPointsScoredBetweenReadings() {
        let changes = ScoreChange.scored(from: MatchScore(home: 98, away: 95), to: MatchScore(home: 101, away: 97))
        XCTAssertEqual(changes.map(\.side), [.home, .away])
        XCTAssertEqual(changes.map(\.points), [3, 2])
        XCTAssertTrue(ScoreChange.scored(from: nil, to: MatchScore(home: 2, away: 0)).isEmpty)
        XCTAssertTrue(ScoreChange.scored(from: MatchScore(home: 3, away: 0), to: MatchScore(home: 2, away: 0)).isEmpty)
    }

    func testTennisScoreParsesSetsAndTiebreaks() throws {
        let score = try XCTUnwrap(TennisScore("6-4, 7-6(7-3), 2-1"))
        XCTAssertEqual(score.sets, [[6, 4], [7, 6], [2, 1]])
        XCTAssertEqual(score.setsWon().home, 2)
        XCTAssertNil(TennisScore("abc"))
        XCTAssertEqual(TennisScore("1-4")?.sets, [[1, 4]])
    }

    func testTennisChangesNameHoldsBreaksAndSets() throws {
        let before = try XCTUnwrap(TennisScore("6-4, 2-2"))
        XCTAssertEqual(TennisScore.change(from: before, to: try XCTUnwrap(TennisScore("6-4, 3-2")), server: .home),
                       .game(.home, isBreak: false))
        XCTAssertEqual(TennisScore.change(from: before, to: try XCTUnwrap(TennisScore("6-4, 2-3")), server: .home),
                       .game(.away, isBreak: true))
        XCTAssertEqual(TennisScore.change(from: try XCTUnwrap(TennisScore("5-4")), to: try XCTUnwrap(TennisScore("6-4, 0-0")), server: .home),
                       .set(.home, games: [6, 4]))
        XCTAssertNil(TennisScore.change(from: nil, to: before, server: nil))
    }

    func testFeedCarriesTennisPointsServeAndPossession() throws {
        let json = #"{"slug":"itf-a-b-2026-12-23","score":"4-6, 1-0","period":"S2","live":true,"liveState":{"sport":"tennis","tennis":{"homePoints":"15","awayPoints":"0","serving":"away","tiebreak":false}}}"#
        let result = try XCTUnwrap(SportResult.parse(Data(json.utf8)).first)
        XCTAssertEqual(result.serving, .away)
        XCTAssertEqual(result.points, ["15", "0"])
        let nfl = try XCTUnwrap(SportResult.parse(Data(#"{"slug":"nfl-hou-phi-2026-12-25","score":"14-7","period":"Q2","turn":"phi"}"#.utf8)).first)
        XCTAssertEqual(nfl.turn, "phi")
        XCTAssertNil(nfl.serving)
    }

    func testProgressThroughRegulation() throws {
        let nba = try XCTUnwrap(GameProgress.shape(for: .basketball, league: "nba"))
        XCTAssertEqual(GameProgress.fraction(period: "Q1", elapsed: "06:00", shape: nba) ?? -1, 0.125, accuracy: 1e-9)
        XCTAssertEqual(GameProgress.fraction(period: "HT", elapsed: nil, shape: nba) ?? -1, 0.5, accuracy: 1e-9)
        XCTAssertEqual(GameProgress.fraction(period: "Q4", elapsed: "12:00", shape: nba) ?? -1, 1, accuracy: 1e-9)
        XCTAssertEqual(GameProgress.fraction(period: "OT", elapsed: "02:00", shape: nba) ?? -1, 1, accuracy: 1e-9)
        let hockey = try XCTUnwrap(GameProgress.shape(for: .hockey, league: "nhl"))
        XCTAssertEqual(GameProgress.fraction(period: "P2", elapsed: "10:00", shape: hockey) ?? -1, 0.5, accuracy: 1e-9)
        let soccer = try XCTUnwrap(GameProgress.shape(for: .soccer, league: "epl"))
        XCTAssertEqual(GameProgress.fraction(period: "2H", elapsed: "67:30", shape: soccer) ?? -1, 0.75, accuracy: 1e-9)
        XCTAssertNil(GameProgress.fraction(period: "NS", elapsed: nil, shape: nba))
        XCTAssertTrue(GameProgress.isRunning(period: "Q3"))
        XCTAssertFalse(GameProgress.isRunning(period: "HT"))
    }
}
