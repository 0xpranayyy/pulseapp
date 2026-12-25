import XCTest
@testable import PulseCore

final class OtherSideTests: XCTestCase {

    // MARK: Links

    func testALinkSurvivesTheTrip() throws {
        let sent = try XCTUnwrap(SideLink(eventId: "1543101", marketId: "7739343", side: .no, name: "Zoë O’Neil"))
        XCTAssertEqual(SideLink(url: sent.url), sent)
        XCTAssertTrue(sent.url.absoluteString.hasPrefix("https://www.pulseswipe.online/side#"))
        let query = try XCTUnwrap(URLComponents(url: sent.url, resolvingAgainstBaseURL: false)?.percentEncodedFragment)
        XCTAssertEqual(SideLink(url: try XCTUnwrap(URL(string: "pulse://side?\(query)"))), sent)
    }

    func testAReplyIsTheOtherSideOfTheSamePick() throws {
        let sent = try link()
        let reply = try XCTUnwrap(sent.reply(from: "Ana"))
        XCTAssertEqual(reply.key, sent.key)
        XCTAssertEqual(reply.side, .no)
        XCTAssertTrue(reply.isReply)
        XCTAssertNil(reply.reply(from: "Sam"))
        XCTAssertEqual(SideLink(url: reply.url), reply)
    }

    func testBrokenOrForeignLinksOpenNothing() {
        let good = "e=1&m=2&s=0&n=Sam&k=abcdefgh23"
        for text in [
            "https://evil.example/side?\(good)",
            "https://www.pulseswipe.online.evil.example/side?\(good)",
            "http://www.pulseswipe.online/side?\(good)",
            "https://www.pulseswipe.online/other?\(good)",
            "pulse://oauth?\(good)",
            "pulse://side?e=1&m=2&s=2&n=Sam&k=abcdefgh23",
            "pulse://side?e=1&m=../2&s=0&n=Sam&k=abcdefgh23",
            "pulse://side?e=1&m=2&s=0&n=Sam&k=short",
            "pulse://side?e=1&m=2&s=0&n=&k=abcdefgh23",
            "pulse://side?e=1&m=2&m=3&s=0&n=Sam&k=abcdefgh23",
            "pulse://side?e=1&m=2&s=0&k=abcdefgh23&n=" + String(repeating: "a", count: 600),
        ] {
            XCTAssertNil(URL(string: text).flatMap(SideLink.init(url:)), text)
        }
    }

    func testANameIsOnlyEverAName() {
        XCTAssertEqual(FriendName.clean("  Sam \n Lee "), "Sam Lee")
        XCTAssertEqual(FriendName.clean("प्रणय"), "प्रणय")
        XCTAssertEqual(FriendName.clean("محمد"), "محمد")
        XCTAssertEqual(FriendName.clean("Jean-Luc"), "Jean-Luc")
        XCTAssertEqual(FriendName.clean("win.example/x"), "winexamplex")
        XCTAssertEqual(FriendName.clean("\u{202E}Sam"), "Sam")
        XCTAssertEqual(FriendName.clean(String(repeating: "a", count: 50))?.count, FriendName.limit)
        XCTAssertNil(FriendName.clean("123"))
        XCTAssertNil(FriendName.clean("$$$"))
        XCTAssertNil(FriendName.clean(nil))
        XCTAssertNil(FriendName.clean("a" + String(repeating: "\u{0301}", count: 40)))
    }

    // MARK: The journal

    func testAFriendJoinsAndTheMarketSettlesIt() throws {
        var journal = SideJournal()
        let sent = try link()
        journal.add(pick(sent, side: .yes, friend: nil))
        XCTAssertEqual(journal.waiting.count, 1)
        XCTAssertTrue(journal.friends.isEmpty, "nobody has answered yet")

        let on = try XCTUnwrap(journal.accept(try XCTUnwrap(sent.reply(from: "Sam"))))
        XCTAssertEqual(on.friend, "Sam")
        XCTAssertTrue(journal.waiting.isEmpty)
        XCTAssertEqual(journal.score(with: "sam").open, 1)

        XCTAssertTrue(journal.resolve(with: try market(closed: false, first: "0.99")).isEmpty, "still open")
        let settled = journal.resolve(with: try market(closed: true, first: "1"))
        XCTAssertEqual(settled.first?.result, .right)
        XCTAssertEqual(settled.first?.winner, "76ers")
        XCTAssertEqual(journal.score(with: "Sam"), FriendScore(name: "Sam", you: 1, them: 0, open: 0))
        XCTAssertTrue(journal.resolve(with: try market(closed: true, first: "1")).isEmpty, "only once")
    }

    func testAPickNobodyAnsweredNeverScores() throws {
        var journal = SideJournal()
        journal.add(pick(try link(), side: .yes, friend: nil))
        XCTAssertTrue(journal.resolve(with: try market(closed: true, first: "1")).isEmpty)
        XCTAssertTrue(journal.friends.isEmpty)
        XCTAssertTrue(journal.waiting.isEmpty, "it is over, so it isn't waiting")
    }

    func testAGroupEachGetTheirOwn() throws {
        var journal = SideJournal()
        let sent = try link()
        journal.add(pick(sent, side: .yes, friend: nil))
        for name in ["Sam", "Ana", "SAM"] { journal.accept(try XCTUnwrap(sent.reply(from: name))) }
        XCTAssertEqual(journal.picks.count, 2, "Sam twice is one Sam")
        journal.resolve(with: try market(closed: true, first: "0"))
        XCTAssertEqual(Set(journal.friends.map(\.name)), ["Sam", "Ana"])
        XCTAssertTrue(journal.friends.allSatisfy { $0.you == 0 && $0.them == 1 })
    }

    func testAReplyHasToAnswerSomethingYouSent() throws {
        var journal = SideJournal()
        let sent = try link()
        XCTAssertNil(journal.accept(try XCTUnwrap(sent.reply(from: "Sam"))), "never sent")
        journal.add(pick(sent, side: .yes, friend: nil))
        XCTAssertNil(journal.accept(sent), "an invite is not a reply")
        XCTAssertNil(journal.accept(try XCTUnwrap(SideLink(eventId: "1", marketId: "2", side: .yes, name: "Sam", key: sent.key, isReply: true))),
                     "the same side")
        XCTAssertNil(journal.accept(try XCTUnwrap(SideLink(eventId: "1", marketId: "3", side: .no, name: "Sam", key: sent.key, isReply: true))),
                     "another market")
    }

    func testYourOwnLinkAndOneAlreadyTakenAreKnown() throws {
        var mine = SideJournal(), theirs = SideJournal()
        let sent = try link()
        mine.add(pick(sent, side: .yes, friend: nil))
        theirs.add(pick(sent, side: .no, friend: "Sam"))
        XCTAssertTrue(mine.isMine(sent)); XCTAssertFalse(mine.hasTaken(sent))
        XCTAssertTrue(theirs.hasTaken(sent)); XCTAssertFalse(theirs.isMine(sent))
        XCTAssertFalse(theirs.add(pick(sent, side: .no, friend: "sam")), "taking it twice changes nothing")
    }

    func testAnEvenSettlementScoresNobody() throws {
        var journal = SideJournal()
        journal.add(pick(try link(), side: .no, friend: "Sam"))
        XCTAssertEqual(journal.resolve(with: try market(closed: true, first: "0.5")).first?.result, .void)
        XCTAssertEqual(journal.score(with: "Sam"), FriendScore(name: "Sam", you: 0, them: 0, open: 0))
    }

    func testTheJournalKeepsAcrossLaunches() throws {
        var journal = SideJournal()
        journal.add(pick(try link(), side: .no, friend: "Sam"))
        journal.resolve(with: try market(closed: true, first: "0"))
        XCTAssertEqual(try JSONDecoder().decode(SideJournal.self, from: JSONEncoder().encode(journal)), journal)
    }

    // MARK: Words

    func testTheWordsReadForTeamsAndForYesAndNo() throws {
        XCTAssertEqual(SideWords.says("Sam", "76ers"), "Sam says 76ers.")
        XCTAssertEqual(SideWords.says("Sam", "Yes"), "Sam says yes.")
        XCTAssertEqual(SideWords.take("Lakers"), "Take Lakers")
        XCTAssertEqual(SideWords.take("No"), "Say no")
        XCTAssertEqual(SideWords.invite(mine: "76ers", title: "76ers vs. Lakers"),
                       "76ers vs. Lakers: I say 76ers. Take the other side?")
        XCTAssertEqual(SideWords.reply(mine: "No", title: "Will it rain?"), "I’m in. Will it rain? I say no.")
        var journal = SideJournal()
        journal.add(pick(try link(), side: .no, friend: "Sam"))
        let settled = try XCTUnwrap(journal.resolve(with: try market(closed: true, first: "1")).first)
        XCTAssertEqual(SideWords.outcome(settled).headline, "It’s 76ers.")
        XCTAssertEqual(SideWords.outcome(settled).line, "Sam called it.")
    }

    // MARK: Fixtures

    private func link() throws -> SideLink {
        try XCTUnwrap(SideLink(eventId: "1", marketId: "2", side: .yes, name: "Sam", key: "abcdefgh23"))
    }

    private func pick(_ link: SideLink, side: CallSide, friend: String?) -> SidePick {
        SidePick(key: link.key, eventId: link.eventId, marketId: link.marketId, title: "76ers vs. Lakers", side: side,
                 mine: side == .yes ? "76ers" : "Lakers", theirs: side == .yes ? "Lakers" : "76ers",
                 friend: friend, madeAt: Date(timeIntervalSince1970: 1_800_000_000), endsAt: nil)
    }

    private func market(closed: Bool, first: String) throws -> Market {
        let second = String(1 - (Double(first) ?? 0))
        let json = #"{"id":"2","closed":\#(closed),"outcomes":"[\"76ers\",\"Lakers\"]","outcomePrices":"[\"\#(first)\",\"\#(second)\"]"}"#
        return try JSONDecoder().decode(Market.self, from: Data(json.utf8))
    }

    func testTheResultIsWordedForTheFriend() {
        func pick(_ result: CallResult) -> SidePick {
            SidePick(key: "abcdefgh23", eventId: "1", marketId: "2", title: "76ers vs. Lakers", side: .no,
                     mine: "Lakers", theirs: "76ers", friend: "Sam", endsAt: nil, result: result)
        }
        func score(_ you: Int, _ them: Int) -> FriendScore { FriendScore(name: "Sam", you: you, them: them, open: 0) }
        XCTAssertEqual(SideWords.result(pick(.right), score: score(3, 2)), "76ers vs. Lakers: it’s Lakers. I called it. 3–2 to me.")
        XCTAssertEqual(SideWords.result(pick(.wrong), score: score(1, 2)), "76ers vs. Lakers: it’s 76ers. You called it. 2–1 to you.")
        XCTAssertEqual(SideWords.result(pick(.wrong), score: score(2, 2)), "76ers vs. Lakers: it’s 76ers. You called it. 2–2.")
        XCTAssertEqual(SideWords.result(pick(.void), score: score(0, 0)), "76ers vs. Lakers: no winner. Nobody scores.")
    }
}
