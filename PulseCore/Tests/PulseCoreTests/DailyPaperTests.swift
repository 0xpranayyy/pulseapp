import XCTest
@testable import PulseCore

/// The daily paper: headlines that keep the market's own words, and pages
/// whose numbers agree with each other.
final class DailyPaperTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-12-25T11:00:00Z")!
    private var utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private func at(hours: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(hours * 3600)) }

    // MARK: Headlines

    func testQuestionsBecomeHeadlinesInTheirOwnWords() {
        let cases = [
            "Will Trump veto the chip export bill?": "Trump to veto the chip export bill",
            "Will the price of Bitcoin be above $50,000 on December 25?": "Bitcoin to be above $50,000 on December 25",
            "Will Variational launch a token by December 31, 2026?": "Variational to launch a token by December 31",
            "Will the Arizona Cardinals win the 2027 NFL league championship?": "Arizona Cardinals to win the 2027 NFL league championship",
            "Will the U.S. invade Iran before 2027?": "U.S. to invade Iran before 2027",
            "Will Elon Musk post 0-19 tweets from December 18 to December 25, 2026?":
                "Elon Musk to post 0-19 tweets from December 18 to December 25, 2026",
        ]
        for (question, headline) in cases { XCTAssertEqual(PaperHeadline.statement(question, year: 2026), headline) }
    }

    func testOnlyThisYearIsLeftUnsaid() {
        let question = "Will Variational launch a token by December 31, 2027?"
        XCTAssertEqual(PaperHeadline.statement(question, year: 2026), "Variational to launch a token by December 31, 2027")
        XCTAssertEqual(PaperHeadline.statement(question, year: 2027), "Variational to launch a token by December 31")
    }

    func testAnythingUnclearStaysAQuestion() {
        for question in [
            "Will there be no change in Fed interest rates after the January 2027 meeting?",
            "Will no Fed rate cuts happen in 2026?",
            "US x Iran effective ceasefire continues through December 31, 2026?",
            "Will it snow in New York on Christmas?",
            "Will Variational launch a token by ___ ?",
            "Will the launch be delayed? Again?",
            "Trump out as President before 2027?",
        ] {
            XCTAssertNil(PaperHeadline.statement(question), question)
            XCTAssertEqual(PaperHeadline.line(question), question)
        }
    }

    func testANounThatLooksLikeAVerbIsNotTheVerb() {
        XCTAssertEqual(PaperHeadline.statement("Will the launch of Starship be a success?"), "Launch of Starship to be a success")
        XCTAssertEqual(PaperHeadline.statement("Will the next call be about Iran?"), "Next call to be about Iran")
    }

    func testDatesLeaveOnlyWhereThePageHasThem() {
        XCTAssertEqual(PaperHeadline.statement("Will OpenAI have the best AI model at the end of December 2026?", dated: false),
                       "OpenAI to have the best AI model")
        XCTAssertEqual(PaperHeadline.statement("Will Arsenal win the 2026-27 title?", dated: false), "Arsenal to win the 2026-27 title")
        XCTAssertEqual(PaperHeadline.statement("Will JD Vance win the 2028 US Presidential Election?", dated: false),
                       "JD Vance to win the 2028 US Presidential Election")
    }

    func testPlaceholdersAreNeverNews() {
        XCTAssertTrue(PaperHeadline.isPlaceholder("Will Person CP win the 2028 Democratic nomination?"))
        XCTAssertTrue(PaperHeadline.isPlaceholder("Will another team win the 2026-27 UEFA Champions League?"))
        XCTAssertFalse(PaperHeadline.isPlaceholder("Will Marine Le Pen win the 2027 French presidential election?"))
        XCTAssertFalse(PaperHeadline.isPlaceholder("Will Team Lynx win the final?"))
    }

    // MARK: Moves

    private func event(_ id: String, question: String, yes: Double, change: Double, volume: Double = 80_000,
                       tag: String = "politics", ends: Double = 24 * 30, listed: Double = -500) throws -> Event {
        let json = """
        {"id": "\(id)", "title": "\(question)", "slug": "\(id)", "endDate": "\(at(hours: ends))", "startDate": "\(at(hours: listed))",
         "volume24hr": \(volume), "volume": \(volume * 2), "tags": [{"id": "1", "slug": "\(tag)", "label": "x"}],
         "markets": [{"id": "\(id)-m", "question": "\(question)", "outcomes": "[\\"Yes\\", \\"No\\"]",
           "outcomePrices": "[\\"\(yes)\\", \\"\(1 - yes)\\"]", "clobTokenIds": "[\\"y\(id)\\", \\"n\(id)\\"]",
           "active": true, "closed": false, "volume24hr": \(volume), "oneDayPriceChange": \(change), "endDate": "\(at(hours: ends))"}]}
        """
        return try JSONDecoder().decode(Event.self, from: Data(json.utf8))
    }

    func testMovesSkipRoutineQuietAndRepeatedStories() throws {
        let moves = PaperEditor.moves([
            try event("btc1", question: "Will Bitcoin reach $52,000 December 21-27?", yes: 0.37, change: 0.24),
            try event("btc2", question: "Will Bitcoin reach $52,500 in December?", yes: 0.5, change: 0.3),
            try event("veto", question: "Will Trump veto the chip export bill?", yes: 0.12, change: -0.56),
            try event("heat", question: "Will the highest temperature in Karachi be 25°C?", yes: 0.9, change: 0.5, tag: "hide-from-new"),
            try event("quiet", question: "Will Spain call an election?", yes: 0.5, change: 0.4, volume: 900),
            try event("still", question: "Will Italy leave the euro?", yes: 0.2, change: 0.01),
            try event("odd", question: "Will Malta join NATO?", yes: 0.2, change: 0.6),
        ])
        XCTAssertEqual(moves.map(\.id), ["veto-m", "btc2-m"])
        XCTAssertEqual(moves[0].points, -56)
    }

    func testTheThreePrintedNumbersAgree() throws {
        // 56.8% less 43.3 is a hair under 13.5%, so the page prints 13%, 57%.
        let move = try XCTUnwrap(PaperEditor.moves([
            try event("a", question: "Will Bitcoin reach $50,000?", yes: 0.568, change: 0.433)]).first)
        XCTAssertEqual(Format.probability(move.was), "13%")
        XCTAssertEqual(Format.probability(move.now), "57%")
        XCTAssertEqual(move.points, 44)
    }

    // MARK: Results

    private func settled(_ id: String, _ question: String, outcomes: String, prices: String, volume: Double = 1_000_000,
                         hoursAgo: Double = 8, kind: String? = "moneyline", event: String? = nil) throws -> SettledMarket {
        let time = at(hours: -hoursAgo).replacingOccurrences(of: "T", with: " ").replacingOccurrences(of: "Z", with: ".5+00")
        let json = """
        {"id": "\(id)", "question": "\(question)", "outcomes": "\(outcomes)", "outcomePrices": "\(prices)",
         "clobTokenIds": "[\\"\(id)a\\", \\"\(id)b\\"]", "volumeNum": \(volume), "closedTime": "\(time)",
         \(kind.map { #""sportsMarketType": "\#($0)","# } ?? "") "events": [{"id": "\(event ?? id)"}]}
        """
        return try JSONDecoder().decode(SettledMarket.self, from: Data(json.utf8))
    }
    private let paul = #"[\"Paul\", \"Doumbé\"]"#, lost = #"[\"0\", \"1\"]"#, won = #"[\"1\", \"0\"]"#

    func testResultsKnowWhoWasFavouredAndWhoWon() throws {
        let fight = try settled("f", "Boxing: Jake Paul vs. Cédric Doumbé", outcomes: paul, prices: lost)
        let upset = try XCTUnwrap(PaperEditor.results([fight], chanceBefore: ["f": 0.715]).first)
        XCTAssertEqual(upset.favourite, "Paul")
        XCTAssertFalse(upset.favouriteWon)
        XCTAssertEqual(upset.winner, "Doumbé")
        XCTAssertEqual(upset.favouriteTokenId, "fa")
        XCTAssertEqual(upset.belief, "Paul to beat Doumbé")
        XCTAssertEqual(upset.correction, "Doumbé won")
        // 72% on one page and 28% on another add up.
        XCTAssertEqual(Format.probability(upset.favouriteChance), "72%")
        XCTAssertEqual(Format.probability(upset.underdogChance), "28%")

        // The favourite is the second name, and it won.
        let other = try XCTUnwrap(PaperEditor.results([fight], chanceBefore: ["f": 0.2]).first)
        XCTAssertEqual(other.favourite, "Doumbé")
        XCTAssertTrue(other.favouriteWon)
        XCTAssertEqual(other.favouriteTokenId, "fb")
    }

    func testCancelledSplitAndOldMarketsDontCount() throws {
        let split = #"[\"0.5\", \"0.5\"]"#
        let kept = PaperEditor.worthChecking([
            try settled("ok", "A vs. B", outcomes: paul, prices: won),
            try settled("ok", "A vs. B", outcomes: paul, prices: won),
            try settled("void", "C vs. D", outcomes: paul, prices: split),
            try settled("old", "E vs. F", outcomes: paul, prices: won, hoursAgo: 50),
            try settled("spread", "Spread: A (-4.5)", outcomes: paul, prices: won, kind: "spreads"),
            try settled("round", "Bitcoin Up or Down - 4:55AM", outcomes: #"[\"Up\", \"Down\"]"#, prices: won, kind: nil),
        ], now: now)
        XCTAssertEqual(kept.map(\.id), ["ok"])
        // A coin toss has no favourite to be wrong.
        XCTAssertTrue(PaperEditor.results(kept, chanceBefore: ["ok": 0.5]).isEmpty)
        XCTAssertTrue(PaperEditor.results(kept, chanceBefore: [:]).isEmpty)
    }

    func testASoccerMatchCountsOnce() throws {
        let yesNo = #"[\"Yes\", \"No\"]"#
        let match = try [settled("h", "Will Arsenal win on 2026-12-24?", outcomes: yesNo, prices: lost, event: "m"),
                         settled("d", "Will Arsenal vs. Chelsea end in a draw?", outcomes: yesNo, prices: won, event: "m")]
        XCTAssertEqual(PaperEditor.results(match, chanceBefore: ["h": 0.7, "d": 0.2]).count, 1)
    }

    // MARK: Front page

    private func points(_ values: [(Int, Double)]) -> [PricePoint] { values.map { PricePoint(t: $0.0 * 60, p: $0.1) } }

    func testTheLeadTellsTheFallInNumbers() throws {
        let fight = try settled("f", "Boxing: Jake Paul vs. Cédric Doumbé", outcomes: paul, prices: lost, volume: 7_321_000)
        let result = try XCTUnwrap(PaperEditor.results([fight], chanceBefore: ["f": 0.715]).first)
        let lead = DailyPaper.Lead(story: .upset(result), chart: points([(0, 0.74), (30, 0.84), (40, 0.54), (45, 0.33), (50, 0.002), (55, 0.001)]))
        XCTAssertEqual(lead.headline, "Money on Paul. Doumbé won.")
        XCTAssertEqual(lead.summary, "Paul went from 84% to nothing in 20 minutes. $7.3M was traded.")
        // With no chart, it says only what it knows.
        XCTAssertEqual(DailyPaper.Lead(story: .upset(result), chart: []).summary,
                       "Paul had a 72% chance a day before. $7.3M was traded.")
    }

    func testACollapseNeedsARealFall() {
        XCTAssertNil(DailyPaper.Lead.collapse(in: points([(0, 0.7), (10, 0.4)])))
        XCTAssertNil(DailyPaper.Lead.collapse(in: points([(0, 0.3), (10, 0.0)])))
        XCTAssertNil(DailyPaper.Lead.collapse(in: points([(0, 0.0), (10, 0.0)])))
        XCTAssertNil(DailyPaper.Lead.collapse(in: []))
        // The high was a day earlier: not one fall.
        XCTAssertNil(DailyPaper.Lead.collapse(in: points([(0, 0.8), (1_400, 0.2), (1_410, 0.0)])))
    }

    func testMoveHeadlinesSayWhichWayItTurned() throws {
        func headline(_ yes: Double, _ change: Double) throws -> String {
            let move = try XCTUnwrap(PaperEditor.moves([try event("v", question: "Will Trump veto the bill?", yes: yes, change: change)]).first)
            return DailyPaper.Lead(story: .move(move), chart: []).headline
        }
        XCTAssertEqual(try headline(0.12, -0.56), "Trump to veto the bill? Now unlikely")
        XCTAssertEqual(try headline(0.8, 0.5), "Trump to veto the bill, the market now thinks")
        XCTAssertEqual(try headline(0.9, 0.2), "Trump to veto the bill")
    }

    // MARK: Pages

    func testAQuietDayHasFewerPagesNotEmptyOnes() throws {
        let paper = PaperEditor.edition(day: "2026-12-25", now: now, busy: [], new: [], upcoming: [], results: [],
                                        leadChart: [], lead: nil, calendar: utc)
        XCTAssertEqual(paper.pages, [.front])
        XCTAssertFalse(paper.isWorthReading)
    }

    func testTomorrowShowsWhatIsDueByTheDate() throws {
        let forecasts = PaperEditor.forecasts([
            try event("fed", question: "Will the Fed increase interest rates in January 2027?", yes: 0.89, change: 0, tag: "recurring", ends: 24 * 33),
            try event("ars", question: "Will Arsenal win the league?", yes: 0.77, change: 0, ends: 24 * 150),
            try event("no", question: "Will Chelsea win the league?", yes: 0.1, change: 0, ends: 24 * 150),
            try event("sure", question: "Will Apple stay public?", yes: 0.99, change: 0, ends: 24 * 150),
            try event("far", question: "Will Mars have a city?", yes: 0.6, change: 0, ends: 24 * 900),
        ], now: now, calendar: utc)
        XCTAssertEqual(forecasts.map(\.headline), ["Fed to increase interest rates", "Arsenal to win the league"])
        let paper = PaperEditor.edition(day: "2026-12-25", now: now, busy: [
            try event("fed", question: "Will the Fed increase interest rates in January 2027?", yes: 0.6, change: 0, ends: 24 * 33),
            try event("ars", question: "Will Arsenal win the league?", yes: 0.77, change: 0, ends: 24 * 150),
        ], new: [], upcoming: [], results: [], leadChart: [], lead: nil, calendar: utc)
        XCTAssertEqual(paper.forecastDays.count, 2)
        XCTAssertEqual(paper.forecasts(by: paper.forecastDays[0]).map(\.headline), ["Fed to increase interest rates"])
        // Likeliest first: the biggest headline.
        XCTAssertEqual(paper.forecasts(by: paper.forecastDays[1]).map(\.chance), [0.77, 0.6])
    }

    func testAnEditionSurvivesBeingSaved() throws {
        let paper = PaperEditor.edition(day: "2026-12-25", now: now, busy: [
            try event("veto", question: "Will Trump veto the bill?", yes: 0.12, change: -0.56)],
            new: [], upcoming: [], results: [], leadChart: points([(0, 0.6), (5, 0.1)]),
            lead: PaperEditor.leadStory(results: [], moves: PaperEditor.moves([
                try event("veto", question: "Will Trump veto the bill?", yes: 0.12, change: -0.56)])), calendar: utc)
        XCTAssertEqual(try JSONDecoder().decode(DailyPaper.self, from: JSONEncoder().encode(paper)), paper)
        XCTAssertTrue(paper.briefs.isEmpty, "the lead isn't repeated as a brief")
    }

    func testThePaperTurnsAtFiveInTheMorning() {
        XCTAssertEqual(DailyPaper.day(for: PolyDate.parse("2026-12-25T04:59:00Z")!, calendar: utc), "2026-12-24")
        XCTAssertEqual(DailyPaper.day(for: PolyDate.parse("2026-12-25T05:00:00Z")!, calendar: utc), "2026-12-25")
    }

    func testPostgresAndIsoTimesBothRead() {
        XCTAssertEqual(PaperEditor.settledDate("2026-12-25 01:06:19.911291+00").map { Int($0.timeIntervalSince1970) },
                       PolyDate.parse("2026-12-25T01:06:19Z").map { Int($0.timeIntervalSince1970) })
        XCTAssertNil(PaperEditor.settledDate("soon"))
    }
}
