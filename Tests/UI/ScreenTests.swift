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
        for page in ["goals", "activities", "What it has learned", "attention", "mirror", "sources", "reminders", "yourData"] {
            // On a small phone the later rows don't exist until they're near the screen.
            func row() -> XCUIElement { element(page).exists ? element(page) : app.buttons[page].firstMatch }
            for _ in 0..<8 where !row().exists { app.swipeUp(velocity: .slow) }
            let row = row()
            reach(row)
            row.tap()
            // Today’s gear, behind the sheet, is called “Settings” too, so only the title says which page this is.
            let list = app.navigationBars["Settings"]
            XCTAssertTrue(list.waitForNonExistence(timeout: 6), "“\(page)” didn’t open")
            shot("settings-\(page.lowercased().replacingOccurrences(of: " ", with: "-"))")
            app.buttons["BackButton"].firstMatch.tap()
            XCTAssertTrue(list.waitForExistence(timeout: 6), "“\(page)” didn’t close")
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
        tap("place.photos")
        wait("photo")
        shot("photos")
        tap("place.recaps")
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
        tap("place.timeline")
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
        tap("place.timeline")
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

    /// Light words sit straight on the landscape, so each of its six skies is checked for them.
    func testWordsOnEverySky() {
        for (name, start) in [("dawn", "2026-03-04T11:00:00Z"), ("morning", "2026-03-04T14:00:00Z"), ("afternoon", "2026-03-04T18:30:00Z"),
                              ("golden", "2026-03-04T23:00:00Z"), ("twilight", "2026-03-05T00:40:00Z"), ("midnight", "2026-03-05T04:15:00Z")] {
            launch(store: "skies", fixture: "sample", tab: "today", start: start)
            wait("weekCount")
            Thread.sleep(forTimeInterval: 2.5)
            shot("sky-\(name)")
            for words in [element("weekCount"), app.staticTexts["How much time do you have?"].firstMatch, app.staticTexts["minutes"].firstMatch, element("minutes.custom"), element("setTime")] {
                let ratio = contrast(of: words)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "“\(words.label)” at \(name)")
            }
        }
    }

    /// The same for every other page with words straight on the live sky: the welcome, a session and its questions.
    func testWordsOnEverySkyElsewhere() {
        var problems: [String] = []
        for (name, start) in [("dawn", "2026-03-04T11:00:00Z"), ("morning", "2026-03-04T14:00:00Z"), ("afternoon", "2026-03-04T18:30:00Z"),
                              ("golden", "2026-03-04T23:00:00Z"), ("twilight", "2026-03-05T00:40:00Z"), ("midnight", "2026-03-05T04:15:00Z")] {
            func measure(_ page: String) {
                Thread.sleep(forTimeInterval: 1.6)
                shot("words-\(page)-\(name)")
                let picture = XCUIScreen.main.screenshot().image.cgImage
                let words = (app.staticTexts.allElementsBoundByIndex + app.buttons.allElementsBoundByIndex).filter { $0.isHittable && $0.isEnabled && !$0.label.isEmpty }
                XCTAssertGreaterThan(words.count, 2, page)
                for item in words {
                    let ratio = contrast(of: item, in: picture)
                    if ratio < 4.5 { problems.append("\(page) at \(name): \(String(format: "%.1f", ratio)) “\(item.label)” \(item.identifier)") }
                }
            }
            launch(store: "skies-elsewhere", start: start)
            wait("getStarted"); measure("welcome")
            tap("getStarted"); tap("skipOnboarding")
            tap("start"); wait("timeLeft"); tap("pause"); measure("session")
            // The other questions share this page's sky.
            tap("finish"); wait("outcome.done"); measure("outcome")
        }
        XCTAssertEqual(problems, [])
    }

    func testAudit() throws {
        var problems: [String] = []
        for tab in tabs {
            launch(store: "audit", reset: tab == "today", fixture: "sample", tab: tab)
            XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15))
            // The landscape fades in over half a second, and contrast measured halfway means nothing.
            Thread.sleep(forTimeInterval: 2.5)
            // Three known cases are allowed. Everything else fails the test.
            // 1. Contrast of words showing faintly through the floating tab bar, measured mid-scroll. Colors are checked in ContrastTests.
            // 2. "10 min" is read out as "10 minutes", which the audit takes for clipped text.
            // 3. Contrast over the landscape or glass, which the audit can't sample. It's measured here instead, and has to reach 4.5 to 1.
            //    When the audit can't say which words it means, every word on the page is measured.
            let bar = app.tabBars.firstMatch.frame.minY - 44
            var isNameless = false
            try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .dynamicType, .textClipped, .trait]) { issue in
                guard let element = issue.element else {
                    if issue.auditType == .contrast { isNameless = true } else { problems.append("\(tab): \(issue.detailedDescription)") }
                    return true
                }
                if issue.auditType == .contrast, element.frame.maxY > bar { return true }
                if issue.auditType == .textClipped, element.identifier == "suggestionMinutes" { return true }
                let measured = issue.auditType == .contrast ? self.contrast(of: element) : 0
                if measured >= 4.5 { return true }
                // Every problem is gathered, so one run names them all. The check below fails the test.
                problems.append("\(tab): \(issue.compactDescription) \(measured > 0 ? String(format: "%.1f", measured) : "") “\(element.label)” \(element.identifier) \(element.frame)")
                return true
            }
            guard isNameless else { continue }
            let words = (app.buttons.allElementsBoundByIndex + app.staticTexts.allElementsBoundByIndex).filter { $0.isHittable && !$0.label.isEmpty && $0.frame.maxY < bar }
            XCTAssertFalse(words.isEmpty)
            for item in words where contrast(of: item) < 4.5 { problems.append("\(tab): Contrast \(String(format: "%.1f", contrast(of: item))) “\(item.label)” \(item.identifier) \(item.frame)") }
            print("AUDIT measured \(words.count) labels on \(tab)")
        }
        for problem in problems { print("AUDIT", problem) }
        XCTAssertEqual(problems, [])
    }
}
