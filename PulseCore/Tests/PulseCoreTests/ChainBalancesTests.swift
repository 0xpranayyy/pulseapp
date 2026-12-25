import XCTest
@testable import PulseCore

final class ChainBalancesTests: XCTestCase {
    func testBalanceOfCalldata() {
        XCTAssertEqual(
            ChainBalances.balanceOfCall(holder: "0x3558FEC30A1661BB2DE3A90BF669EFB798A401A5"),
            "0x70a08231" + String(repeating: "0", count: 24) + "3558fec30a1661bb2de3a90bf669efb798a401a5"
        )
        XCTAssertNil(ChainBalances.balanceOfCall(holder: "0x1234"))
        XCTAssertNil(ChainBalances.balanceOfCall(holder: "0x" + String(repeating: "z", count: 40)))
    }

    func testAmountFromHex() {
        // 15.33 pUSD = 15_330_000 base units.
        XCTAssertEqual(ChainBalances.amount(fromHex: "0x" + String(repeating: "0", count: 56) + "00e9ead0", decimals: 6)!,
                       15.33, accuracy: 0.000_001)
        XCTAssertEqual(ChainBalances.amount(fromHex: "0x0", decimals: 6), 0)
        // An empty answer is not a zero balance.
        XCTAssertNil(ChainBalances.amount(fromHex: "0x", decimals: 6))
        XCTAssertNil(ChainBalances.amount(fromHex: "0xzz", decimals: 6))
        // Large balances keep their precision.
        XCTAssertEqual(ChainBalances.amount(fromHex: "0x24b588ad61f7", decimals: 6)!, 40_362_100.744_695, accuracy: 0.01)
    }

    func testOpenOrdersPageShapes() throws {
        let paged = #"{"limit":100,"next_cursor":"LTE=","count":1,"data":[{"id":"0xabc","status":"LIVE","side":"BUY","original_size":"10","size_matched":"2","price":"0.42","outcome":"Yes","created_at":1700000000}]}"#
        let page = try JSONDecoder().decode(OpenOrdersPage.self, from: Data(paged.utf8))
        XCTAssertEqual(page.data.count, 1)
        XCTAssertEqual(page.data[0].remainingSize, 8)
        XCTAssertEqual(page.nextCursor, OpenOrdersPage.end)

        let empty = #"{"limit":100,"next_cursor":"LTE=","count":0,"data":[]}"#
        XCTAssertTrue(try JSONDecoder().decode(OpenOrdersPage.self, from: Data(empty.utf8)).data.isEmpty)

        let bare = #"[{"id":"0xdef","price":"0.5"}]"#
        XCTAssertEqual(try JSONDecoder().decode(OpenOrdersPage.self, from: Data(bare.utf8)).data.first?.id, "0xdef")
    }

    func testServerReasonIsReadable() {
        XCTAssertEqual(APIError.serverReason(#"{"error":"not enough balance / allowance"}"#), "Not enough balance / allowance.")
        XCTAssertNil(APIError.serverReason("<html>bad gateway</html>"))
        XCTAssertEqual(APIError.http(status: 400, body: nil).userMessage, "Polymarket couldn’t process that request (error 400).")
    }

    /// Live: reads a real Polymarket wallet's pUSD. Skipped unless enabled.
    func testLiveMissingApprovalsOnAFreshAddress() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PULSE_LIVE_TESTS"] == "1")
        // An address that has never approved anything is missing all of them.
        let missing = await ChainBalances().missingApprovals(wallet: "0x000000000000000000000000000000000000dEaD")
        XCTAssertEqual(missing?.count, TradingApprovals.calls.count)
    }

    func testLiveCollateral() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PULSE_LIVE_TESTS"] == "1")
        let value = try await ChainBalances().collateral(of: "0x3558fec30a1661bb2de3a90bf669efb798a401a5")
        XCTAssertGreaterThanOrEqual(value, 0)
        print("live pUSD:", value)
    }
}

final class PriceHistoryFallbackTests: XCTestCase {
    func testQuietWindowNeedsAnEarlierPoint() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(DataService.needsEarlierPoint([], interval: .oneHour, now: now))
        // A point only inside the window: the line would start late.
        XCTAssertTrue(DataService.needsEarlierPoint([PricePoint(t: 999_000, p: 0.4)], interval: .oneHour, now: now))
        // A point before the window start: it can be carried in.
        XCTAssertFalse(DataService.needsEarlierPoint([PricePoint(t: 990_000, p: 0.4)], interval: .oneHour, now: now))
        XCTAssertFalse(DataService.needsEarlierPoint([PricePoint(t: 1, p: 0.4)], interval: .max, now: now))
    }
}
