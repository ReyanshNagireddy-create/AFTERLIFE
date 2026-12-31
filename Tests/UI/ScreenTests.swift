import XCTest

/// Photographs the main screens and runs the system accessibility audit on each.
@MainActor final class ScreenTests: AfterlifeUITestCase {
    private let tabs = ["today", "insights", "future", "experiments", "memories"]

    private func photograph(_ prefix: String, scrolls: Int = 1, arguments: [String] = []) {
        for tab in tabs {
            launch(store: "screens", reset: tab == "today", fixture: "sample", tab: tab, arguments: arguments)
            XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15))
            shot("\(prefix)-\(tab)")
            for page in 0..<scrolls { app.swipeUp(velocity: .slow); shot("\(prefix)-\(tab)-\(page + 2)") }
        }
    }

    /// Light or dark comes from the simulator: `xcrun simctl ui <udid> appearance dark`.
    func testTabs() { photograph("tab", scrolls: 3) }

    private func close() {
        for title in ["Cancel", "Close", "Done"] {
            let button = app.navigationBars.buttons[title].firstMatch
            if button.exists, button.isHittable { button.tap(); return }
        }
        app.swipeDown(velocity: .fast)
    }

    private func photographSheet(_ id: String, _ label: String, scrolls: Int = 0) {
        tap(id)
        _ = app.navigationBars.firstMatch.waitForExistence(timeout: 4)
        shot(label)
        for page in 0..<scrolls { app.swipeUp(velocity: .slow); shot("\(label)-\(page + 2)") }
        close()
    }

    func testTodayAndSettingsSheets() {
        launch(store: "sheetsA", fixture: "sample", tab: "today")
        tap("minutes.custom")
        shot("sheet-custom-time")
        app.buttons["Use this"].tap()
        tap("suggestionMenu")
        shot("menu-suggestion")
        // At the largest text sizes the menu itself scrolls.
        if !app.buttons["Why this?"].exists { app.swipeUp(velocity: .slow) }
        app.buttons["Why this?"].tap()
        _ = app.navigationBars.firstMatch.waitForExistence(timeout: 4)
        shot("sheet-why")
        close()
        photographSheet("addPlan", "sheet-plan")
        photographSheet("logActivity", "sheet-log", scrolls: 1)
        photographSheet("addReflection", "sheet-phone-time")
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        tap("settings")
        shot("settings")
        for page in ["goals", "activities", "What it has learned", "reminders", "yourData"] {
            let row = element(page).exists ? element(page) : app.buttons[page].firstMatch
            reach(row)
            row.tap()
            _ = app.navigationBars.buttons["Settings"].waitForExistence(timeout: 3)
            shot("settings-\(page.lowercased().replacingOccurrences(of: " ", with: "-"))")
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
    }

    func testExperimentAndMemorySheets() {
        launch(store: "sheetsB", fixture: "sample", tab: "experiments")
        tap("template.short")
        wait("startExperiment")
        shot("experiment-setup")
        app.swipeUp(velocity: .slow)
        shot("experiment-setup-2")
        tap("startExperiment")
        _ = element("experimentDetails").waitForExistence(timeout: 6)
        shot("experiment-today")
        tap("experimentDetails")
        _ = element("pauseExperiment").waitForExistence(timeout: 4)
        shot("experiment-detail")
        open("Memories")
        for item in ["Memory", "Note to my future self", "Challenge"] {
            tap("addMemoryMenu")
            app.buttons[item].firstMatch.tap()
            _ = app.navigationBars.buttons["Cancel"].waitForExistence(timeout: 4)
            shot("sheet-\(item.lowercased().replacingOccurrences(of: " ", with: "-"))")
            close()
        }
        tap("lookBack")
        wait("period")
        shot("look-back")
        tap("period")
        wait("recapHeadline")
        tap("recapPause")
        tap("recapOptions")
        app.buttons["Share"].firstMatch.tap()
        wait("sharePreview")
        app.segmentedControls.buttons["Video"].tap()
        tap("makeVideo")
        wait("videoPreview", 60)
        shot("share-video")
    }
    /// A note to yourself from writing to opening, then a challenge from starting to inviting.
    func testNoteToMyselfAndChallenge() {
        launch(store: "notes", fixture: "empty", tab: "memories")
        tap("addMemoryMenu")
        app.buttons["Note to my future self"].firstMatch.tap()
        type("For the end of term", into: "capsuleTitle")
        type("You kept drawing even in the busy weeks. Keep the small sketchbook.", into: "capsuleText")
        app.navigationBars.buttons["Save"].tap()
        tap("capsule")
        wait("editCapsule")
        XCTAssertFalse(app.staticTexts["You kept drawing even in the busy weeks. Keep the small sketchbook."].exists, "Hidden until its day")
        shot("capsule-waiting")
        close()
        app.terminate()

        launch(store: "notes", reset: false, tab: "memories", start: "2027-03-10T20:00:00Z")
        wait("openCapsule")
        shot("capsule-due")
        tap("openCapsule")
        wait("capsuleNote")
        shot("capsule-open")
        close()
        tap("addMemoryMenu")
        app.buttons["Challenge"].firstMatch.tap()
        type("Seven evening walks", into: "challengeTitle")
        app.navigationBars.buttons["Save"].tap()
        tap("challengeRow")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'March 10'")).firstMatch.tap()
        shot("challenge-page")
        app.buttons["Invite someone"].tap()
        XCTAssertTrue(app.images["Preview of the card"].waitForExistence(timeout: 8))
        shot("challenge-invite")
        app.terminate()

        app.launchEnvironment["AFTERLIFE_INVITATION"] = "1"
        app.launch()
        wait("joinChallenge")
        shot("challenge-invitation")
        tap("joinChallenge")
        waitGone("joinChallenge")
    }

    func testLargestText() { photograph("ax", scrolls: 2, arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]) }

    func testAudit() throws {
        for tab in tabs {
            launch(store: "audit", reset: tab == "today", fixture: "sample", tab: tab)
            XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15))
            // Two known cases are allowed. Everything else fails the test.
            // 1. Contrast of words showing faintly through the floating tab bar, measured mid-scroll. Colors are checked in ContrastTests.
            // 2. "10 min" is read out as "10 minutes", which the audit takes for clipped text.
            let bar = app.tabBars.firstMatch.frame.minY - 44
            try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .dynamicType, .textClipped, .trait]) { issue in
                guard let element = issue.element else { return false }
                if issue.auditType == .contrast, element.frame.maxY > bar { return true }
                return issue.auditType == .textClipped && element.identifier == "suggestionMinutes"
            }
        }
    }
}
