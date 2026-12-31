import Foundation
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("Future") struct FutureTests {
    func plan(_ minutes: Int = 15, _ times: Int = 4, share: Double = 1, weeks: Int = 12, days: Set<Weekday> = []) -> ScenarioPlan {
        ScenarioPlan(minutes: minutes, sessionsPerWeek: times, followThrough: share, startDay: fixtureDay, weeks: weeks, weekdays: days)
    }

    @Test func fifteenMinutesFourTimesForTwelveWeeks() {
        let full = FutureEngine.project(plan())
        #expect(full.sessions == 48 && full.scheduledMinutes == 720)
        #expect(Phrase.hours(minutes: full.adjustedMinutes) == "12 hr")
        let most = FutureEngine.project(plan(share: 0.75))
        #expect(most.adjustedMinutes == 540 && Phrase.hours(minutes: most.adjustedMinutes) == "9 hr")
        #expect(FutureEngine.project(plan(30)).adjustedMinutes == 1_440)
    }

    @Test func zeroFollowThroughIsZero() {
        let none = FutureEngine.project(plan(share: 0))
        #expect(none.adjustedMinutes == 0 && none.points.allSatisfy { $0.minutes == 0 } && none.points.count == 13)
    }

    @Test func chosenWeekdaysCountRealDatesAcrossDaylightSaving() {
        #expect(FutureEngine.project(plan(weeks: 4, days: [.monday, .sunday])).sessions == 8)
        let march = DayRange(LocalDay(year: 2026, month: 3, day: 1), LocalDay(year: 2026, month: 3, day: 31))
        #expect(FutureEngine.eligibleDates(in: march, weekdays: [.sunday]) == 5)
        #expect(FutureEngine.eligibleDates(in: march, weekdays: [.wednesday]) == 4)
    }

    @Test @MainActor func applyingAPlanChangesTheGoalNotHistoryAndCanBeUndone() async throws {
        let model = await makeModel(TestClock(), folder: scratchFolder())
        let goal = Goal(title: "Take better photos", area: .create, now: model.clock.now)
        model.saveGoal(goal, addStarterPath: true)
        model.logManually(activity(goal: goal.id), day: fixtureDay, minuteOfDay: nil, seconds: 900, outcome: .done, rating: .yes, note: "")
        let before = model.workspace
        model.applyScenario(plan(30, 5), goalID: goal.id)
        #expect(model.workspace.goals[0].minutes == 30 && model.workspace.goals[0].sessionsPerWeek == 5)
        #expect(model.workspace.sessions == before.sessions)
        model.undo()
        #expect(model.workspace.goals[0].minutes == before.goals[0].minutes && model.workspace.goals[0].sessionsPerWeek == before.goals[0].sessionsPerWeek)
    }

    @Test @MainActor func milestonesFollowTheRecords() async throws {
        let model = await makeModel(TestClock(), folder: scratchFolder())
        let goal = Goal(title: "Take better photos", area: .create, now: model.clock.now)
        model.saveGoal(goal, addStarterPath: true)
        for offset in 0..<3 { model.logManually(activity("Photo walk", id: "catalog.create.photowalk", goal: goal.id), day: fixtureDay - offset, minuteOfDay: 960, seconds: 900, outcome: .done, rating: nil, note: "") }
        #expect(SkillEngine.progress(model.workspace, goalID: goal.id)[1].isMet)
        model.deleteSession(model.workspace.sessions[0].id)
        let walks = SkillEngine.progress(model.workspace, goalID: goal.id)[1]
        #expect(walks.current == 2 && !walks.isMet)
    }

    @Test func achievementsAreDerived() {
        var ws = Workspace(now: .now)
        #expect(SkillEngine.achievements(ws).values.allSatisfy { !$0 })
        ws.sessions = [logged("One", day: fixtureDay), logged("Two", day: fixtureDay), logged("Three", day: fixtureDay - 1)]
        ws.memories = [Memory(day: fixtureDay, title: "x", now: .now)]
        let earned = SkillEngine.achievements(ws)
        #expect(earned[.threeActivities] == true && earned[.firstReflection] == true && earned[.firstMemory] == true && earned[.firstExperiment] == false)
        ws.sessions.removeLast()
        #expect(SkillEngine.achievements(ws)[.threeActivities] == false)
    }
}
