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
    }
}
