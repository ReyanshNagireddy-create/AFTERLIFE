import Foundation
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("Learning which reminders help") struct CueLearnerTests {
    let evening = CueContext(purposeID: PurposeOption.reply, duration: .short, dayPart: .evening, isWeekend: false, extends: .rarely)
    let now = moment(19, 0, day: fixtureDay)

    /// One rated plan `daysAgo` days ago.
    func rated(_ kind: CueKind, _ helpful: Bool?, daysAgo: Int, part: DayPart = .evening, generation: Int = 0, reason: CueReason = .yourChoice, hour: Int = 18) -> IntentPlan {
        let start = moment(hour, 0, day: fixtureDay - daysAgo)
        var made = plan(start, end: start.addingTimeInterval(300), cue: cue(kind, part: part, generation: generation, reason: reason)).0
        made.helpful = helpful
        made.ratedAt = helpful == nil ? nil : start.addingTimeInterval(400)
        return made
    }
    func settings(_ change: (inout AttentionSettings) -> Void = { _ in }) -> AttentionSettings {
        var value = AttentionSettings(); value.learns = true; value.explores = true; change(&value); return value
    }

    @Test("With no ratings the estimate is one half") func prior() {
        let estimate = CueLearner.estimate(.bell, in: evening, from: [], now: now)
        #expect(estimate.mean == 0.5 && estimate.total == 0 && estimate.contextWeight == 0)
    }

    @Test("A rating loses half its weight in 28 days") func decay() {
        let context = cue(part: .morning).context
        let list = [CueLearner.Rating(planID: UUID(), cue: .bell, context: context, helpful: true, at: now.addingTimeInterval(-28 * 86_400))]
        let estimate = CueLearner.estimate(.bell, in: evening, from: list, now: now)
        #expect(abs(estimate.effective - 0.5) < 1e-9 && abs(estimate.pooledMean - 2.5 / 4.5) < 1e-9 && estimate.mean == estimate.pooledMean)
    }

    @Test("Matching situations are blended in by how much they hold") func blending() {
        let list = (0..<8).map { _ in CueLearner.Rating(planID: UUID(), cue: .bell, context: evening, helpful: true, at: now) }
            + (0..<8).map { _ in CueLearner.Rating(planID: UUID(), cue: .bell, context: cue(part: .morning).context, helpful: false, at: now) }
        let estimate = CueLearner.estimate(.bell, in: evening, from: list, now: now)
        #expect(estimate.contextWeight == 0.5)
        #expect(abs(estimate.mean - (0.5 * (10.0 / 12) + 0.5 * 0.5)) < 1e-9)
        #expect(estimate.low < estimate.mean && estimate.high > estimate.mean)
    }

    @Test("Ties go to the person's own choice") func ties() {
        let list = [CueKind.silentBanner, .bell].map { CueLearner.estimate($0, in: evening, from: [], now: now) }
        #expect(CueLearner.best(list, default: .bell) == .bell && CueLearner.best(list, default: .silentBanner) == .silentBanner)
    }

    @Test("Silence, endings and forgotten patterns teach nothing") func excluded() {
        var forgotten = rated(.bell, false, daysAgo: 2); forgotten.isForgotten = true
        let plans = [rated(.bell, nil, daysAgo: 1), forgotten, rated(.bell, true, daysAgo: 3, generation: 0), plan(moment(18, 0)).0]
        #expect(CueLearner.ratings(plans, generation: 0, before: now).count == 1)
        #expect(CueLearner.ratings(plans, generation: 1, before: now).isEmpty)
    }

    @Test("With trying off, the reminder is always the one chosen") func offMeansOff() {
        var generator = SeededGenerator(seed: 1)
        let plans = (1...20).map { rated(.silentBanner, true, daysAgo: $0) }
        for _ in 0..<200 {
            let pick = CueLearner.decide(settings: settings { $0.explores = false }, plans: plans, context: evening, now: now, day: fixtureDay, zone: newYork, random: &generator)
            #expect(pick.kind == .bell && pick.reason == .yourChoice && pick.probability == 1)
        }
        // Someone who asked for no reminder never gets one back.
        for _ in 0..<200 { #expect(CueLearner.decide(settings: settings { $0.cue = .off }, plans: plans, context: evening, now: now, day: fixtureDay, zone: newYork, random: &generator).kind == .off) }
    }

    @Test("It tries another at most about one time in ten, and once a day") func limits() {
        var generator = SeededGenerator(seed: 7), tried = 0
        for _ in 0..<4_000 {
            let pick = CueLearner.decide(settings: settings(), plans: [], context: evening, now: now, day: fixtureDay, zone: newYork, random: &generator)
            if pick.reason == .trying { tried += 1; #expect(pick.kind == .silentBanner && abs(pick.probability - 0.1) < 1e-9) } else { #expect(abs(pick.probability - 0.9) < 1e-9) }
        }
        #expect((300...500).contains(tried))
        let today = [rated(.silentBanner, nil, daysAgo: 0, reason: .trying, hour: 8)]
        for _ in 0..<300 { #expect(CueLearner.decide(settings: settings(), plans: today, context: evening, now: now, day: fixtureDay, zone: newYork, random: &generator).reason != .trying) }
        for _ in 0..<300 { #expect(CueLearner.decide(settings: settings { $0.explorationPaused = true }, plans: [], context: evening, now: now, day: fixtureDay, zone: newYork, random: &generator).reason != .trying) }
    }

    @Test("Only approved reminders are ever tried") func approval() {
        #expect(Set(CueLearner.eligible(settings())) == [.bell, .silentBanner])
        #expect(!CueLearner.eligible(settings { $0.approvedCues = Set(CueKind.rotating) }).contains(.purposeReminder))
        #expect(!CueLearner.eligible(settings { $0.approvedCues = Set(CueKind.rotating) }).contains(.nextActivity))
        #expect(!CueLearner.eligible(settings()).contains(.off) && CueLearner.eligible(settings { $0.includesNoReminder = true }).contains(.off))
    }

    @Test("It says nothing until there are five rated days") func claims() {
        let nine = (1...9).map { rated(.silentBanner, $0 > 2, daysAgo: $0) }
        #expect(CueLearner.findings(Array(nine.prefix(4)), generation: 0, now: now).isEmpty)
        // Several ratings on one day are still one day.
        #expect(CueLearner.findings((0..<9).map { rated(.silentBanner, true, daysAgo: 1, hour: 17 + $0 % 3) }, generation: 0, now: now).isEmpty)
        let finding = CueLearner.findings(nine, generation: 0, now: now).first
        #expect(finding?.helpful == 7 && finding?.total == 9 && finding?.dayPart == .evening)
    }

    @Test("Later answers never reach an earlier decision") func noLeakage() {
        let plans = (0...10).map { rated(.silentBanner, true, daysAgo: $0) }
        let cutoff = moment(12, 0, day: fixtureDay - 5)
        #expect(CueLearner.ratings(plans, generation: 0, before: cutoff).allSatisfy { $0.at <= cutoff })
        #expect(CueLearner.ratings(plans, generation: 0, before: cutoff).count == 5)
        var ws = attentionWorkspace(); ws.intents = plans
        #expect(CueLearner.context(purposeID: PurposeOption.reply, minutes: 5, workspace: ws, now: cutoff, zone: newYork).ratedBefore == 5)
    }

    @Test("Replayed in order, learning beats always using the default") func beatsBaseline() {
        // Fictional person: silent helps in the evening 9 times in 10, a bell 3 in 10.
        var generator = SeededGenerator(seed: 11), history: [IntentPlan] = [], learned = 0, fixed = 0
        for day in 0..<120 {
            let when = moment(18, 0, day: fixtureDay + day)
            let choice = CueLearner.decide(settings: settings(), plans: history, context: evening, now: when, day: fixtureDay + day, zone: newYork, random: &generator)
            func helps(_ kind: CueKind) -> Bool { kind == .silentBanner ? day % 10 != 0 : day % 10 < 3 }
            learned += helps(choice.kind) ? 1 : 0
            fixed += helps(.bell) ? 1 : 0
            var made = plan(when, end: when.addingTimeInterval(300), cue: choice).0
            made.helpful = helps(choice.kind); made.ratedAt = when.addingTimeInterval(400)
            history.append(made)
        }
        #expect(learned > fixed + 20)
    }

    @Test("School facts stay out unless allowed") func schoolConsent() {
        var ws = attentionWorkspace()
        ws.tasks = [SchoolTask(title: "Essay", due: DueMoment(day: fixtureDay, minute: nil, timeZoneID: nil), now: moment(8, 0))]
        #expect(CueLearner.context(purposeID: "reply", minutes: 5, workspace: ws, now: now, zone: newYork).deadline == nil)
        ws.profile.attention.usesSchoolContext = true
        #expect(CueLearner.context(purposeID: "reply", minutes: 5, workspace: ws, now: now, zone: newYork).deadline == .today)
    }

    @Test("A reset holds after the app restarts") @MainActor func reset() async throws {
        let time = TestClock(minute: 16 * 60), folder = scratchFolder(), model = await makeModel(time, folder: folder)
        let made = await model.startIntent(.init(purposeID: PurposeOption.reply, minutes: 5, entry: .app))
        await model.finishIntent(as: .done)
        model.rateCue(made.id, helpful: true)
        #expect(CueLearner.ratings(model.workspace.intents, generation: model.attention.learningGeneration, before: .distantFuture).count == 1)
        model.resetLearning()
        await model.flush()
        let again = await makeModel(time, folder: folder)
        #expect(again.workspace.intents.first?.helpful == true)
        #expect(CueLearner.ratings(again.workspace.intents, generation: again.attention.learningGeneration, before: .distantFuture).isEmpty)
        again.markTooOften(made.id)
        #expect(again.attention.explorationPaused)
    }
}
