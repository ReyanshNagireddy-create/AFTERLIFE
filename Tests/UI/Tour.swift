import XCTest

/// Walks slowly through the app so `tools/tour.sh` can record it. Skipped in ordinary test runs. All of it is fictional.
@MainActor final class Tour: AfterlifeUITestCase {
    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AFTERLIFE_TOUR"] == "1", "Only for recordings: tools/tour.sh")
    }

    private func rest(_ seconds: Double = 1.4) { Thread.sleep(forTimeInterval: seconds) }
    private func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
    private func drag(from: (Double, Double), to: (Double, Double), slowly: Bool = true) {
        at(from.0, from.1).press(forDuration: 0.12, thenDragTo: at(to.0, to.1), withVelocity: slowly ? 260 : .default, thenHoldForDuration: 0.1)
    }

    /// Launch, home, choosing a time, starting, finishing, the new star, the constellation, a weekly recap.
    func testActivities() {
        launch(store: "tour", fixture: "sample", start: "2027-01-02T22:10:00Z", rate: 18)
        wait("weekCount"); rest(3)
        tap("minutes.30"); rest()
        tap("minutes.10"); rest()
        tap("anotherIdea"); rest(1.6)
        tap("start"); wait("timeLeft"); rest(5)
        // The clock runs fast here, so the time may be up already.
        if element("finish").exists { tap("finish") }
        rest(1.6)
        tap("outcome.done"); rest(1.1)
        tap("worth.yes"); rest(1.1)
        tap("saveReview"); waitGone("arrival", 8); rest(2)
        open("Memories"); wait("constellation"); rest(2.4)
        drag(from: (0.5, 0.35), to: (0.56, 0.62)); rest(1.2)
        element("constellation").pinch(withScale: 0.45, velocity: -0.9); rest(1.8)
        if element("thisWeek").exists { tap("thisWeek") }
        rest(1.8)
        tap("starList"); rest(1.4)
        tap("star"); rest(2)
        if element("closeStar").exists { tap("closeStar") }
        tap("starList"); rest(1)
        tap("place.photos"); rest(1.6)
        tap("place.recaps"); rest(1.4)
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'moments'")).element(boundBy: 1).tap(); rest(14)
    }

    /// A plan before an app, replaying the week, the Butterfly Effect and the Algorithm Mirror.
    func testAttention() {
        launch(store: "tour", fixture: "sample", start: "2027-01-02T22:10:00Z", rate: 12)
        wait("weekCount"); rest(2)
        tap("setTime"); wait("startPlan"); rest(1.8)
        tap("startPlan"); wait("planLeft"); rest(4)
        tap("planExtend"); rest(2.4)
        tap("planDone"); waitGone("planLeft"); rest(2)
        open("Insights"); rest(1.6)
        tap("openReplay"); wait("replayHeadline"); rest(2.6)
        app.descendants(matching: .any).matching(identifier: "ribbon").element(boundBy: 3).tap()
        let line = wait("timeline"); rest(2)
        tap("nextEvent"); rest(0.9); tap("nextEvent"); rest(0.9)
        tap("zoomIn"); rest(0.9); tap("zoomIn"); rest(1.2)
        let start = line.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)), end = line.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        start.press(forDuration: 0.7, thenDragTo: end, withVelocity: 90, thenHoldForDuration: 0.4); rest(1.4)
        tap("playReplay"); rest(5); tap("playReplay"); rest(0.8)
        tap("backToWeek"); wait("ribbon"); rest(1)
        app.buttons["Numbers"].firstMatch.tap(); rest(1.8)
        tap("metric"); rest(2)
        if app.navigationBars.buttons["Done"].firstMatch.exists { app.navigationBars.buttons["Done"].firstMatch.tap() }
        rest(1)
        tap("closeReplay"); rest(1.2)
        tap("openButterfly"); wait("butterflyHeadline"); rest(3)
        app.swipeUp(velocity: .slow); rest(1.6)
        tap("opposite"); rest(2)
        app.navigationBars.buttons.element(boundBy: 0).tap(); rest(1)
        tap("openMirror"); wait("mirrorHeadline"); rest(3)
        app.swipeUp(velocity: .slow); rest(2)
    }
}
