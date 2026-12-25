import XCTest
@testable import PulseCore

/// Figures no server should send, which must never stop the app.
final class NoTrapTests: XCTestCase {
    private struct Row: Decodable { let count: LenientInt?; let price: LenientDouble? }

    private func row(_ json: String) throws -> Row { try JSONDecoder().decode(Row.self, from: Data(json.utf8)) }

    func testOddWholeNumbersAreDropped() throws {
        XCTAssertNil(try row(#"{"count": 1e30}"#).count?.value)
        XCTAssertNil(try row(#"{"count": "1e30"}"#).count?.value)
        XCTAssertNil(try row(#"{"count": "nan"}"#).count?.value)
        XCTAssertNil(try row(#"{"count": "inf"}"#).count?.value)
        XCTAssertEqual(try row(#"{"count": 12.9}"#).count?.value, 12)
        XCTAssertEqual(try row(#"{"count": "7"}"#).count?.value, 7)
    }

    func testPricesAreAlwaysNumbers() throws {
        XCTAssertNil(try row(#"{"price": "NaN"}"#).price?.value)
        XCTAssertNil(try row(#"{"price": "inf"}"#).price?.value)
        XCTAssertEqual(try row(#"{"price": "0.42"}"#).price?.value, 0.42)
    }

    func testFormattingSurvivesHugeFigures() {
        for value in [1e25, -1e25, .greatestFiniteMagnitude, .infinity, .nan, -0.0] {
            _ = Format.currency(value); _ = Format.compactCurrency(value); _ = Format.multiplier(value)
            _ = Format.returnRate(value); _ = Format.probability(value); _ = Format.complementProbability(value)
            _ = Format.cents(value); _ = Format.preciseCents(value); _ = Format.tradePrice(value)
            _ = Format.probabilityChange(value); _ = Format.shares(value); _ = Format.compactShares(value)
        }
        XCTAssertEqual(Double.nan.whole, 0)
        XCTAssertEqual((2.5).whole, 3)
        XCTAssertGreaterThan(1e40.whole, 1_000_000_000)
    }

    func testAnImpossibleAmountIsRefused() {
        XCTAssertNil(PUSD.baseUnits(1e25))
        XCTAssertEqual(PUSD.baseUnits(1.5), 1_500_000)
    }
}
