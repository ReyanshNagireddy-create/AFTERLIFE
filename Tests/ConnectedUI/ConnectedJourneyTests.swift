import XCTest

/// The Connected app without any approval: everything still works and nothing pretends to have data.
@MainActor final class ConnectedJourneyTests: XCTestCase {
    func testScreenTimeIsOptionalAndNeverFaked() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment = ["AFTERLIFE_TEST_STORE": "connected", "AFTERLIFE_RESET": "1", "AFTERLIFE_FIXTURE": "sample", "AFTERLIFE_TAB": "insights",
                                 "AFTERLIFE_CLOCK_START": "2026-03-04T20:00:00Z", "AFTERLIFE_TIME_ZONE": "America/New_York"]
        app.launch()
        let connect = app.descendants(matching: .any).matching(identifier: "connectScreenTime").firstMatch
        for _ in 0..<8 where !connect.exists || !connect.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(connect.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists, "Nothing is asked before a tap")
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "connected-insights"
        picture.lifetime = .keepAlways
        add(picture)
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "start").firstMatch.waitForExistence(timeout: 8))
    }

    /// Uses the real clock and the real shared folder, so it only runs on a simulator. Add the medium
    /// widget to the first home screen page that shows Afterlife to see it in the pictures.
    func testThePlanReachesTheWidgetOnlyAfterOptingIn() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Writes to the shared widget folder")
        #else
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment = ["AFTERLIFE_TEST_STORE": "widget", "AFTERLIFE_RESET": "1", "AFTERLIFE_FIXTURE": "empty", "AFTERLIFE_WIDGET": "system"]
        func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
        func tap(_ id: String) {
            let found = element(id)
            XCTAssertTrue(found.waitForExistence(timeout: 10), id)
            for _ in 0..<8 where !found.isHittable || found.frame.midY > app.frame.maxY - 110 { app.swipeUp(velocity: .slow) }
            found.tap()
        }
        func home(_ label: String) {
            XCUIDevice.shared.press(.home)
            _ = XCUIApplication(bundleIdentifier: "com.apple.springboard").wait(for: .runningForeground, timeout: 5)
            // WidgetKit redraws a moment after it is asked, and gives no signal when it has.
            Thread.sleep(forTimeInterval: 4)
            let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            picture.name = label
            picture.lifetime = .keepAlways
            add(picture)
            app.activate()
            // Nothing has a settled place while the app is still zooming open.
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
            Thread.sleep(forTimeInterval: 1.5)
        }
        func toggle(to value: String) {
            for _ in 0..<4 where !element("widgetShowsPlan").isHittable { app.swipeUp(velocity: .slow) }
            element("widgetShowsPlan").switches.firstMatch.tap()
            XCTAssertEqual(element("widgetShowsPlan").value as? String, value)
        }
        app.launch()
        tap("addPlan")
        let title = element("activityTitle")
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        title.tap()
        title.typeText("Sketch the kitchen window in soft morning light")
        element("savePlan").tap()
        home("widget-before-opting-in")
        for _ in 0..<4 where !element("settings").isHittable { app.swipeDown() }
        element("settings").tap()
        XCTAssertTrue(element("goals").waitForExistence(timeout: 8))
        toggle(to: "1")
        home("widget-after-opting-in")
        toggle(to: "0")
        home("widget-after-opting-out")
        #endif
    }
}
