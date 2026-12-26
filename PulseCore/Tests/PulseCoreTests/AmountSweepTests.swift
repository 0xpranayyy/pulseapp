import XCTest
@testable import PulseCore

/// The amounts that get signed, against whole-number arithmetic: binary
/// fractions once turned a sale of 2.28 shares into 2.27.
final class AmountSweepTests: XCTestCase {
    func testSignedAmountsAreExactAtEveryPrice() throws {
        for (tick, scale) in [(0.01, 100), (0.001, 1000)] {
            for p in stride(from: 1, to: scale, by: scale == 100 ? 1 : 7) {
                let price = OrderValidator.snapToTick(price: Double(p) / Double(scale), tick: tick)
                var c = 1
                while c < 1_000_000 {
                    for side in [OrderSide.sell, .buy] {
                        let made = try OrderAmounts.make(side: side, price: price, size: Double(c) / 100, tickSize: tick)
                        let shares = side == .sell ? made.makerAmount : made.takerAmount
                        let cash = side == .sell ? made.takerAmount : made.makerAmount
                        guard shares == String(c * 10_000), cash == String(p * c * (10_000 / scale)) else {
                            return XCTFail("\(side) \(Double(c) / 100) at \(price) signed \(shares) for \(cash)")
                        }
                    }
                    c += max(1, c / 9)
                }
            }
        }
    }

    func testRoundingDownKeepsEveryCent() {
        for c in 1...50_000 {
            let value = Double(c) / 100
            guard OrderAmounts.spendableDollars(value) == value, PUSD.baseUnits(value) == UInt64(c * 10_000) else {
                return XCTFail("\(value) lost a cent")
            }
        }
    }
}
