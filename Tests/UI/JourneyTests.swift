import XCTest

@MainActor final class JourneyTests: AfterlifeUITestCase {
    /// Clean install, nothing permitted, a full 15 minutes on a fast clock, then a relaunch.
    func testFifteenMinutesFromACleanInstall() {
        launch(rate: 60)
        shot("onboarding-welcome")
        tap("getStarted")
        tap("area.create")
        shot("onboarding-areas")
        tap("continue")
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'photos'")).firstMatch.tap()
        shot("onboarding-goal")
        tap("continue")
        shot("onboarding-time")
        tap("continue")
        wait("startNow")
        shot("onboarding-suggestion")
        tap("startNow")
        wait("timeLeft")
        shot("session-running")
        tap("pause")
        let frozen = wait("resume")
        XCTAssertTrue(frozen.exists)
        let before = element("timeLeft").label
        shot("session-paused")
        XCTAssertEqual(element("timeLeft").label, before, "Paused time stands still")
        tap("resume")
        wait("outcome.done", 40)
        shot("reflection")
        tap("outcome.done")
        shot("reflection-worth")
        tap("worth.yes")
        shot("reflection-note")
        tap("saveReview")
        // The record is saved before the star starts moving, and a tap would skip it.
        if element("arrival").waitForExistence(timeout: 2) { shot("reflection-star") }
        waitGone("arrival")
        let count = wait("weekCount")
        XCTAssertTrue(count.label.contains("1 moment"), count.label)
        XCTAssertFalse(count.label.contains("1 moments"), count.label)
        shot("today-first-moment")

        app.terminate()
        launch(reset: false, start: "2026-03-04T21:30:00Z")
        XCTAssertTrue(wait("weekCount").label.contains("1 moment"))
        open("Insights")
        XCTAssertTrue(wait("totalTime").label.contains("15"), element("totalTime").label)
        XCTAssertFalse(app.alerts.firstMatch.exists, "No permission was requested")
    }

    /// Leaves a session running, kills the app, and comes back after it should have ended.
    func testForceQuitDuringASession() {
        launch(fixture: "empty", rate: 1)
        tap("start")
        wait("timeLeft")
        app.terminate()
        launch(reset: false, start: "2026-03-04T23:00:00Z")
        wait("outcome.done")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'while you were away'")).firstMatch.exists)
        shot("reflection-away")
        tap("outcome.partly")
        // Every question can be passed over.
        tap("skipWorth")
        tap("saveReview")
        waitGone("arrival")
        XCTAssertTrue(wait("weekCount").label.contains("1 moment"))
    }

    /// Looks around the sample, changes things in it, and finds the real workspace untouched.
    func testSampleStaysSeparate() {
        launch(fixture: "empty")
        let empty = wait("weekCount").label
        shot("today-empty")
        tap("settings")
        tap("settingsSample")
        wait("sampleBar")
        shot("sample-today")

        open("Experiments")
        tap("pastExperiment")
        XCTAssertTrue(wait("resultHeadline").label.contains("21.4"), element("resultHeadline").label)
        shot("experiment-result")
        XCTAssertTrue(app.staticTexts["13 of 14 days recorded."].exists || element("coverage").label.contains("13 of 14"))

        open("Future")
        let hours = wait("projectedHours").label
        shot("sample-future")
        let more = app.steppers.firstMatch.buttons.element(boundBy: 1)
        reach(more)
        more.tap()
        app.swipeDown()
        XCTAssertNotEqual(wait("projectedHours").label, hours)

        openTimeline()
        tap("openRecap")
        wait("recapHeadline")
        tap("recapPause")
        shot("recap-1")
        for page in 2...5 where !element("intention").exists {
            tap("recapNext")
            _ = element("recapProgress").wait(for: \.label, toEqual: "Page \(page) of 5", timeout: 4)
            shot("recap-\(page)")
        }
        tap("recapOptions")
        app.buttons["Share"].firstMatch.tap()
        wait("sharePreview")
        shot("recap-share")
        tap("cancelShare")
        waitGone("sharePreview")
        tap("closeRecap")
        waitGone("closeRecap")

        tap("exitSample")
        waitGone("sampleBar")
        XCTAssertEqual(wait("weekCount").label, empty)
        openTimeline()
        XCTAssertTrue(wait("addFirstMemory").exists)
    }

    /// The last page holds a text field.
    func testRecapLastPageScrollsAndTakesText() {
        launch(fixture: "sample", tab: "memories")
        tap("place.timeline")
        tap("openRecap")
        tap("recapPause")
        while !element("intention").exists { tap("recapNext") }
        app.swipeUp(velocity: .slow)
        app.swipeDown(velocity: .slow)
        type("Walk before breakfast", into: "intention")
        shot("recap-5")
    }

    /// Scrolling the sample's memories to the end once froze the app.
    func testSampleMemoriesScrollToTheEnd() {
        launch(fixture: "empty")
        tap("settings")
        tap("settingsSample")
        wait("sampleBar")
        openTimeline()
        tap("openRecap")
        tap("recapPause")
        while !element("intention").exists { tap("recapNext") }
        tap("recapNext")
        waitGone("recapProgress")
        for _ in 0..<6 { app.swipeUp(velocity: .slow) }
        shot("memories-end")
        XCTAssertTrue(app.tabBars.buttons["Today"].isHittable)
    }

    /// Writes, edits, relaunches, exports, and deletes only after confirming.
    func testAMemoryFromStartToFinish() {
        launch(fixture: "empty", tab: "memories")
        tap("place.timeline")
        tap("addFirstMemory")
        type("Light on the stairs", into: "memoryTitle")
        type("Four in the afternoon", into: "memoryNote")
        tap("saveMemory")
        tap("memory")
        tap("editMemory")
        type(" again", into: "memoryTitle")
        tap("saveMemory")
        XCTAssertTrue(app.staticTexts["Light on the stairs again"].waitForExistence(timeout: 8))
        shot("memory-text")

        app.terminate()
        launch(reset: false, tab: "memories")
        tap("place.timeline")
        XCTAssertTrue(wait("memory").label.contains("Light on the stairs again"))

        tap("settings")
        tap("yourData")
        shot("privacy-settings")
        tap("exportBackup")
        let exporter = app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'Save', 'Move', 'Export'}")).firstMatch
        XCTAssertTrue(exporter.waitForExistence(timeout: 20), "The system save screen opens")
        shot("export")
        // The system screen offers Cancel on some versions and only a downward swipe on others.
        let cancel = app.navigationBars.buttons["Cancel"].firstMatch
        if cancel.exists { cancel.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.1)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.95))) }
        XCTAssertTrue(exporter.waitForNonExistence(timeout: 10))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons["Done"].tap()

        tap("memory")
        tap("deleteMemory")
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["Light on the stairs again"].exists)
        tap("deleteMemory")
        app.alerts.buttons["Delete"].tap()
        wait("addFirstMemory")
        app.terminate()
        launch(reset: false, tab: "memories")
        tap("place.timeline")
        wait("addFirstMemory")
    }
}
