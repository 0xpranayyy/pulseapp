import XCTest
@testable import PulseCore

/// A list shown again after a market must not step the score back.
final class SeenScoreTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func game(_ score: String) throws -> Event {
        let json = #"{"id":"1","live":true,"score":"\#(score)","period":"Q2","elapsed":"02:43"}"#
        return try JSONDecoder().decode(Event.self, from: Data(json.utf8))
    }

    private func seen(_ score: String, ago: TimeInterval) -> SeenScore {
        SeenScore(score: score, period: "Q2", elapsed: "02:08", live: true, ended: false, at: now.addingTimeInterval(-ago))
    }

    func testMorePointsWin() throws {
        let event = try game("45-33").withSeenScore(seen("47-35", ago: 60), now: now)
        XCTAssertEqual(event.score, "47-35")
        XCTAssertEqual(event.elapsed, "02:08")
    }

    func testAListThatMovedOnIsKept() throws {
        XCTAssertEqual(try game("49-35").withSeenScore(seen("47-35", ago: 5), now: now).score, "49-35")
    }

    func testTheSameScoreTakesOnlyAFreshClock() throws {
        XCTAssertEqual(try game("47-35").withSeenScore(seen("47-35", ago: 5), now: now).elapsed, "02:08")
        XCTAssertEqual(try game("47-35").withSeenScore(seen("47-35", ago: 40), now: now).elapsed, "02:43")
    }

    func testAnOldScoreIsForgotten() throws {
        XCTAssertEqual(try game("45-33").withSeenScore(seen("47-35", ago: 300), now: now).score, "45-33")
    }

    func testAScoreThatIsNotAPairNeedsToBeFresh() throws {
        XCTAssertEqual(try game("6-4, 2-1").withSeenScore(seen("6-4, 3-1", ago: 5), now: now).score, "6-4, 3-1")
        XCTAssertEqual(try game("6-4, 3-2").withSeenScore(seen("6-4, 3-1", ago: 60), now: now).score, "6-4, 3-2")
    }
}
