import Foundation
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("Learning") struct LearningTests {
    let now = fixtureDay.date(minuteOfDay: 16 * 60, in: newYork)
    func request(_ minutes: Int = 15, energy: EnergyLevel? = nil, place: PlaceContext = .anywhere, day: LocalDay = fixtureDay) -> SuggestionRequest {
        SuggestionRequest(minutes: minutes, energy: energy, place: place, now: day.date(minuteOfDay: 16 * 60, in: newYork), day: day, dayPart: .afternoon)
    }
    func workspace(_ sessions: [SessionRecord] = []) -> Workspace {
        var ws = Workspace(now: now)
        ws.goals = [Goal(title: "Take better photos", area: .create, now: now)]
        ws.sessions = sessions
        return ws
    }

    @Test func catalogMeetsTheBrief() {
        #expect(Catalog.all.count >= 36)
        #expect(Set(Catalog.all.map(\.area)).count >= 6)
        #expect(Set(Catalog.all.map(\.id)).count == Catalog.all.count)
        #expect(Catalog.all.allSatisfy { $0.minMinutes <= $0.suggestedMinutes && !$0.title.isEmpty })
    }

    @Test func weightsAreTheOnesPromised() {
        #expect(Recommender.weights == [.preference: 0.45, .goal: 0.25, .energy: 0.15, .time: 0.10, .novelty: 0.05])
        #expect(Recommender.activityShare == 0.65)
    }

    @Test func noRatingsIsNeutral() { #expect(PreferenceEvidence().mean == 0.5) }

    @Test func ratingsLoseHalfTheirWeightInTwentyEightDays() {
        #expect(Recommender.decay(ageInDays: 0) == 1)
        #expect(abs(Recommender.decay(ageInDays: 28) - 0.5) < 1e-12)
        #expect(Recommender.decay(ageInDays: -4) == 1)
        let old = logged(day: fixtureDay - 28, minute: 15 * 60 + 45)
        let evidence = Recommender.evidence(from: [old], cutoff: nil, now: now).byActivity["catalog.create.reflection"]
        #expect(abs((evidence?.positiveWeight ?? 0) - 0.5) < 0.001)
        #expect(abs((evidence?.mean ?? 0) - 2.5 / 4.5) < 0.001)
    }

    @Test func missingAndUnsureRatingsAreIgnored() {
        let list = [logged(day: fixtureDay - 1, rating: nil), logged(day: fixtureDay - 2, rating: .unsure)]
        #expect(Recommender.evidence(from: list, cutoff: nil, now: now).byActivity["catalog.create.reflection"] == nil)
    }

    @Test func ratingsChangeTheOrder() throws {
        let fresh = Recommender.rank(workspace(), for: request())
        let low = try #require(fresh.dropFirst(6).first { $0.activity.area == .create } ?? fresh.last)
        let liked = (1...8).map { logged(low.activity.title, id: low.id, day: fixtureDay - 15 - $0, area: low.activity.area) }
        let after = Recommender.rank(workspace(liked), for: request())
        #expect(after.firstIndex { $0.id == low.id }! < fresh.firstIndex { $0.id == low.id }!)
    }

    @Test func hiddenTooLongAndWrongPlaceAreLeftOut() {
        var ws = workspace()
        var hidden = Catalog.all[0]
        hidden.isHidden = true
        ws.activities = [hidden]
        let five = Recommender.rank(ws, for: request(5, place: .home))
        #expect(!five.contains { $0.id == hidden.id })
        #expect(five.allSatisfy { $0.activity.minMinutes <= 5 && $0.minutes <= 5 })
        #expect(five.allSatisfy { $0.activity.places.isEmpty || $0.activity.places.contains(.home) || $0.activity.places.contains(.anywhere) })
    }

    @Test func theSameHistoryGivesTheSameOrder() {
        let a = Recommender.rank(workspace(), for: request()).map(\.id)
        var shuffled = workspace()
        shuffled.goals.reverse()
        #expect(a == Recommender.rank(shuffled, for: request()).map(\.id))
        var flat = Workspace(now: now)
        flat.profile.personalize = false
        let ties = Dictionary(grouping: Recommender.rank(flat, for: request()), by: { ($0.score * 1e9).rounded() })
        #expect(ties.values.allSatisfy { $0.map(\.id) == $0.map(\.id).sorted() })
    }

    @Test func turningPersonalizationOffIgnoresHistory() {
        var ws = workspace((1...10).map { logged("Study", id: "catalog.study.vocab", day: fixtureDay - $0, area: .study) })
        ws.profile.personalize = false
        var blank = workspace()
        blank.goals = ws.goals
        blank.profile.personalize = false
        #expect(Recommender.rank(ws, for: request()).map(\.id) == Recommender.rank(blank, for: request()).map(\.id))
    }

    @Test func reasonsUseRealCountsOnlyAfterFive() throws {
        let four = (1...4).map { logged(day: fixtureDay - $0) }
        let six = four + [logged(day: fixtureDay - 5), logged(day: fixtureDay - 6, rating: .no)]
        func reason(_ sessions: [SessionRecord]) throws -> String {
            let pick = try #require(Recommender.rank(workspace(sessions), for: request()).first { $0.id == "catalog.create.reflection" })
            return pick.reason(minutes: 15)
        }
        #expect(try reason(four).contains("Fits your 15 minutes"))
        let text = try reason(six)
        #expect(text.contains("5 of 6") && !text.contains("%"))
    }

    @Test func ideasUnrelatedToAGoalNeverClaimIt() {
        let ranked = Recommender.rank(workspace(), for: request(30))
        #expect(ranked.first { $0.id == "catalog.create.reflection" }?.goal != nil)
        #expect(ranked.filter { $0.activity.area != .create }.allSatisfy { $0.goal == nil })
    }

    @Test @MainActor func anotherIdeaVisitsEverythingBeforeRepeating() async {
        let model = await makeModel(TestClock(), folder: scratchFolder())
        model.changeChoices { $0.minutes = 5 }
        let total = Recommender.rank(model.workspace, for: request(5)).count
        var seen: [String] = []
        for _ in 0..<total { if let id = model.suggestion?.id { seen.append(id) }; model.anotherIdea() }
        #expect(Set(seen).count == total && total > 5)
        #expect(model.suggestion != nil)
    }

    @Test @MainActor func forgettingSurvivesARelaunchAndKeepsHistory() async {
        let time = TestClock(), folder = scratchFolder()
        let model = await makeModel(time, folder: folder)
        for offset in 0..<6 { model.logManually(activity(), day: fixtureDay - offset, minuteOfDay: 900, seconds: 900, outcome: .done, rating: .yes, note: "") }
        time.advance(3_600)
        model.forgetPreferences()
        await model.flush()
        let back = await makeModel(time, folder: folder)
        #expect(back.workspace.sessions.count == 6)
        #expect(Recommender.evidence(from: back.workspace.sessions, cutoff: back.workspace.profile.learningCutoff, now: time.now.wall).byActivity.isEmpty)
    }

    /// Walks forward through a fictional ten weeks. Each day both rankings see only the past, then
    /// are scored on whether their first pick is something this person rates as worth it.
    @Test func personalizedOrderBeatsAFixedOrderOnDatedHistory() {
        let taste: [String: Double] = ["catalog.create.photowalk": 0.1, "catalog.create.reflection": 0.15, "catalog.create.choose": 0.95,
                                       "catalog.study.vocab": 0.9, "catalog.rest.tea": 0.9, "catalog.friends.walk": 0.2]
        var random = SeededGenerator(seed: 5)
        var history: [SessionRecord] = []
        var learned = 0.0, fixed = 0.0, days = 0
        for offset in stride(from: 70, through: 1, by: -1) {
            let day = fixtureDay - offset
            if offset <= 35 {
                var ws = workspace(history), flat = ws
                ws.profile.personalize = true
                flat.profile.personalize = false
                func value(_ ws: Workspace) -> Double {
                    let pick = Recommender.rank(ws, for: request(20, day: day)).first { taste[$0.id] != nil }
                    return pick.flatMap { taste[$0.id] } ?? 0
                }
                learned += value(ws); fixed += value(flat); days += 1
            }
            for (id, chance) in taste.sorted(by: { $0.key < $1.key }) where Double.random(in: 0..<1, using: &random) < 0.4 {
                guard let item = Catalog.byID[id] else { Issue.record("Missing \(id)"); continue }
                history.append(logged(item.title, id: id, day: day, area: item.area, rating: Double.random(in: 0..<1, using: &random) < chance ? .yes : .no))
            }
        }
        print("RANKING learned=\(learned / Double(days)) fixed=\(fixed / Double(days)) days=\(days)")
        #expect(learned > fixed)
    }
}
