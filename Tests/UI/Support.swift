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

    /// Scrolls whichever way the element is: down the page for something further on, back up for a row that has slid under the title.
    func reach(_ found: XCUIElement) {
        let bottom = app.frame.maxY - 110
        for _ in 0..<12 {
            if isUnderTitle(found) {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.68))
                from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
            } else if !found.isHittable || found.frame.midY > bottom {
                app.swipeUp(velocity: .slow)
            } else {
                return
            }
        }
    }

    private func isUnderTitle(_ found: XCUIElement) -> Bool {
        guard found.exists else { return false }
        // A sheet’s own buttons can overlap the bar of the page behind it, so being in any bar at all counts as being in reach.
        let y = found.frame.midY, bars = app.navigationBars.allElementsBoundByIndex, same = NSPredicate(format: "identifier == %@ AND label == %@", found.identifier, found.label)
        return bars.contains { $0.frame.minY <= y && y < $0.frame.maxY } && !bars.contains { $0.descendants(matching: .any).matching(same).firstMatch.exists }
    }

    func waitGone(_ id: String, _ seconds: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element(id).waitForNonExistence(timeout: seconds), "“\(id)” is still there", file: file, line: line)
    }

    func anything(saying text: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch }

    func open(_ tab: String) { app.tabBars.buttons[tab].tap() }

    /// Memories opens on the stars, so anything about rows starts here.
    func openTimeline() { open("Memories"); tap("place.timeline") }

    func shot(_ label: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = label
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The real contrast of some words on screen, from its pixels: the strokes against the ground they sit on.
    /// The ground is taken from its harder side, so a bright patch behind light words counts against them.
    func contrast(of element: XCUIElement, in shown: CGImage? = nil) -> Double {
        guard let picture = shown ?? XCUIScreen.main.screenshot().image.cgImage else { return 0 }
        let scale = Double(picture.width) / app.frame.width, frame = element.frame.intersection(app.frame)
        let area = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale).integral
        guard !area.isEmpty, let part = picture.cropping(to: area) else { return 0 }
        let width = part.width, height = part.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return 0 }
        context.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
        func linear(_ byte: UInt8) -> Double { let v = Double(byte) / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        var light: [Double] = []
        light.reserveCapacity(width * height)
        for pixel in stride(from: 0, to: bytes.count, by: 4) {
            let red: Double = 0.2126 * linear(bytes[pixel]), green: Double = 0.7152 * linear(bytes[pixel + 1]), blue: Double = 0.0722 * linear(bytes[pixel + 2])
            light.append(red + green + blue)
        }
        light.sort()
        let count = light.count, few = max(1, count / 200), middle = light[count / 2]
        let isLightText = light[count - few] - middle > middle - light[few]
        let words = isLightText ? light[count - few] : light[few], ground = isLightText ? light[count * 6 / 10] : light[count * 4 / 10]
        return (max(words, ground) + 0.05) / (min(words, ground) + 0.05)
    }

    func type(_ text: String, into id: String) {
        let field = wait(id)
        // The far edge puts the cursor after whatever is already there.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        field.typeText(text)
    }
}
