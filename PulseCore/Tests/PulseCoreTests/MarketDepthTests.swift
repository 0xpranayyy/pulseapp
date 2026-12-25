import XCTest
@testable import PulseCore

/// The lower half of the market page: what money buys, the trade circles,
/// and outcomes that are dates.
final class MarketDepthTests: XCTestCase {
    private func level(_ price: Double, _ size: Double) -> OrderBookLevel { OrderBookLevel(price: price, size: size) }

    // MARK: What your money buys

    func testMoneyClimbsTheOffers() throws {
        // $10 at 1¢, then $90 at 3¢.
        let curve = try XCTUnwrap(MoneyCurve(asks: [level(0.03, 5_000), level(0.01, 1_000)], budget: 100))
        XCTAssertEqual(curve.steps.map(\.price), [0.01, 0.03])
        XCTAssertEqual(curve.shares, 4_000, accuracy: 0.001)
        XCTAssertEqual(curve.average, 0.025, accuracy: 1e-9)
        XCTAssertEqual(curve.verdict, .steep(2.5))
        XCTAssertTrue(curve.isFilled)
    }

    func testADeepMarketStaysAtItsBestPrice() throws {
        let deep = try XCTUnwrap(MoneyCurve(asks: [level(0.64, 1_000_000)], budget: 1_000))
        XCTAssertEqual(deep.verdict, .steady)
        XCTAssertEqual(deep.average, 0.64, accuracy: 1e-9)
        let rising = try XCTUnwrap(MoneyCurve(asks: [level(0.50, 1_000), level(0.56, 10_000)], budget: 1_000))
        XCTAssertEqual(rising.verdict, .climbs)
    }

    func testAThinMarketSaysWhereItRunsOut() throws {
        let thin = try XCTUnwrap(MoneyCurve(asks: [level(0.5, 100)], budget: 1_000))
        XCTAssertEqual(thin.verdict, .runsOut(50))
        XCTAssertNil(MoneyCurve(asks: [], budget: 100))
        XCTAssertNil(MoneyCurve(asks: [level(0.5, 0)], budget: 100))
        XCTAssertNil(MoneyCurve(asks: [level(0.5, 10)], budget: 0))
    }

    func testTheOtherSidesOffersAreTheBidsMirrored() throws {
        let book = OrderBook(bids: [level(0.002, 500), level(0.001, 900)], asks: [level(0.003, 100)])
        XCTAssertEqual(book.mirroredAsks.map(\.price), [0.998, 0.999])
        XCTAssertEqual(try XCTUnwrap(MoneyCurve(asks: book.mirroredAsks, budget: 10)).best, 0.998)
    }

    // MARK: Trade circles

    private func trades(_ sizes: [Double], every seconds: Int = 300) throws -> [MarketTrade] {
        try sizes.enumerated().map { index, size in
            try JSONDecoder().decode(MarketTrade.self, from: Data("""
            {"proxy_wallet": "0x\(index)", "side": "BUY", "size": \(size), "price": 0.5, "timestamp": \(1_800_000_000 + index * seconds),
             "outcome_index": \(index % 2), "transaction_hash": "0xabc\(index)"}
            """.utf8))
        }
    }

    func testCirclesStayInsideAndApart() throws {
        var sizes = (0..<99).map { Double(($0 * 37) % 60 + 1) }
        sizes.append(45_000)
        let list = try trades(sizes)
        let cloud = try XCTUnwrap(TradeCloud(trades: list, width: 393, height: 230))
        XCTAssertEqual(cloud.dots.count, 100)
        for dot in cloud.dots {
            XCTAssertGreaterThanOrEqual(dot.x - dot.radius, -0.01)
            XCTAssertLessThanOrEqual(dot.x + dot.radius, 393.01)
            XCTAssertGreaterThanOrEqual(dot.y - dot.radius, -0.01)
            XCTAssertLessThanOrEqual(dot.y + dot.radius, 230.01)
        }
        for (i, a) in cloud.dots.enumerated() {
            for b in cloud.dots.dropFirst(i + 1) {
                let distance = ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
                XCTAssertGreaterThan(distance, a.radius + b.radius - 1, "circles overlap")
            }
        }
        XCTAssertEqual(cloud.labelled?.trade, 99)
        XCTAssertEqual(cloud, TradeCloud(trades: list, width: 393, height: 230), "the same trades land in the same places")
    }

    func testSmallTradesArentDrawnAsBigOnes() throws {
        let cloud = try XCTUnwrap(TradeCloud(trades: trades([4, 6, 8, 10, 40]), width: 393, height: 230))
        XCTAssertNil(cloud.labelled)
        XCTAssertLessThan(cloud.dots.map(\.radius).max() ?? 0, 15)
        XCTAssertNil(TradeCloud(trades: try trades([5, 5]), width: 393, height: 230), "too few to draw")
        XCTAssertEqual(TradeCloud.small(try trades([10, 20, 60])), 2)
    }

    func testTradesAtOneMomentStillSpread() throws {
        let cloud = try XCTUnwrap(TradeCloud(trades: trades(Array(repeating: 900, count: 12), every: 0), width: 393, height: 230))
        XCTAssertEqual(Set(cloud.dots.map { "\(Int($0.x)),\(Int($0.y))" }).count, 12)
    }

    // MARK: Dates

    private func event(_ markets: [(title: String, closed: Bool, ends: String, yes: Double)]) throws -> Event {
        let list = markets.enumerated().map { index, m in
            """
            {"id": "\(index)", "question": "q", "groupItemTitle": "\(m.title)", "closed": \(m.closed), "endDate": "\(m.ends)T00:00:00Z",
             "outcomes": "[\\"Yes\\", \\"No\\"]", "outcomePrices": "[\\"\(m.yes)\\", \\"\(1 - m.yes)\\"]"}
            """
        }
        return try JSONDecoder().decode(Event.self, from: Data(#"{"id": "e", "title": "By…?", "markets": [\#(list.joined(separator: ","))]}"#.utf8))
    }

    /// The real Variational listing: the June date's own end date is October.
    func testDatesAreReadFromTheirNamesInOrder() throws {
        let dated = try XCTUnwrap(DatedOutcomes(event([
            ("December 31, 2025", true, "2026-01-01", 0), ("December 31, 2026", false, "2027-01-01", 0.0025),
            ("November 30, 2026", true, "2026-12-01", 0), ("October 31, 2026", true, "2026-11-01", 0),
            ("September 30, 2026", true, "2026-10-01", 0), ("June 30, 2026", true, "2026-10-01", 0),
        ])))
        XCTAssertEqual(dated.entries.map { $0.market.groupItemTitle },
                       ["December 31, 2025", "June 30, 2026", "September 30, 2026", "October 31, 2026", "November 30, 2026", "December 31, 2026"])
        XCTAssertEqual(dated.open.count, 1)
        XCTAssertEqual(dated.passedAnswer, "No")
    }

    func testAMissingYearIsTheOneBeforeTheMarketEnds() throws {
        let dated = try XCTUnwrap(DatedOutcomes(event([
            ("September 30", true, "2027-01-01", 0), ("December 31", false, "2027-01-01", 0.1), ("June 30, 2027", false, "2027-07-01", 0.2),
        ])))
        XCTAssertEqual(dated.entries.map { $0.market.groupItemTitle }, ["September 30", "December 31", "June 30, 2027"])
    }

    func testMixedAnswersAndOtherListsAreLeftAlone() throws {
        let mixed = try XCTUnwrap(DatedOutcomes(event([
            ("July 18", true, "2026-07-18", 1), ("July 20", true, "2026-07-20", 0), ("July 31", false, "2026-08-01", 0.5)])))
        XCTAssertNil(mixed.passedAnswer)
        XCTAssertNil(try DatedOutcomes(event([("JD Vance", false, "2028-11-08", 0.2), ("June 30", false, "2026-07-01", 0.2)])))
        XCTAssertNil(try DatedOutcomes(event([("June 30", true, "2026-07-01", 0), ("July 31", true, "2026-08-01", 0)])), "nothing left to trade")
        XCTAssertNil(try DatedOutcomes(event([("May 2 seats", false, "2026-07-01", 0), ("June 3 seats", false, "2026-08-01", 0)])))
    }
}
