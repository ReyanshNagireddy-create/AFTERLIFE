import Foundation
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("Reminders, links and sharing") struct CapabilityTests {
    let time = TestClock(minute: 9 * 60)
    func workspace(_ change: (inout Workspace) -> Void) -> Workspace { var ws = Workspace(now: time.now.wall); change(&ws); return ws }
    func plan(_ ws: Workspace) -> [PlannedReminder] { ReminderPlanner.plan(ws, now: time.now, timeZone: newYork) }

    @Test func everythingIsOffAtFirst() {
        #expect(!Profile(now: .now).reminders.anyProactive && !Profile(now: .now).reminders.sessionFinish && !Profile(now: .now).widgetShowsPlan)
        #expect(plan(workspace { _ in }).isEmpty)
    }

    @Test func atMostTwoADayOneOfEachKind() {
        let ws = workspace {
            $0.profile.reminders = ReminderSettings(dailyPlanning: true, experimentCheckIn: true, weeklyRecap: true, capsules: true)
            $0.capsules = (0..<4).map { TimeCapsule(title: "\($0)", note: "", revealDay: fixtureDay + 1, now: .now) }
            $0.sessions = [logged(day: fixtureDay)]
        }
        let byDay = Dictionary(grouping: plan(ws)) { LocalDay($0.fire, in: newYork) }
        #expect(byDay.values.allSatisfy { $0.count <= 2 && Set($0.map(\.kind)).count == $0.count })
        #expect(byDay[fixtureDay + 1]?.contains { $0.kind == .capsule } == true)
    }

    @Test func quietHoursMoveRemindersAndCanCrossMidnight() {
        var settings = ReminderSettings()
        #expect(ReminderPlanner.isQuiet(22 * 60, settings: settings) && ReminderPlanner.isQuiet(3 * 60, settings: settings) && !ReminderPlanner.isQuiet(8 * 60, settings: settings))
        #expect(ReminderPlanner.allowedMinute(22 * 60, settings: settings) == 21 * 60 - 1 && ReminderPlanner.allowedMinute(6 * 60, settings: settings) == 8 * 60)
        settings.dailyPlanning = true
        settings.dailyPlanningMinute = 23 * 60
        let fired = plan(workspace { $0.profile.reminders = settings })
        #expect(!fired.isEmpty && fired.allSatisfy { DayPart($0.fire, in: newYork) == .evening })
    }

    @Test func remindersNeverContainPrivateWords() {
        let ws = workspace {
            $0.profile.reminders = ReminderSettings(dailyPlanning: true, sessionFinish: true, experimentCheckIn: true, weeklyRecap: true, capsules: true)
            $0.capsules = [TimeCapsule(title: "secret", note: "secret", revealDay: fixtureDay, now: .now)]
            var item = PlanItem(day: fixtureDay, minuteOfDay: 960, activity: activity("secret"), order: 0, now: .now)
            item.reminder = true
            $0.plan = [item]
        }
        let list = plan(ws)
        #expect(list.count >= 3 && list.allSatisfy { !($0.title + $0.body + $0.link.absoluteString).contains("secret") })
    }

    @Test func reschedulingNeverDuplicates() async {
        let client = FakeNotifications()
        let planned = plan(workspace { $0.profile.reminders.dailyPlanning = true })
        await ReminderScheduler.reconcile(planned, with: client)
        let adds = await client.adds
        await ReminderScheduler.reconcile(planned, with: client)
        let again = await client.adds, count = await client.scheduled.count
        #expect(again == adds && count == planned.count)
        await ReminderScheduler.reconcile([], with: client)
        #expect(await client.scheduled.isEmpty)
    }

    @Test func revokedPermissionClearsTheSchedule() async {
        let client = FakeNotifications()
        let planned = plan(workspace { $0.profile.reminders.dailyPlanning = true })
        await ReminderScheduler.reconcile(planned, with: client)
        await client.set(.denied)
        await ReminderScheduler.reconcile(planned, with: client)
        #expect(await client.scheduled.isEmpty)
    }

    @Test @MainActor func deniedPermissionIsNotAskedAgain() async {
        let client = FakeNotifications(.denied)
        let model = await makeModel(time, folder: scratchFolder(), notifications: client)
        #expect(await !model.allowReminders())
        #expect(model.reminderPermission == .denied)
    }

    @Test func badLinksAreIgnored() {
        let good = ["today", "today?minutes=15", "plan", "session/\(UUID().uuidString)", "recap/20000"]
        for text in good { #expect(DeepLink(URL(string: "\(DeepLink.scheme)://\(text)")!) != nil, "\(text)") }
        let bad = ["\(DeepLink.scheme)://session/nope", "https://today", "\(DeepLink.scheme)://erase", "\(DeepLink.scheme)://recap/99999999999999999999", "\(DeepLink.scheme)://"]
        for text in bad { if let url = URL(string: text) { #expect(DeepLink(url) == nil, "\(text)") } }
        #expect(DeepLink(URL(string: "\(DeepLink.scheme)://today?minutes=9999")!) == .today(minutes: nil))
        let id = UUID()
        #expect(DeepLink(DeepLink.capsule(id).url) == .capsule(id))
    }

    @Test @MainActor func linksToDeletedThingsExplainThemselves() async {
        let model = await makeModel(time, folder: scratchFolder())
        model.finishOnboarding()
        for link in [DeepLink.session(UUID()), .experiment(UUID()), .capsule(UUID()), .recap(fixtureDay - 70)] {
            model.notice = nil
            model.open(link.url)
            #expect(model.notice != nil && model.sheet == nil && !model.showsSession)
        }
        model.begin(activity(), minutes: 15)
        model.showsSession = false
        model.open(DeepLink.session(model.workspace.sessions[0].id).url)
        #expect(model.showsSession)
    }

    // MARK: Widget

    @Test @MainActor func theWidgetIsGenericUntilAskedAndClearsOnErase() async throws {
        let widget = SpyWidget(), model = await makeModel(time, folder: scratchFolder(), widget: widget)
        model.addPlan(activity("My private plan"), day: fixtureDay, minuteOfDay: nil, reminder: false, repeats: [])
        #expect(model.widgetSnapshot().nextTitle == nil)
        model.updateProfile { $0.widgetShowsPlan = true }
        #expect(model.widgetSnapshot().nextTitle == "My private plan")
        let text = String(decoding: try JSONEncoder().encode(model.widgetSnapshot()), as: UTF8.self)
        for word in ["note", "photo", "experiment", "seconds", "usage"] { #expect(!text.lowercased().contains(word)) }
        #expect(await model.eraseEverything())
        #expect(widget.snapshot?.nextTitle == nil)
    }

    @Test func yesterdaysPlanIsStale() {
        let snapshot = WidgetSnapshot(updatedAt: .now, nextTitle: "Plan", nextMinutes: 10, minutesChoice: 15, dayNumber: fixtureDay.number)
        #expect(TodayTimeline.isCurrent(snapshot, dayNumber: fixtureDay.number) && !TodayTimeline.isCurrent(snapshot, dayNumber: fixtureDay.number + 1))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = newYork
        #expect(WidgetSnapshot.dayNumber(fixtureDay.date(minuteOfDay: 1_439, in: newYork), calendar: calendar) == fixtureDay.number)
    }

    // MARK: Challenges

    @Test func invitationsRoundTripWithoutPersonalData() throws {
        var challenge = Challenge(createdAt: .now, modifiedAt: .now, title: "Seven walks", activity: "Walk", firstDay: fixtureDay, lastDay: fixtureDay + 6)
        challenge.checkedDays = [fixtureDay]
        let data = try ChallengeFile(challenge).encoded()
        #expect(!String(decoding: data, as: UTF8.self).contains("checked"))
        let received = try ChallengeFile.read(data, today: fixtureDay, now: .now)
        #expect(received.title == "Seven walks" && received.checkedDays.isEmpty && received.isInvitation && received.id != challenge.id)
    }

    @Test func badInvitationsAreRefused() {
        func read(_ json: String) throws -> Challenge { try ChallengeFile.read(Data(json.utf8), today: fixtureDay, now: .now) }
        let ok = #""firstDay":"2026-03-04","lastDay":"2026-03-10""#
        #expect(throws: ChallengeFile.Failure.unreadable) { try read("[]") }
        #expect(throws: ChallengeFile.Failure.newerVersion) { try read(#"{"schema":2,"title":"x",\#(ok)}"#) }
        #expect(throws: ChallengeFile.Failure.badTitle) { try read(#"{"schema":1,"title":"\#(String(repeating: "x", count: 81))",\#(ok)}"#) }
        #expect(throws: ChallengeFile.Failure.badTitle) { try read(#"{"schema":1,"title":"a\u202Eb",\#(ok)}"#) }
        #expect(throws: ChallengeFile.Failure.badDates) { try read(#"{"schema":1,"title":"x","firstDay":"2026-02-30","lastDay":"2026-03-10"}"#) }
        #expect(throws: ChallengeFile.Failure.badDates) { try read(#"{"schema":1,"title":"x","firstDay":"2026-03-10","lastDay":"2026-03-04"}"#) }
        #expect(throws: ChallengeFile.Failure.ended) { try read(#"{"schema":1,"title":"x","firstDay":"2026-01-01","lastDay":"2026-01-02"}"#) }
        #expect(throws: ChallengeFile.Failure.tooLarge) { try ChallengeFile.read(Data(count: 9_000), today: fixtureDay, now: .now) }
    }
}
