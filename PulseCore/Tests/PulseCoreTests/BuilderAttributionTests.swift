import XCTest
@testable import PulseCore

/// Every order Pulse sends carries Pulse's builder code, so each trade is
/// attributed to Pulse's builder profile. These tests pin that down from
/// configuration to the signed struct to the request body.
final class BuilderAttributionTests: XCTestCase {

    private let pulse = "0xbf6c25151535c7ab13e362497953bb4dbd848abe07222e53bb075c936c179377"

    func testPulseCodeIsCompiledIn() {
        XCTAssertEqual(PulseConfiguration.pulseBuilderCode, pulse)
        XCTAssertTrue(PulseConfiguration.isValidBuilderCode(pulse))
        XCTAssertEqual(PulseConfiguration.default.builderField, pulse)
        XCTAssertEqual(PulseConfiguration().builderField, pulse, "a configuration built without arguments still attributes")
        XCTAssertTrue(PulseConfiguration.default.attributesOrders)
    }

    /// Whatever the build put in Info.plist, the app ends up with a valid
    /// code: its own when valid, Pulse's otherwise.
    func testBundleValueResolution() {
        let other = "0x" + String(repeating: "ab", count: 32)
        XCTAssertEqual(PulseConfiguration.resolveBuilderCode(bundleValue: pulse), pulse)
        XCTAssertEqual(PulseConfiguration.resolveBuilderCode(bundleValue: other), other)
        XCTAssertEqual(PulseConfiguration.resolveBuilderCode(bundleValue: "  \(pulse.uppercased().replacingOccurrences(of: "0X", with: "0x"))\n"), pulse,
                       "whitespace and case are normalised")
        for missing in [nil, "", "$(POLYMARKET_BUILDER_CODE)", "0x1234", "0xnothex", String(pulse.dropFirst(2)),
                        PolymarketOrder.zeroBytes32] as [String?] {
            XCTAssertEqual(PulseConfiguration.resolveBuilderCode(bundleValue: missing), pulse, "\(missing ?? "nil")")
        }
    }

    func testZeroAndMalformedCodesAreInvalid() {
        XCTAssertFalse(PulseConfiguration.isValidBuilderCode(PolymarketOrder.zeroBytes32), "zero means no attribution")
        XCTAssertFalse(PulseConfiguration.isValidBuilderCode(String(pulse.dropFirst(2))), "the 0x prefix is required")
        XCTAssertFalse(PulseConfiguration.isValidBuilderCode(pulse + "00"))
        XCTAssertFalse(PulseConfiguration(builderCode: nil).attributesOrders)
    }

    /// The code is part of what is signed and of what is sent.
    func testCodeIsSignedAndSent() throws {
        let order = PolymarketOrder(
            salt: 42, maker: "0x0000000000000000000000000000000000000001",
            signer: "0x0000000000000000000000000000000000000001", tokenId: "1234",
            makerAmount: "1000000", takerAmount: "2000000", side: .buy,
            signatureType: .eoa, timestamp: "1760000000000",
            builder: PulseConfiguration.default.builderField
        )
        XCTAssertEqual(order.builder, pulse)
        let unattributed = PolymarketOrder(
            salt: 42, maker: order.maker, signer: order.signer, tokenId: order.tokenId,
            makerAmount: order.makerAmount, takerAmount: order.takerAmount, side: .buy,
            signatureType: .eoa, timestamp: order.timestamp
        )
        XCTAssertNotEqual(try order.structHash(), try unattributed.structHash(), "the builder is covered by the signature")
    }

    /// With no valid code, submission stops before a signer is even asked
    /// for, so nothing unattributed is ever signed.
    func testSubmitRefusesAnUnattributedOrder() async throws {
        let service = TradingService(
            clob: ClobService(authenticator: ClobAuthenticator()),
            configuration: PulseConfiguration(builderCode: nil)
        ) {
            XCTFail("the signer must not be requested for an unattributed order")
            throw TradingService.TradingError.notAuthenticated
        }
        let market = Market(
            id: "1", question: "Test?", conditionId: "0xabc",
            outcomes: JSONStringArray(["Yes", "No"]), clobTokenIds: JSONStringArray(["111", "222"]),
            active: true, closed: false, archived: false, acceptingOrders: true, enableOrderBook: true,
            orderPriceMinTickSize: LenientDouble(0.01), orderMinSize: LenientDouble(5), feesEnabled: false
        )
        let prepared = try service.prepareLimitOrder(
            market: market, tokenId: "111", outcomeLabel: "Yes", side: .buy, price: 0.5, shares: 10,
            book: OrderBook(bids: [OrderBookLevel(price: 0.48, size: 100)], asks: [OrderBookLevel(price: 0.52, size: 100)]),
            availableBalance: 100, heldShares: nil, isAuthenticated: true
        )
        do {
            try await service.submit(prepared)
            XCTFail("an unattributed order must not be submitted")
        } catch TradingService.TradingError.missingBuilderCode {
            // expected
        }
    }
}
