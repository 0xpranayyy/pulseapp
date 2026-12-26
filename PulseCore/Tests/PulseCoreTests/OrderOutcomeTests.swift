import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import PulseCore

/// An order ends as placed, not placed, or not known. Saying "not known"
/// about one that never left the phone worries people for nothing; saying
/// "not placed" about one that may have gets it bought twice.
final class OrderOutcomeTests: XCTestCase {
    override func setUp() { OrderDesk.reset() }

    func testTurningDownFaceIDPlacesNothing() async throws {
        let error = await failure { throw SignerError.cancelled }
        XCTAssertEqual(OrderProblem(error), .cancelled)
        XCTAssertEqual(OrderDesk.orders, 0)
    }

    func testAKeyThatCannotSignPlacesNothing() async throws {
        let locked = await failure { throw SignerError.blocked("Link your account again.") }
        XCTAssertEqual(OrderProblem(locked), .notPlaced("Link your account again."))
        // A detail for the log never reaches the person.
        let odd = await failure { throw SignerError.signingFailed("expected 65 bytes") }
        guard case .notPlaced(let message) = OrderProblem(odd) else { return XCTFail("\(odd)") }
        XCTAssertFalse(message.contains("65"))
        XCTAssertEqual(OrderDesk.orders, 0)
    }

    func testALostAnswerStaysUnknownAndIsNeverSentTwice() async throws {
        OrderDesk.answer = { _ in throw URLError(.networkConnectionLost) }
        let end = await failure(signer)
        XCTAssertEqual(OrderProblem(end), .unknown)
        XCTAssertEqual(OrderDesk.orders, 1)
        OrderDesk.reset()
        OrderDesk.answer = { _ in (502, "bad gateway") }
        let second = await failure(signer)
        XCTAssertEqual(OrderProblem(second), .unknown)
        XCTAssertEqual(OrderDesk.orders, 1)
    }

    func testARefusalIsARefusal() async throws {
        OrderDesk.answer = { _ in (400, #"{"error":"not enough balance / allowance"}"#) }
        let end = await failure(signer)
        XCTAssertEqual(OrderProblem(end), .refused(.balanceOrAllowance))
    }

    func testOfflinePlacesNothing() {
        guard case .notPlaced = OrderProblem(APIError.offline) else { return XCTFail() }
        for lost in [APIError.timedOut, .unreachable, .transport("reset"), .decoding("x"), .http(status: 408, body: nil)] {
            XCTAssertEqual(OrderProblem(lost), .unknown, "\(lost)")
        }
    }

    /// The refresh before an order only helps it along: one try, and the
    /// order goes whether or not it worked.
    func testASlowRefreshDoesNotHoldUpTheOrder() async throws {
        OrderDesk.refresh = { throw URLError(.timedOut) }
        OrderDesk.answer = { _ in (400, "{}") }
        _ = await failure(signer)
        XCTAssertEqual(OrderDesk.refreshes, 1)
        XCTAssertEqual(OrderDesk.orders, 1)
    }

    // MARK: Helpers

    private let key = String(repeating: "11", count: 32)
    private var signer: @Sendable () async throws -> EthereumSigner {
        { [key] in try PrivateKeySigner(privateKeyHex: key) }
    }

    private func failure(_ signer: @escaping @Sendable () async throws -> EthereumSigner) async -> Error {
        let owner = "0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A"
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OrderDesk.self]
        let clob = ClobService(
            authenticator: ClobAuthenticator(
                credentials: ClobCredentials(apiKey: "k", secret: "c2VjcmV0", passphrase: "p"), signerAddress: owner
            ),
            session: URLSession(configuration: configuration)
        )
        let service = TradingService(clob: clob) {
            (try await signer(), TradingAccount(signer: owner, wallet: owner, type: .eoa))
        }
        let market = Market(
            id: "1", question: "Test?", conditionId: "0xabc",
            outcomes: JSONStringArray(["Yes", "No"]), clobTokenIds: JSONStringArray(["111", "222"]),
            active: true, closed: false, archived: false, acceptingOrders: true, enableOrderBook: true,
            orderPriceMinTickSize: LenientDouble(0.01), orderMinSize: LenientDouble(5), feesEnabled: false
        )
        do {
            let prepared = try service.prepareLimitOrder(
                market: market, tokenId: "111", outcomeLabel: "Yes", side: .buy, price: 0.5, shares: 10,
                book: OrderBook(bids: [OrderBookLevel(price: 0.48, size: 100)], asks: [OrderBookLevel(price: 0.52, size: 100)]),
                availableBalance: 100, heldShares: nil, isAuthenticated: true
            )
            try await service.submit(prepared)
            XCTFail("this order should not succeed")
            return CancellationError()
        } catch {
            return error
        }
    }
}

/// Stands in for the exchange and counts what reaches it.
private final class OrderDesk: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var answer: (URLRequest) throws -> (Int, String) = { _ in (500, "") }
    nonisolated(unsafe) static var refresh: () throws -> Void = {}
    nonisolated(unsafe) static var orders = 0
    nonisolated(unsafe) static var refreshes = 0

    static func reset() {
        answer = { _ in (500, "") }
        refresh = {}
        orders = 0
        refreshes = 0
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        do {
            let isOrder = request.url?.path == "/order"
            if isOrder { Self.orders += 1 } else { Self.refreshes += 1; try Self.refresh() }
            let (status, body) = isOrder ? try Self.answer(request) : (200, "{}")
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!,
                                cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}
