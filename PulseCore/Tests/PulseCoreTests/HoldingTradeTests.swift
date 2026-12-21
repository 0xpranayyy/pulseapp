import XCTest
import PulseCore

final class HoldingTradeTests: XCTestCase {
    func testMatchHeldOutcomeAcrossMarkets() throws {
        let json = """
        {"id":"event","markets":[
          {"id":"first","clobTokenIds":["a","b"]},
          {"id":"second","version":"v2","positionIds":["c","d"],"clobTokenIds":["old","other"]}
        ]}
        """
        let event = try JSONDecoder().decode(Event.self, from: Data(json.utf8))
        XCTAssertEqual(event.marketHolding("a")?.id, "first")
        XCTAssertEqual(event.marketHolding("d")?.noTokenId, "d")
        XCTAssertNil(event.marketHolding("old"))
        XCTAssertNil(event.marketHolding(""))
        XCTAssertNil(event.marketHolding("unknown"))
    }

    func testTicketPricesKeepSubCentTicks() {
        XCTAssertEqual(Format.tradePrice(0.0001), "0.01¢")
        XCTAssertEqual(Format.tradePrice(0.0025), "0.25¢")
        XCTAssertEqual(Format.tradePrice(0.9985), "99.85¢")
        XCTAssertEqual(Format.tradePrice(0.999), "99.9¢")
        XCTAssertEqual(Format.tradePrice(0.42), "42¢")
        XCTAssertEqual(Format.tradePrice(nil), "—")
    }

    func testSellPresetPrecision() {
        XCTAssertEqual(OrderValidator.sellPreset(held: 0.29, percent: 100), "0.29")
        XCTAssertEqual(OrderValidator.sellPreset(held: 12.999, percent: 100), "12.99")
        XCTAssertEqual(OrderValidator.sellPreset(held: 5.55, percent: 50), "2.77")
        XCTAssertNil(OrderValidator.sellPreset(held: 0.01, percent: 25))
        XCTAssertNil(OrderValidator.sellPreset(held: .infinity, percent: 100))
        XCTAssertNil(OrderValidator.sellPreset(held: nil, percent: 100))
        XCTAssertNil(OrderValidator.sellPreset(held: 10, percent: 101))
    }
}
