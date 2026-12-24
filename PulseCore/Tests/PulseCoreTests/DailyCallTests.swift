import XCTest
@testable import PulseCore

/// Today's call, the journal, goals and the recap.
final class DailyCallTests: XCTestCase {
    private var utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private let now = ISO8601DateFormatter().date(from: "2026-12-24T12:00:00Z")!

    private func event(id: String, yes: Double, volume: Double = 50_000, endsInDays: Double = 5,
                       outcomes: String = #"[\"Yes\", \"No\"]"#, markets: Int = 1, game: Bool = false,
                       closed: Bool = false, tag: String = "politics") throws -> Event {
        let end = ISO8601DateFormatter().string(from: now.addingTimeInterval(endsInDays * 86_400))
        let market = { (i: Int) in
            """
            {"id": "\(id)-m\(i)", "question": "Will \(id) happen?", "outcomes": "\(outcomes)",
             "outcomePrices": "[\\"\(yes)\\", \\"\(1 - yes)\\"]", "clobTokenIds": "[\\"t\(id)\(i)\\", \\"n\(id)\(i)\\"]",
             "active": true, "closed": \(closed), "volume24hr": \(volume), "endDate": "\(end)"}
            """
        }
        let json = """
        {"id": "\(id)", "title": "Event \(id)", "slug": "event-\(id)", "endDate": "\(end)",
         "volume24hr": \(volume), "tags": [{"id": "1", "slug": "\(tag)", "label": "x"}],
         \(game ? #""gameId": 123,"# : "")
         "markets": [\((0..<markets).map(market).joined(separator: ","))]}
        """
        return try JSONDecoder().decode(Event.self, from: Data(json.utf8))
    }

    private func entry(_ day: String, side: CallSide = .yes, yes: Double = 0.5, result: CallResult? = nil,
                       category: String = "politics", market: String? = nil) -> CallEntry {
        CallEntry(day: day, eventId: "e\(day)", eventSlug: nil, marketId: market ?? "m\(day)", question: "Q",
                  imageURL: nil, category: category, side: side, yesPrice: yes, madeAt: now, endsAt: now, result: result)
    }

    // MARK: Picking today's call

    func testPicksOnlyOpenYesNoQuestionsInRange() throws {
        let events = [
            try event(id: "obvious", yes: 0.95),
            try event(id: "game", yes: 0.5, game: true),
            try event(id: "multi", yes: 0.4, markets: 3),
            try event(id: "soon", yes: 0.5, endsInDays: 0.5),
            try event(id: "far", yes: 0.5, endsInDays: 40),
            try event(id: "quiet", yes: 0.5, volume: 100),
            try event(id: "sides", yes: 0.5, outcomes: #"[\"Lakers\", \"Nuggets\"]"#),
            try event(id: "good", yes: 0.42),
        ]
        let call = try XCTUnwrap(DailyCall.pick(from: events, on: now, calendar: utc))
        XCTAssertEqual(call.event.id, "good")
        XCTAssertEqual(call.day, "2026-12-24")
        XCTAssertEqual(call.question, "Will good happen?")
    }

    func testSameDaySamePickAndNothingWhenNoneQualify() throws {
        let events = try (0..<6).map { try event(id: "e\($0)", yes: 0.3 + Double($0) * 0.05, volume: 10_000 + Double($0)) }
        let morning = DailyCall.pick(from: events, on: now, calendar: utc)
        let evening = DailyCall.pick(from: events.reversed(), on: now.addingTimeInterval(8 * 3600), calendar: utc)
        XCTAssertEqual(morning?.event.id, evening?.event.id)
        XCTAssertNil(DailyCall.pick(from: [try event(id: "x", yes: 0.99)], on: now, calendar: utc))
    }

    // MARK: Journal

    func testOneCallADay() {
        var journal = CallJournal()
        XCTAssertTrue(journal.record(entry("2026-12-24")))
        XCTAssertFalse(journal.record(entry("2026-12-24", side: .no)))
        XCTAssertEqual(journal.entries.count, 1)
    }

    func testStreakCountsFromYesterdayUntilTodaysCall() {
        let journal = CallJournal(entries: ["2026-12-20", "2026-12-21", "2026-12-22", "2026-12-23"].map { entry($0) })
        XCTAssertEqual(journal.streak(today: "2026-12-24", calendar: utc), 4, "not broken until the day passes")
        XCTAssertEqual(journal.streak(today: "2026-12-25", calendar: utc), 0)
        var withToday = journal
        withToday.record(entry("2026-12-24"))
        XCTAssertEqual(withToday.streak(today: "2026-12-24", calendar: utc), 5)
    }

    func testStreakCrossesMonthAndYearEnds() {
        let journal = CallJournal(entries: ["2026-12-30", "2026-12-31", "2027-01-01"].map { entry($0) })
        XCTAssertEqual(journal.streak(today: "2027-01-01", calendar: utc), 3)
        XCTAssertEqual(journal.bestStreak(calendar: utc), 3)
    }

    func testBestStreakFindsTheLongestRun() {
        let days = ["2026-11-01", "2026-11-02", "2026-11-05", "2026-11-06", "2026-11-07", "2026-11-09"]
        XCTAssertEqual(CallJournal(entries: days.map { entry($0) }).bestStreak(calendar: utc), 3)
    }

    func testResolvesFromClosedMarketsOnly() throws {
        var journal = CallJournal(entries: [entry("2026-12-01", side: .yes, market: "m"), entry("2026-12-02", side: .no, market: "m")])
        let open = try event(id: "o", yes: 1.0).markets![0]
        XCTAssertTrue(journal.resolve(marketId: "m", with: open).isEmpty, "open markets don't resolve")
        let closed = try event(id: "c", yes: 1.0, closed: true).markets![0]
        let changed = journal.resolve(marketId: "m", with: closed, at: now)
        XCTAssertEqual(changed.count, 2)
        XCTAssertEqual(journal.entries.map(\.result), [.right, .wrong])
        XCTAssertEqual(journal.accuracy, 0.5)
        let half = try event(id: "h", yes: 0.5, closed: true).markets![0]
        XCTAssertEqual(CallJournal.result(for: .yes, market: half), .void)
        let unsettled = try event(id: "u", yes: 0.7, closed: true).markets![0]
        XCTAssertNil(CallJournal.result(for: .yes, market: unsettled))
    }

    func testPendingWaitsForTheEndDate() {
        var later = entry("2026-12-24")
        later = CallEntry(day: later.day, eventId: "e", eventSlug: nil, marketId: "m", question: "Q", imageURL: nil,
                          category: "politics", side: .yes, yesPrice: 0.5, madeAt: now, endsAt: now.addingTimeInterval(86_400))
        let journal = CallJournal(entries: [later, entry("2026-12-20")])
        XCTAssertEqual(journal.pending(now: now).map(\.day), ["2026-12-20"])
    }

    // MARK: Goals

    func testGoalsNeverCountMoneyAndUnlockStickers() {
        let journal = CallJournal(entries: [
            entry("2026-12-20", side: .no, yes: 0.7, result: .right, category: "politics"),
            entry("2026-12-21", result: .wrong, category: "crypto"),
            entry("2026-12-22", result: .right, category: "sport"),
        ])
        let goals = Goals.all(journal: journal, facts: GoalFacts(starredMarkets: 1, learnedPrices: true), calendar: utc)
        XCTAssertEqual(goals.count, PipSticker.allCases.count)
        XCTAssertEqual(Set(goals.map(\.sticker)), Set(PipSticker.allCases))
        for word in ["deposit", "trade ", "volume", "$"] {
            XCTAssertFalse(goals.contains { $0.title.lowercased().contains(word) }, "no goal about \(word)")
        }
        let unlocked = Goals.unlocked(journal: journal, facts: GoalFacts(starredMarkets: 1, learnedPrices: true), calendar: utc)
        XCTAssertEqual(unlocked, [.hello, .call, .reading, .celebrate, .watching, .waiting, .pointing, .shrug])
        let stars = goals.first { $0.sticker == .starry }!
        XCTAssertEqual(stars.progressText, "1 of 3")
        XCTAssertEqual(stars.fraction, 1.0 / 3, accuracy: 0.001)
    }

    // MARK: Recap

    func testRecapForAYear() throws {
        let journal = CallJournal(entries: [
            entry("2025-12-31", result: .right),
            entry("2026-03-01", side: .yes, yes: 0.3, result: .right, category: "politics"),
            entry("2026-03-02", side: .no, yes: 0.9, result: .right, category: "politics"),
            entry("2026-03-03", result: .wrong, category: "politics"),
            entry("2026-05-01", result: nil, category: "crypto"),
        ])
        let recap = try XCTUnwrap(Recap.make(journal: journal, year: 2026, calendar: utc))
        XCTAssertEqual(recap.calls, 4)
        XCTAssertEqual(recap.right, 2)
        XCTAssertEqual(recap.resolved, 3)
        XCTAssertEqual(recap.bestStreak, 3)
        XCTAssertEqual(recap.topCategory, .politics)
        XCTAssertEqual(recap.title, "The politics caller")
        XCTAssertEqual(recap.bestCall?.day, "2026-03-02", "No at 90% Yes: only 10% agreed")
        XCTAssertEqual(recap.topCategoryAccuracy ?? 0, 2.0 / 3, accuracy: 0.001)
        XCTAssertNil(Recap.make(journal: journal, year: 2024, calendar: utc))
    }

    func testJournalRoundTripsThroughJSON() throws {
        let journal = CallJournal(entries: [entry("2026-12-24", result: .right)])
        let data = try JSONEncoder().encode(journal)
        XCTAssertEqual(try JSONDecoder().decode(CallJournal.self, from: data), journal)
    }
}
