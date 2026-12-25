import XCTest
@testable import PulseCore

/// A withdrawal whose answer is lost may have gone through. Saying "your
/// funds haven't moved" then invites sending it twice.
final class RelayerOutcomeTests: XCTestCase {
    func testALostAnswerIsUnknownNotFailed() {
        let open: [APIError] = [
            .timedOut, .unreachable, .transport("reset"),
            .http(status: 500, body: nil), .http(status: 502, body: nil), .http(status: 504, body: nil)
        ]
        for error in open { XCTAssertTrue(RelayerClient.leavesOutcomeOpen(error), "\(error)") }
    }

    func testARefusalIsAFailure() {
        let refused: [APIError] = [
            .offline, .unauthorized, .cancelled, .rateLimited(retryAfter: nil),
            .http(status: 400, body: "bad"), .http(status: 503, body: "relay is not configured")
        ]
        for error in refused { XCTAssertFalse(RelayerClient.leavesOutcomeOpen(error), "\(error)") }
    }
}
