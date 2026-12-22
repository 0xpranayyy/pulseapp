import XCTest
import PulseCore

final class HoldingTradeTests: XCTestCase {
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
