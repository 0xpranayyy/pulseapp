import XCTest

final class HomeTests: XCTestCase {
    @MainActor func testHome() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PulseScreen", "home"]
        app.launch()
        let sports = app.buttons["Sports"].firstMatch
        XCTAssertTrue(sports.waitForExistence(timeout: 30))
        sports.tap()
        XCTAssertTrue(sports.wait(for: \.isSelected, toEqual: true, timeout: 6))
        let home = app.buttons["Home"].firstMatch
        home.tap()
        XCTAssertTrue(home.wait(for: \.isSelected, toEqual: true, timeout: 6))
        let live = app.buttons["home.live.card"].firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 40))
        live.tap()
        XCTAssertTrue(app.buttons["More"].firstMatch.waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        let lead = app.buttons["home.lead"].firstMatch
        XCTAssertTrue(lead.waitForExistence(timeout: 10))
        lead.tap()
        XCTAssertTrue(app.buttons["More"].firstMatch.waitForExistence(timeout: 10))
    }
}
