import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import PulseCore

/// Gamma answers `/markets?id=…` with nothing once a market has finished.
/// Its result is only there when `closed=true` is asked for.
final class FinishedMarketTests: XCTestCase {
    func testAFinishedMarketIsFoundSoItsCallCanBeMarked() async throws {
        let found = try await gamma().market(id: "7")
        let market = try XCTUnwrap(found)
        XCTAssertEqual(market.closed, true)
        XCTAssertEqual(CallJournal.result(for: .yes, market: market), .right)
        XCTAssertEqual(CallJournal.result(for: .no, market: market), .wrong)
    }

    func testAnOpenMarketTakesOneRequest() async throws {
        MarketsStub.reset()
        let market = try await gamma().market(id: "8")
        XCTAssertEqual(market?.closed, false)
        XCTAssertEqual(MarketsStub.count, 1)
    }

    func testAMarketThatNeverExistedIsNil() async throws {
        let market = try await gamma().market(id: "9")
        XCTAssertNil(market)
    }

    private func gamma() -> GammaService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MarketsStub.self]
        return GammaService(client: HTTPClient(baseURL: PolymarketHost.gamma, session: URLSession(configuration: configuration)))
    }
}

private final class MarketsStub: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen = 0
    static var count: Int { lock.withLock { seen } }
    static func reset() { lock.withLock { seen = 0 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.withLock { Self.seen += 1 }
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let id = items.first { $0.name == "id" }?.value
        let wantsClosed = items.contains { $0.name == "closed" && $0.value == "true" }
        let body: String = switch (id, wantsClosed) {
        case ("7", true): #"[{"id":"7","closed":true,"outcomes":"[\"Yes\",\"No\"]","outcomePrices":"[\"1\",\"0\"]"}]"#
        case ("8", false): #"[{"id":"8","closed":false}]"#
        default: "[]"
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
