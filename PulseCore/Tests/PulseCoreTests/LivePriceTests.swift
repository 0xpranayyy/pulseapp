import XCTest
@testable import PulseCore

/// Polymarket's rule for the price it shows, and live prices reaching the
/// markets that display them.
final class LivePriceTests: XCTestCase {

    func testMidpointWhenTheBookIsTight() {
        XCTAssertEqual(LivePrice.display(mid: nil, spread: nil, last: 0.34), 0.34)
        XCTAssertEqual(LivePrice.display(mid: 0.45, spread: 0.02, last: 0.40), 0.45)
        XCTAssertEqual(LivePrice.display(mid: 0.45, spread: 0.10, last: 0.40), 0.45, "10¢ exactly is still tight")
    }

    func testLastTradeWhenTheSpreadIsWide() {
        XCTAssertEqual(LivePrice.display(mid: 0.50, spread: 0.40, last: 0.12), 0.12)
        // No trade yet: the midpoint is all there is.
        XCTAssertEqual(LivePrice.display(mid: 0.50, spread: 0.40, last: nil), 0.50)
    }

    private func event() throws -> Event {
        try JSONDecoder().decode(Event.self, from: Data("""
            {"id": "e", "title": "Who wins?", "markets": [
              {"id": "a", "outcomes": "[\\"Yes\\", \\"No\\"]", "outcomePrices": "[\\"0.0155\\", \\"0.9845\\"]",
               "clobTokenIds": "[\\"ta\\", \\"na\\"]", "bestBid": 0.001, "bestAsk": 0.031, "lastTradePrice": 0.007},
              {"id": "b", "outcomes": "[\\"Yes\\", \\"No\\"]", "outcomePrices": "[\\"0.6\\", \\"0.4\\"]",
               "clobTokenIds": "[\\"tb\\", \\"nb\\"]", "bestBid": 0.2, "bestAsk": 0.9, "lastTradePrice": 0.55}
            ]}
            """.utf8))
    }

    func testGammaBookFollowsTheSameRule() throws {
        let markets = try XCTUnwrap(try event().markets)
        XCTAssertEqual(try XCTUnwrap(markets[0].yesProbability), 0.016, accuracy: 1e-9, "tight: the mid")
        XCTAssertEqual(markets[1].yesProbability, 0.55, "70¢ wide: the last trade")
    }

    func testLivePricesReplaceGammasAndOnlyWhereGiven() throws {
        // Measured 2026-12-18: Gamma said 1.55%, the CLOB's midpoint 0.75%.
        let live = try event().withLivePrices(["ta": 0.0075])
        XCTAssertEqual(live.markets?[0].yesProbability, 0.0075)
        XCTAssertEqual(live.markets?[1].yesProbability, 0.55, "no live price: Gamma's stands")
        XCTAssertEqual(try event().yesTokenIds, ["ta", "tb"])
    }

    func testFeedRefreshKeepsOvertimeGamesButSkipsFinishedBooks() throws {
        func tokens(_ flags: String) throws -> [String] {
            let json = """
            {"id":"e", \(flags), "endDate":"2020-01-01T00:00:00Z",
             "markets":[{"id":"m","clobTokenIds":["a","b"]}]}
            """
            return try JSONDecoder().decode(Event.self, from: Data(json.utf8)).displayedTokenIds
        }
        XCTAssertEqual(try tokens(#""live":true,"ended":false"#), ["a"])
        XCTAssertEqual(try tokens(#""live":true,"ended":true"#), [])
        XCTAssertEqual(try tokens(#""live":false"#), [])
    }

    func testSocketChangesGoAsOperations() throws {
        let add = try XCTUnwrap(MarketSocket.update(.subscribe, ["b", "a"]))
        XCTAssertEqual(add["operation"] as? String, "subscribe")
        XCTAssertEqual(add["assets_ids"] as? [String], ["a", "b"])
        XCTAssertNil(MarketSocket.update(.unsubscribe, []), "nothing to remove sends nothing")
    }
}

final class TagTitleTests: XCTestCase {
    private func tag(_ label: String) throws -> Tag {
        let json = #"{"id": 7, "label": "\#(label)", "slug": "x"}"#
        return try JSONDecoder().decode(Tag.self, from: Data(json.utf8))
    }

    func testEmojiIsStrippedFromChipLabels() throws {
        XCTAssertEqual(try tag("Today 🚀").title, "Today")
        XCTAssertEqual(try tag("Fed Rates").title, "Fed Rates")
        XCTAssertEqual(try tag("1H").title, "1H")
        XCTAssertEqual(try tag("India-Pakistan").title, "India-Pakistan")
        XCTAssertNil(try tag("🚀").title)
    }
}

final class OrderFillTests: XCTestCase {
    private func response(_ json: String) throws -> OrderPlacementResponse {
        try JSONDecoder().decode(OrderPlacementResponse.self, from: Data(json.utf8))
    }

    func testStatusesMapToWhatHappened() throws {
        XCTAssertEqual(try response(#"{"success":true,"orderID":"0x1","status":"matched"}"#).fill(isMarketOrder: false), .filled)
        XCTAssertEqual(try response(#"{"success":true,"orderID":"0x1","status":"live"}"#).fill(isMarketOrder: true), .resting)
        XCTAssertEqual(try response(#"{"success":true,"orderID":"0x1","status":"delayed"}"#).fill(isMarketOrder: true), .delayed)
        XCTAssertEqual(try response(#"{"success":true,"orderID":"0x1","status":"unmatched"}"#).fill(isMarketOrder: true), .unmatched)
        XCTAssertEqual(try response(#"{"success":true,"orderID":"0x1"}"#).fill(isMarketOrder: true), .unconfirmed)
        XCTAssertEqual(try response(#"{"success":true,"orderID":"0x1"}"#).fill(isMarketOrder: false), .unconfirmed)
    }

    func testReceiptUsesTheRequestedLeg() {
        let buy = OrderPlacementResponse(orderId: "1", status: "matched", makingAmount: 2, takingAmount: 5)
        XCTAssertEqual(buy.fill(isMarketOrder: true, requestedAmount: 2), .filled)
        XCTAssertEqual(buy.fill(isMarketOrder: true, requestedAmount: 3), .partial)
        XCTAssertEqual(buy.fill(isMarketOrder: false, requestedAmount: 5), .filled)
        XCTAssertEqual(buy.fill(isMarketOrder: false, requestedAmount: 6), .partial)
        let sell = OrderPlacementResponse(orderId: "2", status: "live", makingAmount: 3, takingAmount: 2)
        XCTAssertEqual(sell.fill(isMarketOrder: false, side: .sell, requestedAmount: 4), .partial)
        XCTAssertEqual(OrderPlacementResponse(orderId: "3", status: "unknown").fill(isMarketOrder: true), .unconfirmed)
    }

    func testMatchedAmountsDecodeFromStringsOrNumbers() throws {
        let r = try response(#"{"success":true,"orderID":"0x1","status":"matched","makingAmount":"10","takingAmount":28.57}"#)
        XCTAssertEqual(r.makingAmount, 10)
        XCTAssertEqual(r.takingAmount, 28.57)
        XCTAssertNil(try response(#"{"success":true,"makingAmount":"","takingAmount":"0"}"#).makingAmount)
    }
}

final class OrderBookLevelsTests: XCTestCase {
    func testSameLevelsIgnoresTimestampAndHash() {
        let levels = (bids: [OrderBookLevel(price: 0.41, size: 100)], asks: [OrderBookLevel(price: 0.43, size: 50)])
        let first = OrderBook(timestamp: "1", hash: "a", bids: levels.bids, asks: levels.asks)
        let second = OrderBook(timestamp: "2", hash: "b", bids: levels.bids, asks: levels.asks)
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(first.hasSameLevels(as: second))
    }

    func testDifferentSizeIsADifferentBook() {
        let first = OrderBook(bids: [OrderBookLevel(price: 0.41, size: 100)], asks: [])
        let second = OrderBook(bids: [OrderBookLevel(price: 0.41, size: 90)], asks: [])
        XCTAssertFalse(first.hasSameLevels(as: second))
    }
}
