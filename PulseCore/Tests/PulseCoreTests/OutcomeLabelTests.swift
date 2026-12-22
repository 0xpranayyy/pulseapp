import XCTest
@testable import PulseCore

/// Screens read a market's first and second outcome names directly, so a
/// market must always have two, whatever Polymarket sends.
final class OutcomeLabelTests: XCTestCase {
    private func labels(_ outcomes: String?) throws -> [String] {
        let field = outcomes.map { #", "outcomes": "\#($0)""# } ?? ""
        let json = #"{"id": "1", "question": "Q"\#(field)}"#
        return try JSONDecoder().decode(Market.self, from: Data(json.utf8)).outcomeLabels
    }

    func testTwoNamedOutcomesAreKept() throws {
        XCTAssertEqual(try labels(#"[\"Lakers\", \"Celtics\"]"#), ["Lakers", "Celtics"])
    }

    func testMissingOutcomesFallBackToYesAndNo() throws {
        XCTAssertEqual(try labels(nil), ["Yes", "No"])
        XCTAssertEqual(try labels("[]"), ["Yes", "No"])
    }

    func testOneOutcomeGainsTheMissingSide() throws {
        XCTAssertEqual(try labels(#"[\"Over\"]"#), ["Over", "No"])
    }

    func testBlankNamesAreFilledIn() throws {
        XCTAssertEqual(try labels(#"[\" \", \"Under\"]"#), ["Yes", "Under"])
        XCTAssertEqual(try labels(#"[\"A\", \"B\", \"\"]"#), ["A", "B", "Outcome 3"])
    }

    func testSafeIndex() {
        XCTAssertEqual([1, 2][safe: 1], 2)
        XCTAssertNil([1, 2][safe: 2])
        XCTAssertNil([Int]()[safe: -1])
    }
}
