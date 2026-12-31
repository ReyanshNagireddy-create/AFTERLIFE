import Foundation
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("History") struct HistoryTests {
    func summary(_ sessions: [SessionRecord], _ range: DayRange, start: Weekday = .monday, today: LocalDay = fixtureDay, reflections: [UsageReflection] = []) -> InsightsSummary {
        var ws = Workspace(now: fixtureDay.start(in: newYork))
        ws.profile.weekStart = start
        ws.sessions = sessions
        ws.reflections = reflections
        return InsightsEngine.summarize(ws, range: range, today: today)
    }

    @Test func daysMatchTheSystemCalendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        for number in stride(from: -40_000, to: 60_000, by: 37) {
            let day = LocalDay(number: number)
            let date = Date(timeIntervalSince1970: Double(number) * 86_400)
            let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
            #expect(day.components == (parts.year!, parts.month!, parts.day!) && day.weekday.rawValue == parts.weekday!)
            #expect(LocalDay(isoString: day.isoString) == day || day.components.year < 1900)
        }
        #expect(LocalDay(isoString: "2026-02-30") == nil)
    }

    @Test func weeksStartWhereThePersonSays() {
        #expect(DayRange.week(containing: fixtureDay, startingOn: .monday) == DayRange(LocalDay(year: 2026, month: 3, day: 2), LocalDay(year: 2026, month: 3, day: 8)))
        #expect(DayRange.week(containing: fixtureDay, startingOn: .sunday).first == LocalDay(year: 2026, month: 3, day: 1))
        let sunday = logged(day: LocalDay(year: 2026, month: 3, day: 1))
        let range = DayRange(fixtureDay - 6, fixtureDay)
        #expect(summary([sunday], range, start: .sunday).weeks.last?.seconds == 900)
        #expect(summary([sunday], range, start: .monday).weeks.last?.seconds == 0)
    }

    @Test func onlyDaysInsideTheRangeCount() {
        let range = DayRange(fixtureDay - 6, fixtureDay)
        let result = summary([logged(day: fixtureDay - 7), logged(day: fixtureDay - 6), logged(day: fixtureDay)], range)
        #expect(result.moments == 2 && result.seconds == 1_800 && result.days.count == 7)
    }

    @Test func aLateSessionBelongsToTheDayItStarted() {
        let time = TestClock(fixtureDay, minute: 23 * 60 + 50)
        var s = SessionEngine.start(activity(), minutes: 20, clock: time.clock)
        time.advance(1_200)
        s = SessionEngine.confirm(SessionEngine.finish(s, at: time.now), outcome: .done, seconds: 1_200, rating: nil, note: "")
        #expect(time.clock.today == fixtureDay + 1 && s.day == fixtureDay)
    }

    @Test func daylightSavingWeeksKeepSevenDays() {
        for day in [LocalDay(year: 2026, month: 3, day: 8), LocalDay(year: 2026, month: 11, day: 1)] {
            let length = (day + 1).start(in: newYork).timeIntervalSince(day.start(in: newYork)) / 3_600
            #expect(length == (day.components.month == 3 ? 23 : 25))
            let week = DayRange.week(containing: day, startingOn: .monday)
            let result = summary(week.days.map { logged(day: $0) }, week, today: week.last)
            #expect(result.days.count == 7 && result.seconds == 7 * 900)
            #expect(LocalDay(day.date(minuteOfDay: 90, in: newYork), in: newYork) == day)
        }
    }

    @Test func travelDoesNotMoveOldRecords() {
        let session = logged(day: fixtureDay, minute: 23 * 60)
        #expect(LocalDay(session.startedAt, in: TimeZone(identifier: "Asia/Tokyo")!) == fixtureDay + 1)
        #expect(summary([session], DayRange(fixtureDay, fixtureDay)).seconds == 900)
    }

    @Test func unknownIsNotZero() {
        var skipped = logged(day: fixtureDay - 2, outcome: .skipped, rating: nil)
        skipped.confirmedSeconds = 0
        let result = summary([logged(day: fixtureDay - 4), skipped], DayRange(fixtureDay - 6, fixtureDay + 1))
        #expect(result.days.map(\.state) == [.beforeStart, .beforeStart, .recorded, .noRecords, .zero, .noRecords, .inProgress, .upcoming])
    }

    @Test func partialWeeksAreMarked() {
        let weeks = summary([logged(day: fixtureDay)], DayRange(fixtureDay - 6, fixtureDay)).weeks
        #expect(weeks.map(\.daysCovered) == [4, 3] && weeks.allSatisfy(\.isPartial))
    }

    @Test func phoneTimeIsNeverAddedToActivityTime() {
        let phone = UsageReflection(day: fixtureDay, seconds: 3_600, category: .video, purpose: .learning, now: .now)
        let result = summary([logged(day: fixtureDay)], DayRange(fixtureDay, fixtureDay), reflections: [phone])
        #expect(result.seconds == 900 && result.usage == [.learning: 3_600])
        #expect(result.goals.reduce(0) { $0 + $1.seconds } == 900)
    }

    @Test func opportunityUsesOnlyUnplannedTime() {
        var ws = Workspace(now: .now)
        let range = DayRange(fixtureDay - 6, fixtureDay)
        ws.reflections = [UsageReflection(day: fixtureDay, seconds: 7_200, category: .video, purpose: .entertainment, now: .now)]
        #expect(InsightsEngine.opportunity(ws, range: range) == nil)
        ws.reflections.append(UsageReflection(day: fixtureDay, seconds: 1_800, category: .video, purpose: .unplanned, now: .now))
        #expect(InsightsEngine.opportunity(ws, range: range)?.unplannedSeconds == 1_800)
    }

    @Test func patternsNeedSixDaysAcrossThreeWeeksOnEachSide() {
        var ws = Workspace(now: .now)
        let long = (0..<8).map { logged("Walk", id: "x", day: fixtureDay - $0 * 3, minutes: 30, rating: .no) }
        ws.sessions = long + (0..<5).map { logged(day: fixtureDay - 1 - $0 * 3, minutes: 10) }
        #expect(!PatternEngine.findings(ws, today: fixtureDay).contains { $0.kind == .shortLong })
        ws.sessions = long + (0..<7).map { logged(day: fixtureDay - 1 - $0 * 3, minutes: 10) }
        let finding = PatternEngine.findings(ws, today: fixtureDay).first { $0.kind == .shortLong }
        #expect(finding?.first.days == 7 && finding?.second.days == 8 && finding?.points == -100)
        // Several sessions on one day still count once.
        ws.sessions = long + (0..<20).map { _ in logged(day: fixtureDay - 1, minutes: 10) }
        #expect(!PatternEngine.findings(ws, today: fixtureDay).contains { $0.kind == .shortLong })
    }
}
