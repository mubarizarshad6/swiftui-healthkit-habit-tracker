import XCTest

/// Walks the main flows in demo mode with the clock pinned to Monday 7 December 2026, 9:41 in
/// Chicago, and saves a screenshot at each step for the README.
final class TendUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(dark: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-uiTesting"] + (dark ? ["-darkMode"] : [])
        app.launchEnvironment["TEND_NOW"] = "2026-12-07T15:41:00Z"
        app.launchEnvironment["TEND_TIMEZONE"] = "America/Chicago"
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 15))
        // Let the dial and rows settle after the sample data loads.
        XCTAssertTrue(app.buttons["row-Walk 8,000 steps"].waitForExistence(timeout: 15))
        sleep(1)
        return app
    }

    func testTodayCheckOffAndHabitDetail() throws {
        let app = launch()
        screenshot("01-today")

        let read = app.buttons["check-Read 20 minutes"]
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        read.tap()
        XCTAssertTrue(app.buttons["Read 20 minutes, done"].waitForExistence(timeout: 5))
        sleep(1)
        screenshot("02-today-checked")

        app.buttons["row-Walk 8,000 steps"].tap()
        XCTAssertTrue(app.staticTexts["Last 14 days"].waitForExistence(timeout: 5))
        sleep(1)
        screenshot("03-detail-health")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["row-Strength training"].tap()
        XCTAssertTrue(app.staticTexts["Last 12 weeks"].waitForExistence(timeout: 5))
        sleep(1)
        screenshot("04-detail-weekly")
    }

    func testInsightsAndPaywall() throws {
        let app = launch()
        app.tabBars.buttons["Insights"].tap()
        XCTAssertTrue(app.staticTexts["Daily completion"].waitForExistence(timeout: 5))
        sleep(1)
        screenshot("05-insights")

        app.buttons["1Y, Pro"].tap()
        XCTAssertTrue(app.staticTexts["Tend Pro"].waitForExistence(timeout: 5))
        sleep(1)
        screenshot("06-paywall")
        app.buttons["Close"].tap()
    }

    func testFreePlanLimitThenAddHabitWithPro() throws {
        let app = launch()
        // Six sample habits is over the free limit, so adding one opens the paywall.
        app.buttons["add-habit"].tap()
        XCTAssertTrue(app.staticTexts["Tend Pro"].waitForExistence(timeout: 5))
        app.buttons["purchase"].tap()

        // The simulated purchase unlocks Pro; the editor is now available.
        XCTAssertTrue(app.buttons["add-habit"].waitForExistence(timeout: 5))
        app.buttons["add-habit"].tap()
        let name = app.textFields["habit-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        // The first keyboard on a fresh simulator shows a swipe-typing tip; dismiss it.
        if app.buttons["Continue"].waitForExistence(timeout: 2) { app.buttons["Continue"].tap() }
        name.typeText("Stretch for 10 minutes\n")
        app.buttons["Some days"].tap()
        sleep(1)
        screenshot("07-editor")
        app.buttons["save-habit"].tap()
        XCTAssertTrue(app.buttons["row-Stretch for 10 minutes"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Tend Pro"].waitForExistence(timeout: 5))
        sleep(1)
        screenshot("08-settings")
    }

    func testDarkMode() throws {
        _ = launch(dark: true)
        screenshot("09-today-dark")
    }

    /// A slow, human-paced walk through the app, recorded by CI for the README demo.
    /// Skipped unless RECORD_DEMO is set, so the normal test run stays fast.
    func testRecordDemo() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RECORD_DEMO"] != nil, "Only runs when recording the demo")
        let app = launch()
        sleep(2)
        app.buttons["check-Read 20 minutes"].tap()
        sleep(2)
        app.buttons["check-No phone after 10 pm"].tap()
        sleep(2)
        app.buttons["row-Walk 8,000 steps"].tap()
        sleep(3)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
        app.tabBars.buttons["Insights"].tap()
        sleep(3)
        app.swipeUp()
        sleep(2)
        app.tabBars.buttons["Today"].tap()
        sleep(2)
    }

    private func screenshot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            try? png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
    }
}
