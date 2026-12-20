import XCTest
@testable import PulseCore

final class PortfolioRepricingTests: XCTestCase {
    private func position(
        token: String = "t1", size: Double = 100, price: Double = 0.40,
        cost: Double = 35, unrealized: Double = 5, total: Double = 7, redeemable: Bool = false
    ) throws -> Position {
        let json = """
        {"proxy_wallet":"0xabc","token_id":"\(token)","condition_id":"0xc",
         "current_size":\(size),"avg_price":0.35,"entry_cost_usdc":\(cost),"entry_fees_usdc":0,
         "total_cost_usdc":\(cost),"current_price":\(price),"current_value":\(size * price),
         "total_size":\(size),"realized_pnl":2,"unrealized_pnl":\(unrealized),"total_pnl":\(total),
         "percent_pnl":14.28,"percent_realized_pnl":0,"status":"OPEN","redeemable":\(redeemable),
         "mergeable":false,"negative_risk":false,"archived":false}
        """
        return try JSONDecoder().decode(Position.self, from: Data(json.utf8))
    }

    func testRepricingMovesOnlyTheMark() throws {
        let p = try position().repriced(at: 0.55)
        XCTAssertEqual(p.currentPrice, 0.55, accuracy: 1e-9)
        XCTAssertEqual(p.currentValue, 55, accuracy: 1e-9)
        XCTAssertEqual(p.unrealizedPnl, 20, accuracy: 1e-9)   // 5 + 0.15 × 100
        XCTAssertEqual(p.totalPnl, 22, accuracy: 1e-9)
        XCTAssertEqual(p.percentPnl, 20 / 35 * 100, accuracy: 1e-9)
        XCTAssertEqual(p.realizedPnl, 2, accuracy: 1e-9)
        XCTAssertEqual(p.totalCostUsdc, 35, accuracy: 1e-9)
    }

    func testSettledAndInvalidPricesAreIgnored() throws {
        let settled = try position(redeemable: true)
        XCTAssertEqual(settled.repriced(at: 0.9), settled)
        let open = try position()
        XCTAssertEqual(open.repriced(at: .nan), open)
        XCTAssertEqual(open.repriced(at: 1.4), open)
        XCTAssertEqual(open.repriced(at: 0.40), open)
    }

    func testPortfolioDropsStaleReportedValueOnlyWhenSomethingMoved() throws {
        let base = Portfolio(positions: [try position(), try position(token: "t2", price: 0.8)],
                             reportedValue: 120, availableBalance: 10)
        let same = base.repriced(["t1": 0.40, "zz": 0.5])
        XCTAssertEqual(same.reportedValue, 120)

        let moved = base.repriced(["t1": 0.50])
        XCTAssertNil(moved.reportedValue)
        XCTAssertEqual(moved.totalValue, 50 + 80, accuracy: 1e-9)
        XCTAssertEqual(moved.availableBalance, 10)
        XCTAssertEqual(moved.byValue.first?.tokenId, "t2")
    }
}
