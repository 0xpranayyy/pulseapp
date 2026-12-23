import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import PulseCore

/// The trade sheet shows the last book read for a token while it fetches a
/// fresh one; only books actually read are kept, and only for a while.
final class RecentBookTests: XCTestCase {
    func testKeepsTheLastBookReadAndNothingElse() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BookProtocol.self]
        let clob = ClobService(authenticator: ClobAuthenticator(), session: URLSession(configuration: configuration))

        let none = await clob.recentBook(tokenId: "111")
        XCTAssertNil(none, "nothing is cached before a read")

        let fetched = try await clob.book(tokenId: "111")
        let cached = await clob.recentBook(tokenId: "111")
        XCTAssertEqual(cached?.bestAsk, fetched.bestAsk)
        XCTAssertEqual(cached?.bestAsk, 0.62)

        let other = await clob.recentBook(tokenId: "222")
        XCTAssertNil(other, "another token's book is never served")
        let stale = await clob.recentBook(tokenId: "111", maxAge: -1)
        XCTAssertNil(stale, "an old book is not served")
    }
}

private final class BookProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let json = #"{"market":"0xabc","asset_id":"111","bids":[{"price":"0.61","size":"100"}],"asks":[{"price":"0.62","size":"100"}],"tick_size":"0.01","min_order_size":"5"}"#
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
