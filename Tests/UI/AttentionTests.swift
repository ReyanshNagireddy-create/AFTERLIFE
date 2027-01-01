import XCTest

/// Plans before opening an app, the replay of a week, and the pages that explain them. All of it is fictional.
@MainActor final class AttentionTests: AfterlifeUITestCase {
    /// Purpose, minutes, go. Then more time, done, and one question.
    func testAPlanFromStartToFinish() {
        launch(fixture: "empty", rate: 20)
        tap("setTime")
        wait("startPlan")
        shot("intent-sheet")
        tap("startPlan")
        let left = wait("planLeft")
        shot("intent-running")
        XCTAssertTrue(left.exists && element("planDone").isHittable)
        tap("planExtend")
        shot("intent-extended")
        app.terminate()

        // The deadline is a moment, not a countdown, so closing the app changes nothing.
        launch(reset: false, start: "2026-03-04T20:00:20Z")
        wait("planLeft")
        tap("planDone")
        waitGone("planLeft")
        // Another plan can start right away, and nobody is asked about a reminder that couldn't ring.
        tap("setTime")
        wait("startPlan")
        XCTAssertFalse(element("cueYes").exists)
        shot("intent-done")
    }

    /// A plan nobody answered is left open. The app never guesses how it ended.
    func testAnUnansweredPlanStaysUnknown() {
        launch(fixture: "empty", rate: 1)
        tap("setTime")
        tap("startPlan")
        wait("planLeft")
        app.terminate()
        launch(reset: false, tab: "insights", start: "2026-03-05T20:00:00Z")
        tap("openReplay")
        wait("replayHeadline")
        app.buttons["Records"].firstMatch.tap()
        wait("searchRecords")
        shot("replay-unknown")
        XCTAssertTrue(anything(saying: "no answer").waitForExistence(timeout: 6))
        app.buttons["Numbers"].firstMatch.tap()
        let unknown = anything(saying: "Outcome unknown")
        for _ in 0..<10 where !unknown.exists { app.swipeUp() }
        XCTAssertTrue(unknown.exists)
        shot("replay-unknown-numbers")
    }

    func testReplayingAWeek() {
        launch(fixture: "sample", tab: "insights", start: "2027-01-02T23:00:00Z")
        tap("openReplay")
        wait("replayHeadline")
        shot("replay-week")
        app.descendants(matching: .any).matching(identifier: "ribbon").element(boundBy: 2).tap()
        wait("timeline")
        shot("replay-day")
        let before = wait("replayTime").label
        tap("nextEvent")
        tap("nextEvent")
        XCTAssertNotEqual(element("replayTime").label, before, "Stepping moves to a real moment")
        for _ in 0..<4 { tap("zoomIn") }
        shot("replay-close")
        tap("playReplay")
        shot("replay-playing")
        tap("playReplay")
        tap("backToWeek")
        wait("ribbon")
        app.buttons["Numbers"].firstMatch.tap()
        wait("metric")
        shot("replay-numbers")
        tap("metric")
        shot("replay-number-detail")
        if app.navigationBars.buttons["Done"].firstMatch.exists { app.navigationBars.buttons["Done"].firstMatch.tap() } else { app.swipeDown(velocity: .fast) }
        tap("exportReplay")
        wait("includeSchool")
        shot("replay-export")
        XCTAssertEqual(element("includeSchool").value as? String, "0", "School names stay out unless asked for")
        tap("chooseRecords")
        let record = wait("exportRecord")
        XCTAssertTrue(record.isSelected)
        record.tap()
        XCTAssertFalse(record.isSelected, "One record can be left out")
        shot("export-records")
        app.navigationBars["Choose records"].buttons.firstMatch.tap()
        XCTAssertTrue(anything(saying: " of ").waitForExistence(timeout: 5))
        for _ in 0..<6 where !element("shareCSV").exists { app.swipeUp(velocity: .slow) }
        wait("shareCSV")
    }

    func testButterflyMirrorAndSchoolwork() {
        launch(fixture: "sample", tab: "insights", start: "2027-01-02T23:00:00Z")
        tap("openButterfly")
        wait("butterflyHeadline")
        shot("butterfly")
        tap("opposite")
        shot("butterfly-opposite")
        tap("storyRow")
        shot("butterfly-story")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        wait("butterflyHeadline")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("openMirror")
        wait("mirrorHeadline")
        shot("mirror")
        app.swipeUp(velocity: .slow)
        shot("mirror-2")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("openSchoolwork")
        wait("task")
        shot("schoolwork")
        tap("addTask")
        type("Read chapter 6", into: "taskTitle")
        shot("schoolwork-editor")
        tap("saveTask")
        XCTAssertTrue(anything(saying: "Read chapter 6").waitForExistence(timeout: 6))
    }

    /// Stars open their activity, filters narrow them, and the same sky is a plain list.
    func testTheConstellation() {
        launch(fixture: "sample", tab: "memories", start: "2027-01-02T23:00:00Z")
        wait("constellation")
        shot("stars")
        tap("zoomSky")
        shot("stars-far")
        tap("starList")
        wait("star")
        shot("stars-list")
        tap("star")
        _ = element("starCard").waitForExistence(timeout: 4)
        shot("star-card")
        if element("closeStar").exists { tap("closeStar") }
    }
}
