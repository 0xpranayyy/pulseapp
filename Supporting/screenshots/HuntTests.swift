import XCTest

/// Uses the app hard, the way a restless person does, and reports whether
/// it is still running. Signed in to the demo account, on live markets;
/// nothing is ever signed or sent.
final class HuntTests: XCTestCase {
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    @MainActor private func start(_ screen: String, data: String = "demo") -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-PulseScreen", screen, "-PulseData", data,
                               "-PulseHangLog", "/tmp/pulse-hangs-\(name.filter(\.isLetter)).txt"]
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 20)
        Thread.sleep(forTimeInterval: 6)
        return app
    }

    /// True while it runs. A stop is written down and the app started again.
    @MainActor private func alive(_ app: XCUIApplication, _ step: String) -> Bool {
        switch app.state {
        case .runningForeground: return true
        case .notRunning, .unknown:
            print("HUNT CRASH after \(step) at \(Date())")
            XCTFail("Stopped after \(step)")
            app.launch()
            Thread.sleep(forTimeInterval: 5)
            return false
        default:
            // Safari, Mail or a permission took over.
            app.activate()
            return true
        }
    }

    @MainActor func testBrowsing() {
        let app = start("home")
        var random = Seeded(state: 48)
        let end = Date().addingTimeInterval(8 * 60)
        var steps = 0
        while Date() < end {
            steps += 1
            let x = Double.random(in: 0.06...0.94, using: &random), y = Double.random(in: 0.1...0.9, using: &random)
            let spot = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
            let step: String
            switch Int.random(in: 0..<20, using: &random) {
            case 0..<7: step = "tap \(x) \(y)"; spot.tap()
            case 7..<11:
                step = "tab \(x)"
                app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.945)).tap()
            case 11..<13:
                step = "corner"
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.1)).tap()
            case 13..<17:
                step = "scroll"
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y > 0.5 ? 0.15 : 0.85))
                spot.press(forDuration: 0.02, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
            case 17..<18:
                step = "sideways"
                spot.press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x > 0.5 ? 0.05 : 0.95, dy: y)))
            case 18:
                step = "pull down"
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
                    .press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            default:
                step = "leave and return"
                XCUIDevice.shared.press(.home)
                Thread.sleep(forTimeInterval: 0.6)
                app.activate()
            }
            _ = alive(app, step)
        }
        print("HUNT browsing: \(steps) actions")
    }

    @MainActor func testTrading() {
        let app = start("home")
        let end = Date().addingTimeInterval(6 * 60)
        var opened = 0, traded = 0
        while Date() < end {
            let row = app.descendants(matching: .any)[opened % 2 == 0 ? "home.trending.row" : "home.lead"].firstMatch
            if !row.waitForExistence(timeout: 4) || !row.isHittable { app.swipeUp() }
            guard row.exists, row.isHittable else {
                app.swipeDown(velocity: .fast)
                opened += 1
                _ = alive(app, "looking for a market")
                continue
            }
            row.tap(); opened += 1
            guard alive(app, "opening a market") else { continue }
            let buys = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Buy '"))
            for side in 0..<2 where buys.element(boundBy: side).waitForExistence(timeout: 5) {
                buys.element(boundBy: side).tap()
                guard alive(app, "opening the trade sheet") else { break }
                for key in ["1", "2", "5"] where app.buttons[key].firstMatch.waitForExistence(timeout: 3) {
                    app.buttons[key].firstMatch.tap()
                }
                Thread.sleep(forTimeInterval: 1.2)
                traded += 1
                if app.buttons["Cancel"].firstMatch.exists { app.buttons["Cancel"].firstMatch.tap() }
                guard alive(app, "closing the trade sheet") else { break }
            }
            if app.buttons["Back"].firstMatch.waitForExistence(timeout: 3) { app.buttons["Back"].firstMatch.tap() }
            _ = alive(app, "leaving a market")
        }
        print("HUNT trading: \(opened) markets, \(traded) trade sheets")
    }

    @MainActor func testSavingACard() {
        let app = start("share-preview", data: "ticket")
        Thread.sleep(forTimeInterval: 8)
        let share = app.buttons["Share card"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 10), app.debugDescription)
        share.tap()
        let save = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Save Image'")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 12), app.debugDescription)
        save.tap()
        Thread.sleep(forTimeInterval: 3)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"].firstMatch
        if allow.exists { allow.tap() }
        Thread.sleep(forTimeInterval: 2)
        print("HUNT saving: app state \(app.state.rawValue) (4 is running)")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
