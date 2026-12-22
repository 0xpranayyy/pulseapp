import XCTest
@testable import PulseCore

final class ReceiptAmountsTests: XCTestCase {
    private func position() throws -> Position {
        try JSONDecoder().decode(Position.self, from: Data("""
        {"current_size":40,"avg_price":0.35,"entry_cost_usdc":14,"entry_fees_usdc":0.25,
         "total_cost_usdc":14.25,"current_price":0.4,"current_value":16,"total_size":100}
        """.utf8))
    }

    func testHoldingIncludesEntryFeesOnceAndTracksRepricing() throws {
        let snapshot = ReceiptAmounts(position: try position().repriced(at: 0.5))
        XCTAssertEqual(snapshot.value, 20)
        XCTAssertEqual(snapshot.gain, 5.75)
        XCTAssertEqual(snapshot.payout, 40)
        XCTAssertEqual(snapshot.profitIfWon, 25.75)
    }

    func testBuyUsesOnlyMatchedShares() throws {
        let fill = try XCTUnwrap(ReceiptAmounts(side: .buy, shares: 40, dollars: 14, midpoint: 0.4,
                                              schedule: .none, prior: try position()))
        XCTAssertEqual(fill.entry, 0.35)
        XCTAssertEqual(fill.value, 16)
        XCTAssertEqual(fill.gain, 2)
        XCTAssertEqual(try XCTUnwrap(fill.returnPercent), 14.285714, accuracy: 0.00001)
        XCTAssertEqual(fill.profitIfWon, 26)
    }

    func testPartialSaleProratesBasisAndDoesNotShowPayout() throws {
        let fill = try XCTUnwrap(ReceiptAmounts(side: .sell, shares: 20, dollars: 10, midpoint: nil,
                                              schedule: FeeSchedule(builderTakerBps: 100), prior: try position()))
        XCTAssertEqual(fill.cost, 7.125)
        XCTAssertEqual(fill.remaining, 20)
        XCTAssertEqual(fill.proceeds, 9.9)
        XCTAssertEqual(try XCTUnwrap(fill.gain), 2.775, accuracy: 0.00001)
        XCTAssertNil(fill.payout)
        XCTAssertNil(fill.profitIfWon)
    }

    func testUnknownAmountsAreNotZero() throws {
        let incomplete = try JSONDecoder().decode(Position.self, from: Data(#"{"current_size":7}"#.utf8))
        let snapshot = ReceiptAmounts(position: incomplete)
        XCTAssertNil(snapshot.value)
        XCTAssertNil(snapshot.gain)
        XCTAssertNil(snapshot.fees)
        XCTAssertNil(snapshot.profitIfWon)
        XCTAssertNil(ReceiptAmounts(side: .buy, shares: 0, dollars: 1, midpoint: nil, schedule: .none, prior: nil))
        let sale = ReceiptAmounts(side: .sell, shares: 11, dollars: 6, midpoint: nil, schedule: .none, prior: incomplete)
        XCTAssertNil(sale?.remaining)
        XCTAssertNil(sale?.gain)
    }
}
