import Foundation
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("Experiments") struct ExperimentTests {
    let id = UUID()
    func experiment(_ metric: TrialMetric = .startedWithin15) -> Experiment {
        Experiment(id: id, createdAt: .now, modifiedAt: .now, question: "Q", routineA: "A", routineB: "B", metric: metric, outcomeQuestion: "?", weekdays: Weekday.weekdays,
                   startDay: fixtureDay, plannedCount: 14, usefulDifference: 20, seed: 42)
    }
    func slots(_ conditions: [TrialCondition]) -> [TrialAssignment] {
        conditions.enumerated().map { TrialAssignment(createdAt: .now, modifiedAt: .now, experimentID: id, index: $0.offset, day: fixtureDay + $0.offset, condition: $0.element, originalDay: fixtureDay + $0.offset) }
    }
    func answers(_ slots: [TrialAssignment], a: [Double?], b: [Double?]) -> [TrialObservation] {
        var a = a[...], b = b[...]
        return slots.map { slot in
            let value = slot.condition == .a ? a.popFirst() ?? nil : b.popFirst() ?? nil
            return TrialObservation(createdAt: .now, modifiedAt: .now, experimentID: id, assignmentID: slot.id, day: slot.day, value: value)
        }
    }
    let pairs: [TrialCondition] = [.a, .b, .b, .a, .a, .b, .b, .a, .a, .b, .b, .a, .a, .b]

    /// The worked example from the brief.
    @Test func thirteenOfFourteenFixture() throws {
        let plan = slots(pairs)
        let result = ExperimentEngine.analyze(experiment(), assignments: plan, observations: answers(plan, a: [1, 0, 1, nil, 0, 1, 0], b: [1, 1, 0, 1, 1, 0, 1]))
        #expect(result.a.successes == 3 && result.a.recorded == 6 && result.a.rate == 0.5)
        #expect(result.b.successes == 5 && result.b.recorded == 7)
        #expect(Phrase.percent(try #require(result.b.rate)) == "71.4%")
        #expect(abs(try #require(result.difference) - 21.428_571) < 0.001)
        #expect(Phrase.points(try #require(result.difference)) == "+21.4 percentage points")
        #expect(Phrase.points(-6.66) == "−6.7 percentage points", "The same minus sign as every other difference")
        #expect(result.recorded == 13 && result.planned == 14 && result.hasEnough)
        #expect(result.missingDays == [plan.filter { $0.condition == .a }[3].day])
    }

    @Test func swappingRoutinesFlipsTheSign() throws {
        let plan = slots(pairs), flipped = slots(pairs.map(\.other))
        let one = ExperimentEngine.analyze(experiment(), assignments: plan, observations: answers(plan, a: [1, 0, 1, nil, 0, 1, 0], b: [1, 1, 0, 1, 1, 0, 1]))
        let two = ExperimentEngine.analyze(experiment(), assignments: flipped, observations: answers(flipped, a: [1, 1, 0, 1, 1, 0, 1], b: [1, 0, 1, nil, 0, 1, 0]))
        #expect(abs(try #require(one.difference) + (try #require(two.difference))) < 1e-9)
    }

    @Test func tooLittleInformation() {
        let plan = slots(pairs)
        let four = ExperimentEngine.analyze(experiment(), assignments: plan, observations: answers(plan, a: [1, 1, 1, 1], b: [1, 1, 1, 1, 1, 1, 1]))
        #expect(!four.hasEnough && four.a.recorded == 4)
        let long = slots(Array(repeating: [.a, .b], count: 10).flatMap { $0 })
        let sparse = ExperimentEngine.analyze(experiment(), assignments: long, observations: answers(long, a: [1, 1, 1, 1, 1, 1], b: [0, 0, 0, 0, 0, 0]))
        #expect(!sparse.hasEnough, "12 of 20 is under 70%")
        #expect(ExperimentResultText.headline(sparse).contains("Too little information"))
    }

    @Test func numericOutcomesUseTheMedian() {
        let plan = slots(pairs)
        let result = ExperimentEngine.analyze(experiment(.minutes), assignments: plan, observations: answers(plan, a: [10, 12, 14, 200, 11, 13, 12], b: [20, 22, 18, 21, 19, 24]))
        #expect(result.a.median == 12 && result.b.median == 20.5 && result.difference == 8.5)
    }

    @Test func notFollowingIsCountedApartFromTheAnswer() {
        let plan = slots(pairs)
        var list = answers(plan, a: Array(repeating: 1, count: 7), b: Array(repeating: 0, count: 7))
        list[0].adherence = .notFollowed
        list[1].adherence = .partly
        let result = ExperimentEngine.analyze(experiment(), assignments: plan, observations: list)
        #expect(result.a.notFollowed == 1 && result.b.notFollowed == 1 && result.a.recorded == 7 && result.a.rate == 1)
    }

    @Test(arguments: [UInt64(1), 2, 7, 42, 99]) func schedulesAreBalancedAndStable(seed: UInt64) {
        let days = ExperimentEngine.eligibleDays(from: fixtureDay, weekdays: Weekday.weekdays, count: 14)
        let one = ExperimentEngine.schedule(experimentID: id, days: days, design: .randomizedPairs, seed: seed, now: .now)
        let two = ExperimentEngine.schedule(experimentID: id, days: days, design: .randomizedPairs, seed: seed, now: .now)
        #expect(one.map(\.condition) == two.map(\.condition))
        #expect(one.filter { $0.condition == .a }.count == 7)
        #expect(one.allSatisfy { Weekday.weekdays.contains($0.day.weekday) } && one.count == 14)
        for weekday in Weekday.weekdays {
            let same = one.filter { $0.day.weekday == weekday }
            #expect(abs(same.filter { $0.condition == .a }.count - same.filter { $0.condition == .b }.count) <= 1)
        }
    }

    @Test func differentSeedsGiveDifferentOrders() {
        let days = ExperimentEngine.eligibleDays(from: fixtureDay, weekdays: Weekday.weekdays, count: 14)
        let orders = Set((1...20).map { ExperimentEngine.schedule(experimentID: id, days: days, design: .randomizedPairs, seed: $0, now: .now).map { $0.condition.rawValue }.joined() })
        #expect(orders.count > 10)
    }

    @Test func pausingMovesOnlyUnrecordedDays() {
        let days = ExperimentEngine.eligibleDays(from: fixtureDay, weekdays: Weekday.weekdays, count: 10)
        let plan = ExperimentEngine.schedule(experimentID: id, days: days, design: .randomizedPairs, seed: 3, now: .now)
        let observed = Set(plan.prefix(3).map(\.id))
        let moved = ExperimentEngine.resume(plan, observed: observed, pausedOn: days[4], resumeOn: days[4] + 7, weekdays: Weekday.weekdays)
        #expect(moved.prefix(4).map(\.day) == plan.prefix(4).map(\.day), "Recorded and earlier missed days stay")
        #expect(moved.dropFirst(4).allSatisfy { $0.day >= days[4] + 7 && Weekday.weekdays.contains($0.day.weekday) })
        #expect(moved.map(\.condition) == plan.map(\.condition))
        #expect(Set(moved.map(\.day)).count == 10)
    }

    @Test func startWindowIsFifteenMinutesEitherWay() {
        var slot = slots([.a])[0]
        slot.plannedMinute = 16 * 60
        #expect(ExperimentEngine.startedInWindow(logged(day: fixtureDay, minute: 16 * 60 + 15), assignment: slot) == true)
        #expect(ExperimentEngine.startedInWindow(logged(day: fixtureDay, minute: 16 * 60 + 16), assignment: slot) == false)
        #expect(ExperimentEngine.startedInWindow(logged(day: fixtureDay, minute: 15 * 60 + 45), assignment: slot) == true)
        #expect(ExperimentEngine.startedInWindow(logged(day: fixtureDay + 1), assignment: slot) == nil)
    }

    @Test @MainActor func aSessionAnswersItsTrialAndEditsKeepHistory() async throws {
        let time = TestClock(), model = await makeModel(time, folder: scratchFolder())
        model.startExperiment(model.draft(from: ExperimentTemplate.all[0]))
        let experiment = try #require(model.workspace.currentExperiment)
        #expect(model.workspace.assignments.count == 14)
        var slot = try #require(model.todaysSlot(experiment))
        model.setPlannedMinute(15 * 60, for: slot)
        slot = try #require(model.todaysSlot(experiment))
        model.startTrialSession(experiment, slot: slot)
        time.advance(900)
        model.settleSession()
        await model.confirmSession(try #require(model.workspace.openSession?.id), outcome: .done, seconds: 900, rating: nil, note: "", photo: nil)
        #expect(model.observation(for: slot)?.value == 1 && model.observation(for: slot)?.adherence == nil)
        model.record(0, adherence: .partly, for: slot)
        let edited = try #require(model.observation(for: slot))
        #expect(edited.value == 0 && edited.revisions.map(\.value) == [1])
        #expect(model.workspace.currentExperiment?.id == experiment.id)
    }

    @Test @MainActor func eachRoutineRunsForItsOwnTime() async throws {
        let model = await makeModel(TestClock(), folder: scratchFolder())
        model.startExperiment(model.draft(from: ExperimentTemplate.all[1]))
        let experiment = try #require(model.workspace.currentExperiment), slot = try #require(model.todaysSlot(experiment))
        model.startTrialSession(experiment, slot: slot)
        #expect(model.workspace.openSession?.plannedSeconds == (slot.condition == .a ? 1_800 : 600))
        #expect(experiment.minutes(for: .a) == 30 && experiment.minutes(for: .b) == 10)
    }

    @Test @MainActor func changingTheQuestionStartsANewVersion() async throws {
        let model = await makeModel(TestClock(), folder: scratchFolder())
        model.startExperiment(model.draft(from: ExperimentTemplate.all[1]))
        let first = try #require(model.workspace.currentExperiment)
        var draft = model.draft(from: first)
        draft.question = "Something else?"
        model.startExperiment(draft)
        #expect(model.workspace.experiments.count == 1, "A second one can't start by accident")
        model.startExperiment(draft, replacing: first)
        let second = try #require(model.workspace.currentExperiment)
        #expect(second.version == 2 && second.previousVersionID == first.id)
        #expect(model.workspace.experiments[id: first.id]?.status == .archived)
        #expect(model.workspace.assignments(for: first.id).count == 14)
    }

    @Test @MainActor func archivedResultsStayReadable() async throws {
        let time = TestClock()
        let folder = scratchFolder(), media = MediaStore(root: folder.appending(path: "m"))
        let ws = await SampleData.build(clock: time.clock, media: media, days: 28, perDay: 1...2, withArt: false)
        let done = try #require(ws.experiments.first)
        let result = ExperimentEngine.analyze(done, assignments: ws.assignments(for: done.id), observations: ws.observations(for: done.id))
        #expect(result.a.successes == 3 && result.a.recorded == 6 && result.b.successes == 5 && result.b.recorded == 7)
        #expect(ExperimentResultText.headline(result) == "B was ahead by 21.4 percentage points")
    }
}
