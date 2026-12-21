import XCTest

final class HomeTests: XCTestCase {
    @MainActor func testHome() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PulseScreen", "home", "-PulseData", "stress"]
        app.launch()
        let sports = app.buttons["Sports"].firstMatch
        XCTAssertTrue(sports.waitForExistence(timeout: 30))
        sports.tap()
        XCTAssertTrue(sports.wait(for: \.isSelected, toEqual: true, timeout: 6))
        let home = app.buttons["Home"].firstMatch
        home.tap()
        XCTAssertTrue(home.wait(for: \.isSelected, toEqual: true, timeout: 6))
        let live = app.descendants(matching: .any)["home.live.card"].firstMatch
        if !live.waitForExistence(timeout: 5) || !live.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(live.waitForExistence(timeout: 8), app.debugDescription)
        live.tap()
        XCTAssertTrue(app.buttons["More"].firstMatch.waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        app.swipeDown(velocity: .slow)
        let lead = app.buttons["home.lead"].firstMatch
        XCTAssertTrue(lead.waitForExistence(timeout: 10))
        lead.tap()
        XCTAssertTrue(app.buttons["More"].firstMatch.waitForExistence(timeout: 10))
    }
}
