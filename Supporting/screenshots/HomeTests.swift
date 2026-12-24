import XCTest

final class HomeTests: XCTestCase {
    @MainActor func testHome() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PulseScreen", "home", "-PulseData", "stress"]
        app.launch()
        let sports = app.buttons["topic.sports"].firstMatch
        XCTAssertTrue(sports.waitForExistence(timeout: 30))
        sports.tap()
        XCTAssertTrue(sports.wait(for: \.isSelected, toEqual: true, timeout: 6))
        let home = app.buttons["topic.home"].firstMatch
        home.tap()
        XCTAssertTrue(home.wait(for: \.isSelected, toEqual: true, timeout: 6))
        let live = app.descendants(matching: .any)["home.live.card"].firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 8), app.debugDescription)
        live.tap()
        XCTAssertTrue(app.buttons["More"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        app.navigationBars.buttons.firstMatch.tap()
        let lead = app.descendants(matching: .any)["home.trending.row"].firstMatch
        if !lead.waitForExistence(timeout: 4) || !lead.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(lead.waitForExistence(timeout: 10), app.debugDescription)
        lead.tap()
        XCTAssertTrue(app.buttons["More"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    }
}
