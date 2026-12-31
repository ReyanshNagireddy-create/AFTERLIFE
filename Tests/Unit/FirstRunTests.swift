import Foundation
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("First run and sample") @MainActor struct FirstRunTests {
    @Test func aCleanInstallStartsAtTheWelcomeWithNothingRecorded() async {
        let model = await makeModel(TestClock(), folder: scratchFolder())
        #expect(model.phase == .ready && model.workspace.profile.onboarding == .welcome)
        #expect(model.workspace.sessions.isEmpty && model.workspace.goals.isEmpty && model.workspace.memories.isEmpty)
    }

    @Test func skippingLeavesAUsableEmptyWorkspace() async {
        let model = await makeModel(TestClock(), folder: scratchFolder())
        model.finishOnboarding()
        #expect(model.workspace.sessions.isEmpty && model.suggestion != nil)
        #expect(model.suggestion?.reason(minutes: 15).contains("Fits your 15 minutes") == true)
    }

    @Test func aHalfFinishedSetupIsRestored() async {
        let time = TestClock(), folder = scratchFolder()
        let model = await makeModel(time, folder: folder)
        model.updateProfile { $0.onboarding = .goal; $0.draft.areas = [.create]; $0.draft.goalTitle = "Take better ph" }
        await model.flush()
        let back = await makeModel(time, folder: folder)
        #expect(back.workspace.profile.onboarding == .goal && back.workspace.profile.draft.goalTitle == "Take better ph")
    }

    @Test func comingBackAfterAMonthIsNoticed() async {
        let time = TestClock(), folder = scratchFolder()
        let model = await makeModel(time, folder: folder)
        model.finishOnboarding()
        await model.flush()
        time.move(to: fixtureDay + 31, minute: 600)
        let back = await makeModel(time, folder: folder)
        #expect(back.workspace.profile.previousOpenedDay == fixtureDay && back.today == fixtureDay + 31)
    }

    @Test func theSampleNeverTouchesRealRecords() async throws {
        let time = TestClock(), folder = scratchFolder(), notes = FakeNotifications(), widget = SpyWidget()
        let model = await makeModel(time, folder: folder, notifications: notes, widget: widget)
        model.finishOnboarding()
        model.logManually(activity("Real"), day: fixtureDay, minuteOfDay: nil, seconds: 600, outcome: .done, rating: nil, note: "")
        await model.flush()
        for _ in 0..<60 where widget.snapshot == nil { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(300))
        let real = model.workspace, scheduled = await notes.adds, shown = widget.snapshot
        let stored = try await RecordStore.open(at: folder.appending(path: "Afterlife.store")).load().workspace?.sessions.count
        await model.enterSample()
        #expect(model.isSample && model.workspace.sessions.count > 20 && model.workspace.experiments.count == 1)
        model.logManually(activity("Fake"), day: fixtureDay, minuteOfDay: nil, seconds: 600, outcome: .done, rating: nil, note: "")
        model.updateProfile { $0.reminders.dailyPlanning = true }
        try await Task.sleep(for: .milliseconds(400))
        let adds = await notes.adds
        #expect(adds == scheduled && widget.snapshot == shown)
        await model.exitSample()
        #expect(!model.isSample && model.workspace.sessions == real.sessions && model.workspace.profile == real.profile)
        await model.flush()
        #expect(try await RecordStore.open(at: folder.appending(path: "Afterlife.store")).load().workspace?.sessions.count == stored)
    }

    @Test func repeatingPlansRollForwardWithoutTwins() async {
        let time = TestClock(), folder = scratchFolder(), model = await makeModel(time, folder: folder)
        model.addPlan(activity(), day: fixtureDay, minuteOfDay: 960, reminder: false, repeats: Weekday.everyDay)
        #expect(model.workspace.plan.count == 7)
        model.removePlan(model.workspace.plan(on: fixtureDay + 1)[0])
        await model.becomeActive()
        #expect(model.workspace.plan.count == 7 && model.workspace.plan(on: fixtureDay + 1).isEmpty)
        time.move(to: fixtureDay + 1, minute: 600)
        await model.becomeActive()
        #expect(model.workspace.plan.count == 8)
        #expect(model.workspace.plan(on: fixtureDay).first?.status == .planned, "Yesterday's item isn't carried over")
    }

    @Test func deletingAGoalOffersBothScopes() async {
        let model = await makeModel(TestClock(), folder: scratchFolder())
        let goal = Goal(title: "Take better photos", area: .create, firstAction: "Photograph a reflection", now: model.clock.now)
        func fill() {
            model.saveGoal(goal, addStarterPath: true)
            model.logManually(activity(goal: goal.id), day: fixtureDay, minuteOfDay: nil, seconds: 600, outcome: .done, rating: nil, note: "")
        }
        fill()
        #expect(model.scope(ofGoal: goal.id).sessions == 1 && model.scope(ofGoal: goal.id).milestones == 4)
        model.deleteGoal(goal.id, includingHistory: false)
        #expect(model.workspace.goals.isEmpty && model.workspace.sessions.count == 1 && model.workspace.milestones.isEmpty)
        fill()
        model.deleteGoal(goal.id, includingHistory: true)
        #expect(!model.workspace.sessions.contains { $0.activity.goalID == goal.id })
    }
}

@Suite("A year of history", .serialized) struct ScaleTests {
    /// Thousands of sessions. Prints what was measured on this machine; limits are generous on purpose.
    @Test func staysQuick() async throws {
        let time = TestClock(), media = MediaStore(root: scratchFolder().appending(path: "Media"))
        let ws = await SampleData.build(clock: time.clock, media: media, days: 365, perDay: 7...11, withArt: false)
        #expect(ws.sessions.count > 2_500)
        let clock = ContinuousClock()
        let year = DayRange(fixtureDay - 364, fixtureDay)
        let insights = clock.measure { _ = InsightsEngine.summarize(ws, range: year, today: fixtureDay) }
        let request = SuggestionRequest(minutes: 15, energy: nil, now: time.now.wall, day: fixtureDay, dayPart: .afternoon)
        let ranking = clock.measure { _ = Recommender.rank(ws, for: request) }
        let patterns = clock.measure { _ = PatternEngine.findings(ws, today: fixtureDay) }
        let recap = clock.measure { _ = RecapEngine.make(ws, span: .year, range: RecapSpan.year.range(containing: fixtureDay - 100, weekStart: .monday)) }
        var next = ws
        next.profile.displayName = "x"
        let small = clock.measure { _ = next.reconcile(against: ws, now: .now) }
        let url = scratchFolder().appending(path: "year.store")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let store = try RecordStore.open(at: url)
        let write = try await clock.measure { try await store.replaceAll(with: ws) }
        let read = try await clock.measure { _ = try await RecordStore.open(at: url).load() }
        var data = Data()
        let export = try clock.measure { data = try BackupCodec.encode(ws, photos: [:], includePhotos: false, reading: time.now) }
        print("SCALE sessions=\(ws.sessions.count) insights=\(insights) ranking=\(ranking) patterns=\(patterns) recap=\(recap) diff=\(small) write=\(write) read=\(read) export=\(export) bytes=\(data.count)")
        #expect(insights < .seconds(1) && ranking < .seconds(1) && small < .milliseconds(200) && read < .seconds(8))
    }
}
