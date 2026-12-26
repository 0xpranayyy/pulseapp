import XCTest
@testable import PulseCore

/// Leagues as Polymarket's `/sports` listed them on 2026-12-26.
final class LeaguesTests: XCTestCase {
    private func league(_ code: String, _ name: String, _ tag: Int, _ tags: String) -> SportLeague {
        SportLeague(sport: code, name: name, primaryTagId: tag, tags: tags)
    }

    private var catalog: LeagueCatalog {
        LeagueCatalog([
            league("sea", "Serie A", 100618, "1,100639,101962,100350,100618"),
            league("itsb", "Serie B", 102870, "1,100639,100350,102870"),
            league("epl", "Premier League", 306, "1,82,306,100639,100350"),
            league("bel1", "Belgium Pro League", 102000, "1,100350,102000"),
            league("nba", "NBA", 745, "1,745,100639"),
            league("cbb", "College Basketball", 101178, "1,101178,100639,101954"),
            league("bkseriea", "Lega Basket Serie A", 103100, "1,100639,28,103100"),
            league("atp", "ATP Tour", 101232, "1,864,100639,101232"),
            league("atp-doubles", "ATP Doubles", 101232, "1,864,100639,101232"),
            league("cs2", "CS2", 100780, "1,64,100780,100639"),
            league("setkameua", "Setka Cup UA (M)", 105716, "1,100639,103767,105715,105716"),
            league("chess", "Chess", 256, "1,256,100639"),
        ])
    }

    private func game(_ id: String, tags: [Int], league: String? = nil) throws -> Event {
        let tagList = tags.map { #"{"id": "\#($0)", "slug": "t\#($0)"}"# }.joined(separator: ",")
        let teams = league.map { #"[{"name": "A", "league": "\#($0)"}, {"name": "B", "league": "\#($0)"}]"# } ?? "[]"
        let json = #"{"id": "\#(id)", "title": "A vs. B", "gameId": \#(id), "tags": [\#(tagList)], "teams": \#(teams)}"#
        return try JSONDecoder().decode(Event.self, from: Data(json.utf8))
    }

    func testDecodesWhatPolymarketSends() throws {
        let json = #"{"id": 1, "sport": "sea", "name": "Serie A", "image": "https://x.y/sea.png", "tags": "1,100350,100618", "primaryTagId": 100618, "series": "10203"}"#
        let sea = try JSONDecoder().decode(SportLeague.self, from: Data(json.utf8))
        XCTAssertEqual(sea.primaryTagId, 100618)
        XCTAssertEqual(sea.family, .soccer)
        XCTAssertEqual(sea.title, "Serie A")
    }

    func testLeaguesFallUnderTheirSport() {
        XCTAssertEqual(catalog.leagues(in: .soccer).map(\.sport), ["epl", "sea", "bel1", "itsb"])
        // The big American leagues carry no sport tag, only their own.
        XCTAssertEqual(catalog.leagues(in: .basketball).map(\.sport), ["nba", "cbb", "bkseriea"])
        XCTAssertEqual(catalog.leagues(in: .tableTennis).map(\.sport), ["setkameua"])
        XCTAssertEqual(catalog.leagues(in: .esports).map(\.sport), ["cs2"])
        XCTAssertEqual(catalog.leagues(in: .other).map(\.sport), ["chess"])
    }

    func testALeagueListedTwiceShowsOnce() {
        XCTAssertEqual(catalog.leagues(in: .tennis).map(\.sport), ["atp"])
    }

    func testOffersPopularLeaguesThenTheOnesPlaying() throws {
        let games = try [game("1", tags: [1, 100350, 102870]), game("2", tags: [1, 100350, 102870]),
                         game("3", tags: [1, 100350, 102000])]
        XCTAssertEqual(catalog.offered(in: .soccer, games: games).map(\.sport), ["epl", "sea", "itsb", "bel1"])
        // Serie A has nothing open: not offered. The Premier League is
        // known to be shut too, but a game says otherwise.
        let epl = try game("4", tags: [1, 306])
        XCTAssertEqual(catalog.offered(in: .soccer, games: [epl], closed: [100618, 306]).map(\.sport), ["epl"])
    }

    func testAGameBelongsByTagOrByItsTeamsLeague() throws {
        let cs2 = try XCTUnwrap(catalog.leagues(in: .esports).first)
        XCTAssertTrue(try game("1", tags: [64, 100780], league: "csgo").belongs(to: cs2))
        XCTAssertTrue(try game("2", tags: [64], league: "CS2").belongs(to: cs2))
        XCTAssertFalse(try game("3", tags: [64], league: "lol").belongs(to: cs2))
    }

    func testEverySportIsOfferedOnceAndHasTags() {
        let offered = SportFamily.major + SportFamily.seasonal
        XCTAssertEqual(offered.count, Set(offered).count)
        XCTAssertEqual(Set(offered), Set(SportFamily.allCases).subtracting([.other]))
        XCTAssertTrue(offered.allSatisfy { !$0.tagIds.isEmpty })
    }

    func testHeadlinersKeepTheirOrder() {
        XCTAssertEqual(catalog.headliners.map(\.sport), ["nba", "epl", "sea", "atp", "cs2"])
    }
}
