import XCTest
@testable import PulseCore

/// Polymarket's rejection texts (docs.polymarket.com/resources/error-codes)
/// sorted into what a trader can act on.
final class OrderRejectionTests: XCTestCase {

    func testMissingApprovalIsRepairable() {
        let long = "not enough balance / allowance: the allowance is not enough -> spender: 0xE111180000d2663C0091e4f400237545B87B996B, missing approvals: 1, 2, 3"
        let rejection = OrderRejection(reason: long)
        XCTAssertEqual(rejection, .missingApproval)
        XCTAssertTrue(rejection.isRepairable)
        XCTAssertFalse(rejection.message.contains("0x"))
    }

    func testBalanceCases() {
        XCTAssertEqual(OrderRejection(reason: "not enough balance / allowance: the balance is not enough -> balance: 0, order amount: 4840000"),
                       .insufficientFunds)
        XCTAssertEqual(OrderRejection(reason: "not enough balance / allowance"), .balanceOrAllowance)
        XCTAssertTrue(OrderRejection.balanceOrAllowance.isRepairable)
        XCTAssertFalse(OrderRejection.insufficientFunds.isRepairable)
    }

    func testSizeTickAndBookCases() {
        XCTAssertEqual(OrderRejection(reason: "order 0xabc is invalid. Size (3) lower than the minimum: 5"),
                       .belowMinimum(minimum: "5"))
        XCTAssertTrue(OrderRejection.belowMinimum(minimum: "5").message.contains("5 shares"))
        XCTAssertEqual(OrderRejection(reason: "order 0xabc is invalid. Price (0.555) breaks minimum tick size rule: 0.01"), .offTick)
        XCTAssertEqual(OrderRejection(reason: "invalid post-only order: order crosses book"), .crossesBook)
        XCTAssertEqual(OrderRejection(reason: "order 0xabc is invalid. Duplicated."), .duplicated)
        XCTAssertEqual(OrderRejection(reason: "invalid amounts, the market buy orders maker amount supports a max accuracy of 2 decimals"), .precision)
        XCTAssertEqual(OrderRejection(reason: "order couldn't be fully filled. FOK orders are fully filled or killed."), .notFilled)
    }

    func testAccountAndExchangeStates() {
        XCTAssertEqual(OrderRejection(reason: "'0xabc' address in closed only mode"), .closedOnly)
        XCTAssertEqual(OrderRejection(reason: "'0xabc' address banned"), .banned)
        XCTAssertEqual(OrderRejection(reason: "Trading restricted in your region, please refer to available regions"), .regionRestricted)
        XCTAssertEqual(OrderRejection(reason: "post-only mode: only post-only orders and cancels are allowed"), .tradingPaused)
        XCTAssertEqual(OrderRejection(reason: "open order limit reached"), .openOrderLimit)
    }

    func testUnknownReasonShownOnlyWhenPlain() {
        XCTAssertEqual(OrderRejection(reason: "something new").message, "Polymarket said: Something new.")
        XCTAssertFalse(OrderRejection(reason: "weird 0xdeadbeef").message.contains("0x"))
        XCTAssertFalse(OrderRejection(reason: nil).message.isEmpty)
    }

    func testRawReasonReadsJSONAndTruncatedBodies() {
        XCTAssertEqual(APIError.http(status: 400, body: #"{"error":"not enough balance / allowance"}"#).rawReason,
                       "not enough balance / allowance")
        // A body cut off mid-JSON still carries the words that classify it.
        let cut = APIError.http(status: 400, body: #"{"error":"not enough balance / allowance: the allowance is not enough -> spen"#)
        XCTAssertEqual(OrderRejection(reason: cut.rawReason), .missingApproval)
        XCTAssertNil(APIError.http(status: 502, body: "<html>bad gateway</html>").rawReason)
    }

    func testApprovalRequirementsCheckAndGrant() {
        let requirements = TradingApprovals.requirements
        XCTAssertEqual(requirements.count, TradingApprovals.calls.count)
        let owner = "0x3558d6f7f1b0e2a3c1e1b3c4d5e6f708192a3b4c"
        guard case .allowance = requirements[0] else { return XCTFail("pUSD allowances come first") }
        let check = requirements[0].checkCall(owner: owner)
        XCTAssertEqual(check?.prefix(10), "0xdd62ed3e")
        XCTAssertEqual(check?.count, 2 + 8 + 128)
        // An unlimited allowance passes; a leftover few dollars doesn't.
        XCTAssertEqual(requirements[0].isSatisfied(byReply: "0x" + String(repeating: "f", count: 64)), true)
        XCTAssertEqual(requirements[0].isSatisfied(byReply: "0x" + String(repeating: "0", count: 58) + "4c4b40"), false)
        XCTAssertNil(requirements[0].isSatisfied(byReply: "0x"))
        let op = requirements.first { if case .operatorApproval = $0 { true } else { false } }!
        XCTAssertEqual(op.checkCall(owner: owner)?.prefix(10), "0xe985e9c5")
        XCTAssertEqual(op.isSatisfied(byReply: "0x" + String(repeating: "0", count: 63) + "1"), true)
        XCTAssertEqual(op.isSatisfied(byReply: "0x" + String(repeating: "0", count: 64)), false)
    }
}
