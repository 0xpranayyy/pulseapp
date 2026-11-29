import XCTest
@testable import PulseCore

/// Polymarket Protocol V2 markets: trading ids, signing domain, decoding.
final class ProtocolV2Tests: XCTestCase {

    private func decode(_ json: String) throws -> Market {
        try JSONDecoder().decode(Market.self, from: Data(json.utf8))
    }

    /// Shape taken from live Gamma: every market lists both id kinds, and
    /// `version` decides which one trades.
    func testTradingIdsFollowVersion() throws {
        let base = #""id":"1","conditionId":"0xa467","clobTokenIds":"[\"111\",\"222\"]","positionIds":["901","902"],"outcomes":"[\"Yes\",\"No\"]""#
        let v1 = try decode("{\(base),\"version\":\"v1\"}")
        XCTAssertFalse(v1.isProtocolV2)
        XCTAssertEqual(v1.yesTokenId, "111")
        XCTAssertEqual(v1.noTokenId, "222")

        let v2 = try decode("{\(base),\"version\":\"v2\"}")
        XCTAssertTrue(v2.isProtocolV2)
        XCTAssertEqual(v2.yesTokenId, "901")
        XCTAssertEqual(v2.noTokenId, "902")

        // No version: treated as a CTF (v1) market, as before.
        XCTAssertEqual(try decode("{\(base)}").yesTokenId, "111")
    }

    func testDomainSelection() {
        XCTAssertEqual(ExchangeDomain.select(isProtocolV2: true, negRisk: false), .protocolV2)
        XCTAssertEqual(ExchangeDomain.select(isProtocolV2: true, negRisk: true), .protocolV2)
        XCTAssertEqual(ExchangeDomain.protocolV2.domainVersion, "3")
        XCTAssertEqual(ExchangeDomain.protocolV2.verifyingContract, PolymarketContracts.exchangeV3)
    }

    /// Vector from `ox`: a V2 order signed under domain version "3" and
    /// ExchangeV3, with a 76-digit position id.
    func testV2OrderDigest() throws {
        let signer = "0x7E5F4552091A69125d5DfCb7b8C2659029395Bdf"
        let order = PolymarketOrder(
            salt: 7, maker: signer, signer: signer,
            tokenId: "895257453734540292493143124621755605615887197499956109032745153687078305792",
            makerAmount: "5200000", takerAmount: "10000000", side: .buy, signatureType: .eoa,
            timestamp: "1760000000000",
            builder: "0xbf6c25151535c7ab13e362497953bb4dbd848abe07222e53bb075c936c179377"
        )
        XCTAssertEqual(try order.signingDigest(domain: .protocolV2).hexString(prefixed: true),
                       "0xe31e6cbadf7cb76f15d5f2fc29de3891f2797526e2fe691b8ee2d12bcb1ce0cc")
        XCTAssertEqual(try TypedData.order(order, exchange: .protocolV2).signingDigest(),
                       try order.signingDigest(domain: .protocolV2))
    }
}
