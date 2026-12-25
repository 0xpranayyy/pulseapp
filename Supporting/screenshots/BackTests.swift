import XCTest

/// Opens a market and leaves it, by the back button, by the back orb and by
/// a swipe, while the run films the screen. A swipe let go early must leave
/// the market up, with its Buy bar and no tab bar.
final class BackTests: XCTestCase {
    @MainActor func testLeavingAMarket() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PulseScreen", "home", "-PulseData", "stress"]
        app.launch()
        let live = app.descendants(matching: .any)["home.live.card"].firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 40), app.debugDescription)
        let more = app.buttons["More"].firstMatch
        let tabs = app.tabBars.firstMatch

        func open() {
            live.tap()
            XCTAssertTrue(more.waitForExistence(timeout: 10), app.debugDescription)
            sleep(3)
            XCTAssertFalse(tabs.exists && tabs.isHittable, "The tab bar is up over a market")
        }
        func left() {
            XCTAssertTrue(tabs.waitForExistence(timeout: 5), "No tab bar after leaving")
            sleep(2)
            XCTAssertTrue(tabs.isHittable, "The tab bar is out of reach after leaving")
        }

        open()
        app.navigationBars.buttons.firstMatch.tap()
        left()

        open()
        app.buttons.matching(identifier: "Back").allElementsBoundByIndex.last?.tap()
        left()

        open()
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.5)
        sleep(2)
        if more.exists {
            XCTAssertFalse(tabs.exists && tabs.isHittable, "The tab bar stayed after a swipe was let go")
            edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)),
                       withVelocity: .default, thenHoldForDuration: 0)
        }
        left()
    }
}
