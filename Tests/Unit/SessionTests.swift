import Foundation
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("Sessions") struct SessionTests {
    let time = TestClock()

    @Test func pausedTimeIsNotCounted() {
        var s = SessionEngine.start(activity(), minutes: 15, clock: time.clock)
        time.advance(300)
        s = SessionEngine.pause(s, at: time.now)
        time.advance(3_600)
        #expect(SessionEngine.credited(s, at: time.now) == 300)
        s = SessionEngine.resume(s, at: time.now)
        time.advance(120)
        s = SessionEngine.finish(s, at: time.now)
        #expect(s.accumulated == 420)
        #expect(s.status == .awaitingReview)
        #expect(s.credit == 0, "Nothing counts until the person confirms")
    }

    @Test func survivesBeingStoredMidSession() throws {
        let s = SessionEngine.start(activity(), minutes: 15, clock: time.clock)
        let restored = try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(s))
        time.advance(200)
        #expect(SessionEngine.remaining(restored, at: time.now) == 700)
    }

    @Test func neverCreditsMoreThanPlanned() {
        let s = SessionEngine.start(activity(), minutes: 15, clock: time.clock)
        time.advance(9 * 3_600)
        let settled = SessionEngine.settle(s, at: time.now)
        #expect(settled?.accumulated == 900)
        #expect(settled?.endedWhileAway == true)
        #expect(settled?.status == .awaitingReview)
    }

    @Test func aChangedClockIsNoticedAndNotCounted() {
        let s = SessionEngine.start(activity(), minutes: 15, clock: time.clock)
        time.advance(60)
        time.changeWall(by: 7_200)
        let forward = SessionEngine.elapsed(s, at: time.now)
        #expect(forward.seconds == 60 && forward.anomaly)
        time.changeWall(by: -20_000)
        let back = SessionEngine.elapsed(s, at: time.now)
        #expect(back.seconds == 60 && back.anomaly)
    }

    @Test func aRestartFallsBackToTheWallClockAndStaysPositive() {
        let s = SessionEngine.start(activity(), minutes: 30, clock: time.clock)
        time.restartPhone(after: 600)
        #expect(SessionEngine.elapsed(s, at: time.now).seconds == 600)
        time.changeWall(by: -5_000)
        let odd = SessionEngine.elapsed(s, at: time.now)
        #expect(odd.seconds == 0 && odd.anomaly)
    }

    @Test func daylightSavingDoesNotStretchASession() {
        // Clocks jump from 2:00 to 3:00 on 8 March 2026 in New York.
        let night = TestClock(LocalDay(year: 2026, month: 3, day: 8), minute: 1 * 60 + 50)
        let s = SessionEngine.start(activity(), minutes: 30, clock: night.clock)
        night.advance(1_200)
        #expect(SessionEngine.elapsed(s, at: night.now) == .init(seconds: 1_200, anomaly: false))
    }

    @Test func changingTimeZoneKeepsTheOriginalDay() {
        let s = SessionEngine.start(activity(), minutes: 30, clock: time.clock)
        time.travel(to: "Asia/Tokyo")
        time.advance(600)
        #expect(SessionEngine.elapsed(s, at: time.now).anomaly == false)
        #expect(SessionEngine.finish(s, at: time.now).day == fixtureDay)
    }

    @Test func extendingAndFinishingEarly() {
        var s = SessionEngine.start(activity(), minutes: 10, clock: time.clock)
        s = SessionEngine.extend(s, minutes: 5, at: time.now)
        #expect(SessionEngine.remaining(s, at: time.now) == 900)
        time.advance(120)
        s = SessionEngine.finish(s, at: time.now)
        s = SessionEngine.confirm(s, outcome: .partly, seconds: 120, rating: nil, note: "")
        #expect(s.credit == 120 && s.isMoment)
    }

    @Test func moreTimeAfterTheTimerEndsRestartsIt() {
        var s = SessionEngine.start(activity(), minutes: 10, clock: time.clock)
        time.advance(600)
        s = SessionEngine.settle(s, at: time.now)!
        s = SessionEngine.extend(s, minutes: 5, at: time.now)
        #expect(s.status == .running && SessionEngine.remaining(s, at: time.now) == 300)
    }

    @Test func cancelLeavesNoCredit() {
        var s = SessionEngine.start(activity(), minutes: 15, clock: time.clock)
        time.advance(300)
        s = SessionEngine.cancel(s, at: time.now)
        #expect(s.status == .canceled && s.credit == 0 && !s.isMoment)
        #expect(SessionEngine.confirm(s, outcome: .done, seconds: 300, rating: .yes, note: "").credit == 0)
    }

    @Test func skippedCountsNothingAndNegativeTimeIsClamped() {
        var s = SessionEngine.finish(SessionEngine.start(activity(), minutes: 15, clock: time.clock), at: time.now)
        #expect(SessionEngine.confirm(s, outcome: .skipped, seconds: 900, rating: nil, note: "").credit == 0)
        s = SessionEngine.confirm(s, outcome: .done, seconds: -50, rating: nil, note: "")
        #expect(s.credit == 0)
    }

    @Test @MainActor func finishingTwiceCreatesOneRecord() async throws {
        let model = await makeModel(time, folder: scratchFolder())
        #expect(model.begin(activity(), minutes: 15))
        let id = try #require(model.workspace.openSession?.id)
        time.advance(900)
        model.settleSession()
        model.finishSession()
        await model.confirmSession(id, outcome: .done, seconds: 900, rating: .yes, note: "", photo: nil)
        await model.confirmSession(id, outcome: .done, seconds: 900, rating: .yes, note: "", photo: nil)
        #expect(model.workspace.sessions.count == 1)
        #expect(model.workspace.moments(in: DayRange(fixtureDay, fixtureDay)).map(\.credit) == [900])
    }

    @Test @MainActor func onlyOneSessionCanBeOpen() async {
        let model = await makeModel(time, folder: scratchFolder())
        #expect(model.begin(activity(), minutes: 15))
        #expect(!model.begin(activity("Second"), minutes: 5))
        #expect(model.workspace.sessions.count == 1 && model.showsSession)
    }

    /// The core path, with the app killed halfway through.
    @Test @MainActor func fifteenMinutesSurviveAForceQuit() async throws {
        let folder = scratchFolder()
        var model: AppModel? = await makeModel(time, folder: folder)
        model?.begin(activity(), minutes: 15)
        time.advance(240)
        model?.pauseSession()
        time.advance(1_000)
        model?.resumeSession()
        await model?.flush()
        model = nil
        time.advance(660)
        let back = await makeModel(time, folder: folder)
        let open = try #require(back.workspace.openSession)
        #expect(open.status == .awaitingReview && open.accumulated == 900 && !open.endedWhileAway)
        await back.confirmSession(open.id, outcome: .done, seconds: 900, rating: .yes, note: "", photo: nil)
        await back.flush()
        let again = await makeModel(time, folder: folder)
        #expect(again.workspace.sessions.map(\.id) == [open.id])
        #expect(again.workspace.sessions[0].credit == 900)
    }

    @Test @MainActor func correctingAndDeletingRecalculates() async throws {
        let model = await makeModel(time, folder: scratchFolder())
        model.logManually(activity(), day: fixtureDay, minuteOfDay: nil, seconds: 900, outcome: .done, rating: .yes, note: "")
        let id = model.workspace.sessions[0].id
        model.editSession(id, seconds: 600, outcome: .partly, rating: .no, note: "")
        let range = DayRange(fixtureDay, fixtureDay)
        #expect(InsightsEngine.summarize(model.workspace, range: range, today: fixtureDay).seconds == 600)
        model.deleteSession(id)
        #expect(InsightsEngine.summarize(model.workspace, range: range, today: fixtureDay).seconds == 0)
        model.undo()
        #expect(model.workspace.sessions[0].credit == 600)
    }
}
