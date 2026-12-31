import XCTest

/// Every test runs in its own folder with fictional data. The app's real store is never opened.
@MainActor
class AfterlifeUITestCase: XCTestCase {
    var app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    /// `rate` speeds the injected clock up, so a 15-minute session can finish in seconds.
    func launch(store: String? = nil, reset: Bool = true, fixture: String? = nil, tab: String? = nil, start: String? = "2026-03-04T20:00:00Z", rate: Int = 1, arguments: [String] = []) {
        app = XCUIApplication()
        app.launchEnvironment["AFTERLIFE_TEST_STORE"] = store ?? name.filter { $0.isLetter || $0.isNumber }
        if reset { app.launchEnvironment["AFTERLIFE_RESET"] = "1" }
        app.launchEnvironment["AFTERLIFE_FIXTURE"] = fixture
        app.launchEnvironment["AFTERLIFE_TAB"] = tab
        app.launchEnvironment["AFTERLIFE_CLOCK_START"] = start
        app.launchEnvironment["AFTERLIFE_CLOCK_RATE"] = String(rate)
        app.launchEnvironment["AFTERLIFE_TIME_ZONE"] = "America/New_York"
        app.launchArguments = arguments
        app.launch()
    }

    func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    @discardableResult
    func wait(_ id: String, _ seconds: TimeInterval = 12, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let found = element(id)
        XCTAssertTrue(found.waitForExistence(timeout: seconds), "“\(id)” didn’t appear", file: file, line: line)
        return found
    }

    /// Scrolls until the element can be tapped, then taps it.
    func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        // Long lists only build the rows near the screen, so look further down before giving up.
        let found = element(id)
        if !found.waitForExistence(timeout: 6) { for _ in 0..<14 where !found.exists { app.swipeUp(velocity: .slow) } }
        wait(id, 4, file: file, line: line)
        reach(found)
        found.tap()
    }

    func reach(_ found: XCUIElement) {
        let bottom = app.frame.maxY - 110
        for _ in 0..<8 where !found.isHittable || found.frame.midY > bottom { app.swipeUp(velocity: .slow) }
    }

    func waitGone(_ id: String, _ seconds: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element(id).waitForNonExistence(timeout: seconds), "“\(id)” is still there", file: file, line: line)
    }

    func open(_ tab: String) { app.tabBars.buttons[tab].tap() }

    func shot(_ label: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = label
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func type(_ text: String, into id: String) {
        let field = wait(id)
        // The far edge puts the cursor after whatever is already there.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        field.typeText(text)
    }
}
