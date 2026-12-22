import XCTest
@testable import PulseCore

final class WithdrawTests: XCTestCase {

    /// Vector from `ox` `transfer(address,uint256)`, as in `@polymarket/client`.
    func testTransferCalldata() {
        let call = ContractCall.transferErc20(
            token: PolymarketContracts.collateralToken,
            to: "0x2B5AD5c4795c026514f8317c7a215E218DcCD6cF",
            amount: 12_345_678
        )
        XCTAssertEqual(call?.target, PolymarketContracts.collateralToken)
        XCTAssertEqual(call?.data, "0xa9059cbb0000000000000000000000002b5ad5c4795c026514f8317c7a215e218dccd6cf0000000000000000000000000000000000000000000000000000000000bc614e")
    }

    func testBaseUnitsRoundDown() {
        XCTAssertEqual(PUSD.baseUnits(12.345678), 12_345_678)
        XCTAssertEqual(PUSD.baseUnits(0.0000019), 1)
        XCTAssertEqual(PUSD.baseUnits(1.999_999_9), 1_999_999)
        XCTAssertNil(PUSD.baseUnits(0))
        XCTAssertNil(PUSD.baseUnits(-1))
        XCTAssertNil(PUSD.baseUnits(.nan))
    }

    func testWithdrawalAddressChecks() {
        let wallet = "0x6f908b3b67b9f9c40413775fff48b286aef9a081"
        let good = "0x2B5AD5c4795c026514f8317c7a215E218DcCD6cF"
        XCTAssertNil(EthereumAddress.withdrawalProblem(good, from: wallet))
        XCTAssertNil(EthereumAddress.withdrawalProblem(good.lowercased(), from: wallet))
        // One character's case flipped: a typo the checksum catches.
        let typo = "0x2b5AD5c4795c026514f8317c7a215E218DcCD6cF"
        XCTAssertNotNil(EthereumAddress.withdrawalProblem(typo, from: wallet))
        XCTAssertNotNil(EthereumAddress.withdrawalProblem("0x123", from: wallet))
        XCTAssertNotNil(EthereumAddress.withdrawalProblem("not an address", from: wallet))
        XCTAssertNotNil(EthereumAddress.withdrawalProblem("0x" + String(repeating: "0", count: 40), from: wallet))
        XCTAssertNotNil(EthereumAddress.withdrawalProblem(wallet, from: wallet))
        // The pUSD token itself, and an exchange: not wallets.
        XCTAssertNotNil(EthereumAddress.withdrawalProblem(PolymarketContracts.collateralToken, from: wallet))
        XCTAssertNotNil(EthereumAddress.withdrawalProblem(PolymarketContracts.standardExchange.lowercased(), from: wallet))
    }

    /// Vector from `ox`, encoding exactly what the SDK's
    /// `ctfRedeemPositionsCall` encodes.
    func testRedeemCalldataAndAdapter() {
        let condition = "0x64d31a2af85518c6718a5757a35b840f08eca20c1e22c0eb1e96ec01cc55b8b6"
        let standard = ContractCall.redeemPositions(conditionId: condition, negRisk: false)
        XCTAssertEqual(standard?.target, PolymarketContracts.collateralAdapter)
        XCTAssertEqual(standard?.data, "0x01b7037c000000000000000000000000c011a7e12a19f7b1f670d46f03b03f3342e82dfb000000000000000000000000000000000000000000000000000000000000000064d31a2af85518c6718a5757a35b840f08eca20c1e22c0eb1e96ec01cc55b8b60000000000000000000000000000000000000000000000000000000000000080000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000000000010000000000000000000000000000000000000000000000000000000000000002")
        XCTAssertEqual(ContractCall.redeemPositions(conditionId: condition, negRisk: true)?.target,
                       PolymarketContracts.negRiskCollateralAdapter)
        XCTAssertNil(ContractCall.redeemPositions(conditionId: "0x1234", negRisk: false))
    }
}

extension WithdrawTests {
    func testRouterRedemption() throws {
        let condition = "0x" + String(repeating: "00", count: 30) + "02"
        let route = try XCTUnwrap(RedemptionRoute(conditionId: condition, tokenId: "513", outcomeIndex: 1))
        let call = try XCTUnwrap(route.routerCall(balance: EIP712.encodeUInt(1234567)))
        XCTAssertEqual(call.target, PolymarketContracts.protocolV2Router)
        let first = String(condition.dropFirst(2)) + "00"
        let second = String(repeating: "0", count: 63) + "1"
        let third = String(repeating: "0", count: 58) + "12d687"
        XCTAssertEqual(call.data, "0xd217a3cc" + first + second + third)
        XCTAssertNil(route.routerCall(balance: EIP712.encodeUInt(0)))
        XCTAssertNil(RedemptionRoute(conditionId: condition, tokenId: "513", outcomeIndex: 0))
        XCTAssertNil(RedemptionRoute(conditionId: condition, tokenId: "514", outcomeIndex: 2))
        XCTAssertEqual(RedemptionRoute(conditionId: condition + "00", tokenId: "513", outcomeIndex: 1), route)
        XCTAssertEqual(RedemptionRoute(conditionId: condition + "ab", tokenId: "999", outcomeIndex: 0), .ctf)
    }
}
