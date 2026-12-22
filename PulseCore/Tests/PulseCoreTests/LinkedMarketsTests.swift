import XCTest
@testable import PulseCore

/// A soccer match keeps only its three results in the game itself; its
/// spreads, goals and the rest are linked listings. Captured live on
/// 2026-12-22 (Aston Villa vs. Leeds, trimmed to the fields Pulse reads).
final class LinkedMarketsTests: XCTestCase {
    private struct Capture: Decodable { let game: [Event]; let linked: [Event] }

    private func capture() throws -> Capture {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "Fixtures/soccer_game", withExtension: "json")
                ?? Bundle.module.url(forResource: "soccer_game", withExtension: "json"))
        return try JSONDecoder().decode(Capture.self, from: Data(contentsOf: url))
    }

    func testOnlyAGameWithFewMarketsLooksForLinkedOnes() throws {
        let c = try capture()
        let game = try XCTUnwrap(c.game.first)
        XCTAssertTrue(game.mayHaveLinkedMarkets)
        // A linked listing is a child, never a parent.
        XCTAssertFalse(try XCTUnwrap(c.linked.first).mayHaveLinkedMarkets)
    }

    func testMergedMatchHasEverySoccerSection() throws {
        let c = try capture()
        let merged = try XCTUnwrap(c.game.first).mergingLinked(c.linked)
        let ids = MarketBoard.groups(for: merged).map(\.id)
        for id in ["game", "spreads", "totals", "btts", "team_totals", "halftime", "first_half",
                   "exact_score", "first_to_score", "corners"] {
            XCTAssertTrue(ids.contains(id), "missing \(id) in \(ids)")
        }
        XCTAssertFalse(ids.contains("more"), "every soccer type should have a home: \(ids)")
        // Before merging, the match was only its result.
        XCTAssertEqual(MarketBoard.groups(for: try XCTUnwrap(c.game.first)).map(\.id), ["game"])
    }

    func testMergingKeepsEachMarketOnce() throws {
        let c = try capture()
        let game = try XCTUnwrap(c.game.first)
        let twice = game.mergingLinked(c.linked + c.linked + [game])
        let ids = (twice.markets ?? []).map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
        XCTAssertEqual(Array(ids.prefix(3)), (game.markets ?? []).map(\.id))
    }

    func testExactScoresLeadWithTheLikeliest() throws {
        let c = try capture()
        let merged = try XCTUnwrap(c.game.first).mergingLinked(c.linked)
        let scores = try XCTUnwrap(MarketBoard.groups(for: merged).first { $0.id == "exact_score" }).markets
        let p = scores.compactMap(\.yesProbability)
        XCTAssertEqual(p, p.sorted(by: >))
    }
}
