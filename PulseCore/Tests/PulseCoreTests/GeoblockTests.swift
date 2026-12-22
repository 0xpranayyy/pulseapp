import XCTest
@testable import PulseCore

final class GeoblockTests: XCTestCase {
    func testDecodesPolymarketsAnswer() throws {
        let json = #"{"blocked":true,"ip":"203.0.113.9","country":"US","region":"CA"}"#
        let status = try JSONDecoder().decode(RegionStatus.self, from: Data(json.utf8))
        XCTAssertTrue(status.blocked)
        XCTAssertEqual(status.country, "US")
        XCTAssertEqual(status.placeName, "the United States")
        XCTAssertTrue(status.notice.contains("withdraw"))
    }

    func testAllowedAndUnknownPlaces() throws {
        let allowed = try JSONDecoder().decode(RegionStatus.self, from: Data(#"{"blocked":false,"country":"IN"}"#.utf8))
        XCTAssertFalse(allowed.blocked)
        XCTAssertEqual(allowed.placeName, "India")
        XCTAssertEqual(RegionStatus(blocked: true, country: nil, region: nil).placeName, "your region")
    }
}
