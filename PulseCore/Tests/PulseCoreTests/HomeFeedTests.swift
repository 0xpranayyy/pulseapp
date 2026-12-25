import XCTest
@testable import PulseCore

/// The Home screen's curation rules, on events shaped like Gamma's real
/// responses of 2026-12-18.
final class HomeFeedTests: XCTestCase {

    // MARK: Fixtures

    private func event(_ json: String) throws -> Event {
        try JSONDecoder().decode(Event.self, from: Data(json.utf8))
    }

    private func market(
        id: String, title: String? = nil, yes: Double, change: Double? = nil,
        volume24: Double = 50_000, closed: Bool = false, type: String? = nil,
        outcomes: String = #"[\"Yes\", \"No\"]"#, prices: String? = nil
    ) -> String {
        let p = prices ?? "[\\\"\(yes)\\\", \\\"\(1 - yes)\\\"]"
        return """
        {"id": "\(id)", "question": "Q\(id)", \(title.map { "\"groupItemTitle\": \"\($0)\"," } ?? "")
         "outcomes": "\(outcomes)", "outcomePrices": "\(p)",
         "active": true, "closed": \(closed), "volume24hr": \(volume24)
         \(change.map { ", \"oneDayPriceChange\": \($0)" } ?? "")
         \(type.map { ", \"sportsMarketType\": \"\($0)\"" } ?? "")}
        """
    }

    private var lazioGame: String {
        """
        {"id": "1540577", "title": "Frosinone Calcio vs. SS Lazio", "live": true, "ended": false,
         "score": "0-6", "period": "2H", "elapsed": "68", "gameId": 9001, "volume24hr": 3000000,
         "teams": [{"id": 3284864, "name": "Frosinone Calcio", "league": "sea", "logo": "https://x/f.png"},
                   {"id": 3284865, "name": "SS Lazio", "league": "sea", "logo": "https://x/l.png"}],
         "markets": [\(market(id: "a", title: "Frosinone Calcio", yes: 0.0005, type: "moneyline")),
                     \(market(id: "b", title: "Draw", yes: 0.0005, type: "moneyline")),
                     \(market(id: "c", title: "SS Lazio", yes: 0.9995, type: "moneyline")),
                     \(market(id: "d", title: "O/U 4.5", yes: 0.99, change: 0.9, type: "totals"))]}
        """
    }

    // MARK: Strike ladders

    func testLadderLeadsWithTheClosestToEvenStrike() throws {
        let ladder = try event("""
            {"id": "L", "title": "Bitcoin above ___ on December 19?",
             "markets": [\(market(id: "1", title: "38,000", yes: 0.999)),
                         \(market(id: "2", title: "110,000", yes: 0.71)),
                         \(market(id: "3", title: "115,000", yes: 0.46)),
                         \(market(id: "4", title: "120,000", yes: 0.12))]}
            """)
        XCTAssertTrue(ladder.isLadder)
        XCTAssertEqual(ladder.favourite?.label, "115,000")
        XCTAssertEqual(ladder.topOutcomes(2).map(\.label), ["115,000", "110,000"])
        XCTAssertEqual(ladder.displayTitle, "Bitcoin above 115,000 on December 19?")
        XCTAssertEqual(ladder.title(filling: "38,000"), "Bitcoin above 38,000 on December 19?")
        XCTAssertEqual(ladder.title(filling: nil), "Bitcoin above … on December 19?")
    }

    func testOrdinaryTitlesAreUntouched() throws {
        let race = try event("""
            {"id": "R", "title": "Fed decision in January?",
             "markets": [\(market(id: "1", title: "No change", yes: 0.16)),
                         \(market(id: "2", title: "25 bps increase", yes: 0.83))]}
            """)
        XCTAssertFalse(race.isLadder)
        XCTAssertEqual(race.favourite?.label, "25 bps increase")
        XCTAssertEqual(race.displayTitle, "Fed decision in January?")
        XCTAssertEqual(race.title(filling: "anything"), "Fed decision in January?")
    }

    func testTwoSidedPairAlwaysAddsUpToOneHundred() {
        XCTAssertEqual(Format.probability(0.345), "35%")
        XCTAssertEqual(Format.complementProbability(0.345), "65%")
        XCTAssertEqual(Format.probability(0.495), "50%")
        XCTAssertEqual(Format.complementProbability(0.495), "50%")
        XCTAssertEqual(Format.complementProbability(0.995), "<1%")
        XCTAssertEqual(Format.complementProbability(0.004), ">99%")
        XCTAssertEqual(Format.complementProbability(nil), "—")
    }

    // MARK: Games

    func testLiveGameReadsScoreClockAndFavourite() throws {
        let game = try event(lazioGame)
        XCTAssertTrue(game.isGame)
        XCTAssertTrue(game.isLiveGame)
        XCTAssertEqual(game.scores, ["0", "6"])
        XCTAssertEqual(game.gameClock, "2H · 68′")
        // The totals market is ignored: only the moneyline says who wins.
        XCTAssertEqual(game.favourite?.label, "SS Lazio")
        XCTAssertEqual(game.teams?.map(\.displayName), ["Frosinone Calcio", "SS Lazio"])
    }

    func testNamedOutcomeGameUsesOutcomePrices() throws {
        let game = try event("""
            {"id": "2", "title": "UConn vs. Florida Atlantic", "live": true, "period": "Q4", "elapsed": "12:23",
             "score": "35-7", "gameId": 7,
             "markets": [\(market(id: "m", yes: 0, type: "moneyline",
                                  outcomes: #"[\"UConn\", \"Florida Atlantic\"]"#,
                                  prices: #"[\"0.97\", \"0.03\"]"#))]}
            """)
        XCTAssertEqual(game.gameClock, "Q4 · 12:23")
        XCTAssertEqual(game.favourite?.label, "UConn")
        XCTAssertEqual(game.favourite?.probability ?? 0, 0.97, accuracy: 1e-9)
    }

    func testEsportsScoreUsesSeriesAndJunkScoresAreDropped() throws {
        let esports = try event(#"{"id": "3", "score": "25-12|1-0|Bo3", "period": "2/3"}"#)
        XCTAssertEqual(esports.scores, ["1", "0"])
        XCTAssertEqual(esports.gameClock, "2/3")
        let messy = try event(#"{"id": "4", "score": "5-13,missing,missing"}"#)
        XCTAssertNil(messy.scores)
    }

    func testLiveDropsSideListingsAndRepeatsOfTheSameGame() throws {
        let game = try event(lazioGame)
        let side = try event("""
            {"id": "5", "title": "Frosinone Calcio vs. SS Lazio - More Markets", "live": true,
             "gameId": 9001, "parentEventId": 1540577}
            """)
        let repeatGame = try event(#"{"id": "6", "title": "Same game", "live": true, "gameId": 9001}"#)
        let finished = try event(#"{"id": "7", "title": "Over", "live": true, "ended": true, "gameId": 12}"#)
        XCTAssertEqual(HomeFeed.live([game, side, repeatGame, finished]).map(\.id), ["1540577"])
    }

    // MARK: Front page

    func testTopStoriesPreferFeaturedAndSkipGames() throws {
        let fed = try event(#"{"id": "fed", "title": "Fed decision", "markets": [\#(market(id: "f", yes: 0.6))]}"#)
        let game = try event(lazioGame)
        let busy = try event(#"{"id": "busy", "title": "Busy", "markets": [\#(market(id: "b2", yes: 0.4))]}"#)
        let stories = HomeFeed.topStories(featured: [game, fed], fallback: [fed, busy])
        XCTAssertEqual(stories.map(\.id), ["fed", "busy"])
    }

    func testSettledMarketsAreNotNews() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-18T19:00:00Z")!
        let ended = try event(#"{"id": "tw", "title": "Tweets", "endDate": "2026-12-18T17:00:00Z", "markets": [\#(market(id: "a", title: "320-339", yes: 0.6)), \#(market(id: "b", title: "340-359", yes: 0.3))]}"#)
        let decided = try event(#"{"id": "cs", "title": "Match", "markets": [\#(market(id: "c", yes: 0.999))]}"#)
        let open = try event(#"{"id": "fed", "title": "Fed", "endDate": "2027-01-28T04:59:00Z", "markets": [\#(market(id: "d", yes: 0.83))]}"#)
        XCTAssertEqual(HomeFeed.topStories(featured: [ended, decided, open], fallback: [], now: now).map(\.id), ["fed"])
        XCTAssertEqual(HomeFeed.trending([ended, decided, open], now: now).map(\.id), ["fed"])
    }

    func testTrendingLeavesOutLiveGamesAndSideListings() throws {
        let game = try event(lazioGame)
        let side = try event(#"{"id": "s", "parentEventId": 1}"#)
        let fed = try event(#"{"id": "fed", "title": "Fed"}"#)
        XCTAssertEqual(HomeFeed.trending([game, side, fed]).map(\.id), ["fed"])
        XCTAssertEqual(HomeFeed.trending([fed], excluding: ["fed"]).count, 0)
    }

    func testMoversKeepMeaningfulSwingsOnlyOnePerEvent() throws {
        let avengers = try event("""
            {"id": "av", "title": "Who will die in Avengers: Doomsday?",
             "markets": [\(market(id: "loki", title: "Loki", yes: 0.77, change: 0.26)),
                         \(market(id: "thor", title: "Thor", yes: 0.30, change: -0.05)),
                         \(market(id: "settled", title: "Cap", yes: 0.99, change: 0.5)),
                         \(market(id: "thin", title: "Hulk", yes: 0.5, change: 0.6, volume24: 900))]}
            """)
        let btc = try event("""
            {"id": "btc", "title": "Bitcoin above 46,000 on December 19?",
             "markets": [\(market(id: "b", yes: 0.40, change: -0.175))]}
            """)
        let quiet = try event(#"{"id": "q", "title": "Quiet", "markets": [\#(market(id: "qq", yes: 0.5, change: 0.01))]}"#)
        let game = try event(lazioGame)

        let movers = HomeFeed.movers([avengers, btc, quiet, game])
        XCTAssertEqual(movers.map(\.market.id), ["loki", "b"])
        XCTAssertEqual(movers.first?.label, "Loki")
        // A plain Yes/No market is named by its question.
        XCTAssertEqual(movers.last?.label, "Bitcoin above 46,000 on December 19?")
    }

    func testEndingSoonDrawsOnBusyMarketsWithinAWeek() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-18T19:00:00Z")!
        let tweets = try event(#"{"id": "t", "endDate": "2026-12-19T17:00:00Z", "volume24hr": 32000}"#)
        let boxOffice = try event(#"{"id": "bo", "endDate": "2026-12-20T12:00:00Z", "volume24hr": 355000}"#)
        let fiveMinute = try event(#"{"id": "btc5", "endDate": "2026-12-18T19:05:00Z", "volume24hr": 80}"#)
        let later = try event(#"{"id": "fed", "endDate": "2027-01-28T04:59:00Z", "volume24hr": 999000}"#)
        let past = try event(#"{"id": "old", "endDate": "2026-12-18T17:00:00Z", "volume24hr": 700000}"#)
        let ending = HomeFeed.endingSoon([later, boxOffice, fiveMinute, tweets, past], now: now)
        XCTAssertEqual(ending.map(\.id), ["t", "bo"])
    }

    func testTopOutcomesForElectionAndBinary() throws {
        let election = try event("""
            {"id": "e", "title": "Democratic Presidential Nominee 2028",
             "markets": [\(market(id: "1", title: "Jon Ossoff", yes: 0.23, change: 0.02)),
                         \(market(id: "2", title: "Gavin Newsom", yes: 0.19)),
                         \(market(id: "3", title: "Already out", yes: 1.0, closed: true)),
                         \(market(id: "4", title: "AOC", yes: 0.11))]}
            """)
        XCTAssertEqual(election.topOutcomes(3).map(\.label), ["Jon Ossoff", "Gavin Newsom", "AOC"])
        // A resolved leg never becomes the headline.
        XCTAssertEqual(election.primaryMarket?.id, "1")

        let binary = try event(#"{"id": "b", "title": "Fed cut?", "markets": [\#(market(id: "x", yes: 0.62))]}"#)
        XCTAssertEqual(binary.topOutcomes().map(\.label), ["Yes"])
    }

    // MARK: Welcome stories

    private func game(id: String, live: Bool, start: String, home: Double, gameId: Int) -> String {
        """
        {"id": "\(id)", "title": "Hornets vs. Magic", "live": \(live), "ended": false,
         \(live ? "\"score\": \"88-91\", \"period\": \"Q4\", \"elapsed\": \"4:12\"," : "")
         "startTime": "\(start)", "gameId": \(gameId), "volume24hr": 900000,
         "teams": [{"id": 1, "name": "Hornets"}, {"id": 2, "name": "Magic"}],
         "markets": [\(market(id: "\(id)m", yes: home, type: "moneyline",
                              outcomes: #"[\"Hornets\", \"Magic\"]"#))]}
        """
    }

    func testWelcomeStoriesPickLiveEndingAndTonight() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-23T14:50:00Z")!
        let live = try event(game(id: "live", live: true, start: "2026-12-23T13:00:00Z", home: 0.4, gameId: 1))
        let tonight = try event(game(id: "night", live: false, start: "2026-12-24T00:00:00Z", home: 0.395, gameId: 2))
        let nextWeek = try event(game(id: "later", live: false, start: "2026-12-30T00:00:00Z", home: 0.5, gameId: 3))
        let tweets = try event("""
            {"id": "tw", "title": "Elon Musk tweets", "endDate": "2026-12-23T17:00:00Z", "volume24hr": 40000,
             "markets": [\(market(id: "t1", title: "140-164", yes: 0.67))]}
            """)
        let foregone = try event("""
            {"id": "fg", "title": "Already decided", "endDate": "2026-12-23T16:00:00Z", "volume24hr": 90000,
             "markets": [\(market(id: "f1", yes: 0.99))]}
            """)
        let fed = try event("""
            {"id": "fed", "title": "Fed Decision in January?", "endDate": "2027-01-28T19:00:00Z", "volume24hr": 1000000,
             "markets": [\(market(id: "f2", title: "25 bps increase", yes: 0.88))]}
            """)

        let decided = try event(game(id: "decided", live: true, start: "2026-12-23T13:00:00Z", home: 0.995, gameId: 4))
        let stories = HomeFeed.welcomeStories([decided, fed, foregone, nextWeek, tonight, tweets, live], now: now)
        XCTAssertEqual(stories.map(\.kind), [.live, .endingToday, .tonight])
        XCTAssertEqual(stories.map(\.id), ["live", "tw", "night"])
    }

    func testWelcomeStoriesFillWithBusyQuestionsOnAQuietDay() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-23T14:50:00Z")!
        let fed = try event("""
            {"id": "fed", "title": "Fed Decision in January?", "endDate": "2027-01-28T19:00:00Z",
             "markets": [\(market(id: "f2", title: "25 bps increase", yes: 0.88))]}
            """)
        let ceasefire = try event(#"{"id": "cf", "title": "Ceasefire?", "markets": [\#(market(id: "c", yes: 0.49))]}"#)
        let pinned = try event(#"{"id": "pin", "title": "Pinned", "markets": [\#(market(id: "p", yes: 0.97))]}"#)
        let stories = HomeFeed.welcomeStories([fed, pinned, ceasefire], now: now)
        XCTAssertEqual(stories.map(\.id), ["fed", "cf"])
        XCTAssertTrue(stories.allSatisfy { $0.kind == .trending })
        XCTAssertTrue(HomeFeed.welcomeStories([], now: now).isEmpty)
    }

    /// Polymarket writes an open-ended date as " ... ?", which wrapped onto
    /// a line of its own. Other titles are left alone.
    func testDisplayTitleClosesUpAnOpenEndedDate() throws {
        func title(_ text: String) throws -> String {
            let data = try JSONSerialization.data(withJSONObject: ["id": "1", "title": text])
            return try JSONDecoder().decode(Event.self, from: data).displayTitle
        }
        XCTAssertEqual(try title("Will Variational launch a token by ... ?"), "Will Variational launch a token by…?")
        XCTAssertEqual(try title("Ceasefire by...?"), "Ceasefire by…?")
        XCTAssertEqual(try title("Will Variational launch a token by ___ ?"), "Will Variational launch a token by…?")
        XCTAssertEqual(try title("Wait... what?"), "Wait... what?")
    }
}
