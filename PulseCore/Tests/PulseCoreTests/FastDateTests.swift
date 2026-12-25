import XCTest
@testable import PulseCore

/// The quick reader must agree with Apple's formatter, or refuse.
final class FastDateTests: XCTestCase {
    func testAgreesWithTheFormatter() {
        let formatter = ISO8601DateFormatter()
        // Every 97,531 seconds from 1970 to about 2070: leap days included.
        for n in 0..<32_000 {
            let text = formatter.string(from: Date(timeIntervalSince1970: Double(n) * 97_531))
            XCTAssertEqual(PolyDate.plainUTC(text)?.timeIntervalSince1970, Double(n) * 97_531, text)
        }
    }

    func testFractions() throws {
        let whole = try XCTUnwrap(PolyDate.plainUTC("2026-12-25T12:24:53Z"))
        let part = try XCTUnwrap(PolyDate.plainUTC("2026-12-25T12:24:53.250Z"))
        XCTAssertEqual(part.timeIntervalSince(whole), 0.25, accuracy: 0.0001)
        XCTAssertNotNil(PolyDate.plainUTC("2026-12-25T12:24:53.123456Z"))
    }

    func testRefusesAnythingElse() {
        for text in ["", "2026-12-25", "2026-02-30T00:00:00Z", "2025-02-29T00:00:00Z", "2026-13-01T00:00:00Z",
                     "2026-12-25T24:00:00Z", "2026-12-25T12:24:53+04:00", "2026-12-25 12:24:53+00", "2026-12-25T12:24:5xZ",
                     "2026-12-25T12:24:53.Z", "2026-12-25T12:24:53,25Z"] {
            XCTAssertNil(PolyDate.plainUTC(text), text)
        }
        XCTAssertNotNil(PolyDate.parse("2026-12-25"))
        XCTAssertNotNil(PolyDate.parse("2026-12-25T12:24:53+04:00"))
    }

    func testIsMuchFaster() {
        func time(_ work: () -> Void) -> Double { let t = Date(); work(); return Date().timeIntervalSince(t) }
        let formatter = ISO8601DateFormatter()
        let text = "2026-12-25T12:24:53Z"
        let slow = time { for _ in 0..<5_000 { _ = formatter.date(from: text) } }
        let quick = time { for _ in 0..<5_000 { _ = PolyDate.parse(text) } }
        print("DATES formatter \(slow * 1000) ms, quick \(quick * 1000) ms for 5,000")
        XCTAssertLessThan(quick, slow)
    }
}
