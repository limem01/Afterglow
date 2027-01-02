import XCTest

/// Uses the app the way a person would: taps, settings, turning the iPad.
final class PadTests: XCTestCase {
    private let app = XCUIApplication()
    override func setUp() { continueAfterFailure = true }
    private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }

    func testDemo() {
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["--demo"]; app.launch()
        let settings = app.buttons["Settings"], pause = app.buttons["Play or pause"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8)); XCTAssertTrue(pause.exists)
        XCTAssertGreaterThan(app.frame.width, app.frame.height, "did not turn sideways"); shot("1 landscape controls")
        XCTAssertTrue(settings.waitForNonExistence(timeout: 9), "controls did not hide by themselves"); shot("2 landscape")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 3), "a tap did not bring the controls back")
        pause.tap(); sleep(6); XCTAssertTrue(settings.exists, "controls must stay while paused"); shot("3 paused")
        settings.tap(); XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 4)); shot("4 settings")
        app.buttons["Aurora"].firstMatch.tap(); app.buttons["Done"].tap(); pause.tap(); sleep(2); shot("5 aurora")
        XCUIDevice.shared.orientation = .portrait; sleep(3)
        XCTAssertLessThan(app.frame.width, app.frame.height, "did not turn upright"); shot("6 portrait")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        if !settings.waitForExistence(timeout: 2) { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap() }
        XCTAssertTrue(settings.waitForExistence(timeout: 3)); settings.tap(); app.buttons["Afterglow"].firstMatch.tap(); app.buttons["Done"].tap()
        XCUIDevice.shared.press(.home); sleep(2); app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "did not come back from the home screen"); sleep(1); shot("7 back from the home screen")
    }
}
