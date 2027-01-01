import Foundation
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("Screen-use plans") struct IntentPlanTests {
    let zone = newYork

    func started(_ at: Date = moment(16, 3, 17), minutes: Int = 5) -> IntentPlan {
        IntentEngine.start(purposeID: PurposeOption.reply, seconds: minutes * 60, aliasID: nil, entry: .shortcut, cue: cue(), at: reading(at), zone: zone).plan
    }

    @Test("4:03:17 for five minutes, answered at 4:09:02") func theExample() throws {
        let plan = started()
        #expect(plan.deadline == moment(16, 8, 17))
        let done = try #require(IntentEngine.finish(plan, as: .done, at: reading(moment(16, 9, 2)), zone: zone, source: .reminder))
        #expect(done.plan.elapsedSeconds == 345)
        #expect(Phrase.clockLength(done.plan.elapsedSeconds ?? 0) == "00:05:45")
        #expect(done.plan.reminder.respondedAt?.timeIntervalSince(plan.deadline) == 45)
        #expect(done.events.map(\.kind) == [.planDone])
    }

    @Test("An early extension moves the deadline by exactly 300 seconds") func earlyExtension() throws {
        let plan = started()
        let next = try #require(IntentEngine.extend(plan, at: reading(moment(16, 6)), zone: zone, source: .app)).plan
        #expect(next.deadline == moment(16, 13, 17))
        #expect(next.originalSeconds == 300 && next.revisedSeconds == 600 && next.revision == 2)
        #expect(next.extensions.first?.gap == 0)
    }

    @Test("A late extension starts when it's asked for and keeps the gap") func lateExtension() throws {
        let plan = started()
        let next = try #require(IntentEngine.extend(plan, at: reading(moment(16, 9, 2)), zone: zone, source: .reminder)).plan
        #expect(next.deadline == moment(16, 14, 2))
        #expect(next.extensions.first?.gap == 45)
        #expect(next.originalSeconds == 300)
    }

    @Test("Nothing is counted when nobody answers") func unknown() throws {
        let plan = started()
        #expect(IntentEngine.settle(plan, at: reading(moment(16, 30)), zone: zone) == nil)
        let closed = try #require(IntentEngine.settle(plan, at: reading(moment(23, 0)), zone: zone)).plan
        #expect(closed.ending == .unknown && closed.endedAt == nil && closed.elapsedSeconds == nil)
        // A later answer is kept, without inventing an end time.
        let late = try #require(IntentEngine.finish(closed, as: .done, at: reading(moment(23, 5)), zone: zone, source: .app)).plan
        #expect(late.ending == .done && late.elapsedSeconds == nil)
        #expect(IntentEngine.finish(late, as: .ended, at: reading(moment(23, 6)), zone: zone, source: .app) == nil)
    }

    @Test("Changing the phone's date can't stretch a plan") func changedClock() throws {
        let plan = started()
        let moved = ClockReading(wall: moment(19, 5), monotonic: reading(moment(16, 5)).monotonic)
        #expect(abs(IntentEngine.remaining(plan, at: moved) - 197) < 0.001)
        let done = try #require(IntentEngine.finish(plan, as: .done, at: moved, zone: zone, source: .app)).plan
        #expect(done.elapsedSeconds == 103)
    }

    @Test("After a restart the saved deadline still stands") func restart() {
        #expect(IntentEngine.remaining(started(), at: ClockReading(wall: moment(16, 5, 17), monotonic: 12)) == 180)
    }

    @Test("Lengths stay between 1 and 180 minutes") func lengths() {
        #expect([0, -5, 1, 180, 181].map(IntentEngine.clamp(minutes:)) == [1, 1, 1, 180, 180])
    }
}

@Suite("Plans in the app") @MainActor struct IntentAppTests {
    func open(_ time: TestClock, _ notes: FakeNotifications = FakeNotifications(), folder: URL = scratchFolder()) async -> AppModel { await makeModel(time, folder: folder, notifications: notes) }
    func request(_ minutes: Int = 5, purpose: String = PurposeOption.reply) -> AppModel.IntentRequest { .init(purposeID: purpose, minutes: minutes, entry: .shortcut) }
    func clock(_ hour: Int, _ minute: Int, _ second: Int = 0) -> TestClock { let time = TestClock(minute: hour * 60 + minute); time.advance(Double(second)); return time }

    @Test("One reminder, at the exact deadline, that names nothing private") func reminder() async throws {
        let time = clock(16, 3, 17), notes = FakeNotifications(), model = await open(time, notes)
        let plan = await model.startIntent(request(purpose: PurposeOption.school))
        let all = await notes.scheduled
        let one = try #require(all[ReminderPlanner.intentID(plan)])
        #expect(all.keys.filter { $0.contains("intent") }.count == 1)
        #expect(one.fire == moment(16, 8, 17) && one.sound == .bell && one.revision == 1 && one.planID == plan.id)
        #expect(one.title == "Your 5 minutes are up. All done?" && one.body.isEmpty)
        #expect(plan.reminder.requestedAt != nil && plan.reminder.intendedFire == one.fire && plan.reminder.seenDeliveredAt == nil)
        #expect(plan.isActive && model.workspace.sessions.isEmpty)
    }

    @Test("Extending replaces the reminder; old and repeated buttons do nothing") func staleAnswers() async throws {
        let time = clock(16, 3, 17), notes = FakeNotifications(), model = await open(time, notes)
        let plan = await model.startIntent(request())
        time.advance(345)
        await model.answerReminder(plan.id, revision: 1, action: .extend)
        await model.answerReminder(plan.id, revision: 1, action: .extend)
        await model.answerReminder(plan.id, revision: 1, action: .done)
        let next = try #require(model.workspace.activeIntent)
        #expect(next.extensions.count == 1 && next.revision == 2 && next.deadline == moment(16, 14, 2))
        #expect(await notes.scheduled.keys.filter { $0.contains("intent") } == [ReminderPlanner.intentID(next)])
        await model.answerReminder(plan.id, revision: 2, action: .done)
        await model.answerReminder(plan.id, revision: 2, action: .end)
        #expect(model.workspace.intents.first?.ending == .done)
        #expect(await notes.scheduled.keys.filter { $0.contains("intent") }.isEmpty)
        #expect(model.workspace.events.filter { $0.kind == .planDone }.count == 1 && model.workspace.events.filter { $0.kind == .planEnded }.isEmpty)
    }

    @Test("Only one plan runs at a time") func replacing() async {
        let time = clock(16, 0), model = await open(time)
        await model.startIntent(request())
        time.advance(60)
        await model.startIntent(request(10))
        #expect(model.workspace.intents.map(\.ending) == [.replaced, nil])
        #expect(model.workspace.intents.first?.elapsedSeconds == 60)
    }

    @Test("Without permission the plan still runs and says so") func denied() async {
        let time = clock(16, 0), notes = FakeNotifications(.denied), model = await open(time, notes)
        let plan = await model.startIntent(request())
        #expect(plan.isActive && plan.reminder.wasDenied && plan.reminder.requestedAt == nil)
        #expect(await notes.scheduled.isEmpty)
        #expect(!model.workspace.events.contains { $0.kind == .cueRequested })
    }

    @Test("Starting again after the time ran out leaves the old plan unknown") func overdue() async throws {
        let time = clock(16, 0), model = await open(time)
        let first = await model.startIntent(request(5))
        time.advance(7 * 60)
        #expect(model.workspace.activeIntent?.id == first.id, "It can still be answered")
        let second = await model.startIntent(request(10))
        let old = try #require(model.workspace.intents[id: first.id])
        #expect(old.ending == .unknown && old.elapsedSeconds == nil, "The two extra minutes aren't counted")
        time.advance(60)
        await model.startIntent(request(10))
        #expect(model.workspace.intents[id: second.id]?.ending == .replaced)
    }

    @Test("A plan from a shortcut gets its reminder once notifications are allowed") func lateAllowed() async throws {
        let time = clock(16, 0), notes = FakeNotifications(.notAsked), model = await open(time, notes)
        await model.startIntent(request(5))
        #expect(await notes.scheduled.isEmpty && model.workspace.activeIntent?.reminder.wasDenied == true)
        time.advance(60)
        await model.allowPlanReminder()
        let plan = try #require(model.workspace.activeIntent)
        #expect(!plan.reminder.wasDenied && plan.reminder.requestedAt != nil)
        #expect(await notes.scheduled[ReminderPlanner.intentID(plan)]?.fire == plan.deadline, "The deadline itself hasn't moved")
        #expect(await notes.scheduled.count == 1)
    }

    @Test("Only a reminder that could ring is asked about, once") func whatIsAsked() async {
        for (state, asks) in [(ReminderPermission.allowed, true), (.denied, false)] {
            let time = clock(16, 0), model = await open(time, FakeNotifications(state))
            let plan = await model.startIntent(request())
            time.advance(100)
            await model.extendIntent()
            #expect(model.planToRate == nil, "Never while it's running")
            time.advance(100)
            await model.finishIntent(as: .done)
            #expect((model.planToRate?.id == plan.id) == asks)
            model.rateCue(plan.id, helpful: true)
            #expect(model.planToRate == nil)
        }
    }

    @Test("Quiet hours keep the banner and drop the sound") func quietHours() async throws {
        let time = clock(22, 50), notes = FakeNotifications(), model = await open(time, notes)
        model.commit { $0.profile.reminders.quietStart = 23 * 60; $0.profile.reminders.quietEnd = 7 * 60 }
        let before = await model.startIntent(request(5))
        #expect(!before.cue.isSilenced)
        // Five more minutes ends in quiet hours, so the sound goes.
        await model.extendIntent()
        let after = try #require(model.workspace.activeIntent)
        #expect(after.cue.isSilenced && after.cue.kind == .bell)
        #expect(await notes.scheduled[ReminderPlanner.intentID(after)]?.sound == PlannedReminder.Sound.none)
        #expect(model.wouldBeSilent(minutes: 30, cue: .bell) && !model.wouldBeSilent(minutes: 30, cue: .silentBanner))
    }

    @Test("A plan survives the app being closed") func relaunch() async throws {
        let time = clock(16, 3, 17), folder = scratchFolder(), notes = FakeNotifications()
        let first = await open(time, notes, folder: folder)
        let plan = await first.startIntent(request())
        time.advance(345)
        // The next process knows only what was saved.
        let second = await open(time, notes, folder: folder)
        await second.answerReminder(plan.id, revision: 1, action: .done)
        #expect(second.workspace.intents.first?.elapsedSeconds == 345)
        let third = await open(time, notes, folder: folder)
        #expect(third.workspace.intents.first?.ending == .done && third.workspace.events.filter { $0.kind == .planDone }.count == 1)
    }

    @Test("Opening hours later marks it unknown and counts nothing") func openedLater() async {
        let time = clock(16, 3, 17), folder = scratchFolder(), model = await open(time, folder: folder)
        await model.startIntent(request())
        time.advance(5 * 3600)
        await model.becomeActive()
        #expect(model.workspace.intents.first?.ending == .unknown && model.workspace.intents.first?.elapsedSeconds == nil)
        let report = ReportEngine.make(model.workspace, range: ReportEngine.week(containing: fixtureDay, model.workspace), zone: newYork, now: time.now)
        #expect(report.metrics.first { $0.id == "observed" }?.value == nil)
        #expect(report.metrics.first { $0.id == "unknownEnds" }?.value == 1)
        #expect(report.breakdowns.first { $0.id == "ending" }?.rows.map(\.title) == ["Outcome unknown"], "It says so in words")
    }

    @Test("Signals count only when switched on, and repeats are dropped") func signals() async throws {
        let time = clock(16, 0), model = await open(time)
        let app = try #require(model.saveAlias(nil, name: "Video app", isSchool: false))
        #expect(await model.recordSignal(.appOpened, aliasID: app) == false)
        model.changeAttention { $0.automationOn = true }
        #expect(await model.recordSignal(.appOpened, aliasID: app))
        time.advance(1)
        #expect(await model.recordSignal(.appOpened, aliasID: app) == false)
        time.advance(600)
        #expect(await model.recordSignal(.appClosed, aliasID: app))
        #expect(await model.recordSignal(.appOpened, aliasID: UUID()) == false)
        #expect(SignalEngine.stretches(model.workspace.events).map(\.end) == [moment(16, 10, 1)])
        model.deleteAttention(.automation)
        #expect(!model.workspace.events.contains { $0.kind.family == .signal } && !model.attention.automationOn)
    }

    @Test("The last pairing is remembered but never started") func lastChoice() async {
        let time = clock(16, 0), folder = scratchFolder(), model = await open(time, folder: folder)
        #expect(model.attention.lastMinutes == nil)
        await model.startIntent(request(15, purpose: PurposeOption.find))
        await model.finishIntent(as: .ended)
        let again = await open(time, folder: folder)
        #expect(again.attention.lastPurposeID == PurposeOption.find && again.attention.lastMinutes == 15 && again.workspace.activeIntent == nil)
    }

    @Test("Old records go when the limit says so") func retention() async {
        let time = clock(16, 0), model = await open(time)
        await model.startIntent(request())
        await model.finishIntent(as: .done)
        model.changeAttention { $0.retentionDays = 30 }
        time.move(to: fixtureDay + 30, minute: 600)
        await model.becomeActive()
        #expect(model.workspace.intents.count == 1)
        time.move(to: fixtureDay + 31, minute: 600)
        await model.becomeActive()
        #expect(model.workspace.intents.isEmpty && model.workspace.events.isEmpty)
    }

    @Test("Erasing removes every attention record") func erase() async {
        let time = clock(16, 0), folder = scratchFolder(), notes = FakeNotifications(), model = await open(time, notes, folder: folder)
        model.saveAlias(nil, name: "Video app", isSchool: false)
        await model.startIntent(request())
        #expect(await model.eraseEverything())
        #expect(model.workspace.intents.isEmpty && model.workspace.events.isEmpty && model.workspace.aliases.isEmpty)
        #expect(await notes.scheduled.isEmpty)
        let again = await open(time, notes, folder: folder)
        #expect(again.workspace.events.isEmpty && again.attention == AttentionSettings())
    }
}

/// What happens when a button on the reminder is tapped. iOS stops the app if the reply finishes on a background thread.
@Suite("Answering a reminder") @MainActor struct ReminderReplyTests {
    final class Seen { var answers: [IntentReminder.Action] = [], links: [URL] = [], finishedOnMain: [Bool] = [], answersWhenFinished: [Int] = [] }

    func reply(_ identifier: String, plan: String? = UUID().uuidString, revision: Int? = 1, link: String? = nil) async -> Seen {
        let seen = Seen()
        let router = NotificationRouter(open: { seen.links.append($0) }, answer: { _, _, action in
            // Saving takes a moment, away from the main thread.
            await Task.detached { try? await Task.sleep(for: .milliseconds(20)) }.value
            seen.answers.append(action)
        })
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            router.respond(to: identifier, plan: plan, revision: revision, link: link) {
                let isMain = Thread.isMainThread
                MainActor.assumeIsolated { seen.finishedOnMain.append(isMain); seen.answersWhenFinished.append(seen.answers.count) }
                done.resume()
            }
        }
        return seen
    }

    @Test("Each button is saved first, then finishes once on the main thread", arguments: IntentReminder.Action.allCases) func finishes(_ action: IntentReminder.Action) async {
        let seen = await reply(action.rawValue)
        #expect(seen.answers == [action])
        #expect(seen.finishedOnMain == [true] && seen.answersWhenFinished == [1])
    }

    @Test("A damaged reminder changes nothing and still finishes") func damaged() async {
        for seen in [await reply("DONE", plan: "not a plan"), await reply("DONE", plan: nil), await reply("DONE", revision: nil), await reply("SOMETHING ELSE")] {
            #expect(seen.answers.isEmpty && seen.links.isEmpty && seen.finishedOnMain == [true])
        }
    }

    @Test("Tapping the reminder itself opens its link") func opens() async {
        let seen = await reply("com.apple.UNNotificationDefaultActionIdentifier", link: "afterlife://today")
        #expect(seen.links.map(\.absoluteString) == ["afterlife://today"] && seen.finishedOnMain == [true])
    }
}
