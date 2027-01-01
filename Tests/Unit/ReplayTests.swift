import Foundation
import PDFKit
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("Weekly replay") struct ReplayTests {
    let now = reading(moment(23, 0, day: fixtureDay + 10))
    func week(_ ws: Workspace, _ day: LocalDay = fixtureDay, filter: ReplayFilter = ReplayFilter(), now: ClockReading? = nil, zone: TimeZone = newYork) -> AttentionReport {
        ReportEngine.make(ws, range: ReportEngine.week(containing: day, ws), zone: zone, now: now ?? self.now, filter: filter)
    }
    func value(_ report: AttentionReport, _ id: String) -> Double? { report.metrics.first { $0.id == id }?.value }

    @Test("Overlapping stretches are counted once") func overlap() {
        var ws = attentionWorkspace()
        let app = AppAlias(name: "Video app", now: moment(8, 0)); ws.aliases = [app]
        ws.add(plan(moment(16, 0), minutes: 10, end: moment(16, 10)))
        ws.signal(.appOpened, moment(16, 5), app.id); ws.signal(.appClosed, moment(16, 20), app.id)
        #expect(value(week(ws), "observed") == 1_200)
    }

    @Test("A stretch across midnight is split, and the halves add up") func midnight() {
        var ws = attentionWorkspace()
        ws.add(plan(moment(23, 50), minutes: 30, end: moment(0, 25, day: fixtureDay + 1)))
        let first = ReplayEngine.day(fixtureDay, ws, zone: newYork, now: now.wall), second = ReplayEngine.day(fixtureDay + 1, ws, zone: newYork, now: now.wall)
        #expect(ReplayEngine.total(ReplayEngine.phone(first.spans)) == 600 && ReplayEngine.total(ReplayEngine.phone(second.spans)) == 1_500)
        #expect(value(week(ws), "observed") == 2_100)
        #expect(ws.intents.count == 1 && ws.intents[0].elapsedSeconds == 2_100)
    }

    @Test("Days are 23 and 25 hours long when the clocks change") func daylightSaving() {
        let ws = attentionWorkspace()
        let spring = ReplayEngine.day(LocalDay(year: 2026, month: 3, day: 8), ws, zone: newYork, now: now.wall)
        let autumn = ReplayEngine.day(LocalDay(year: 2026, month: 11, day: 1), ws, zone: newYork, now: now.wall)
        #expect(spring.length == 23 * 3600 && autumn.length == 25 * 3600)
        #expect(spring.fraction(spring.end) == 1)
        // 1:30 to 3:30 on the short day is one real hour.
        var short = attentionWorkspace(); let day = LocalDay(year: 2026, month: 3, day: 8)
        short.add(plan(moment(1, 30, day: day), minutes: 60, end: moment(3, 30, day: day)))
        #expect(value(week(short, day), "observed") == 3_600)
    }

    @Test("Totals pass 24 hours without wrapping") func longTotals() {
        #expect(Phrase.clockLength(30 * 3600 + 17 * 60 + 43) == "30:17:43")
        #expect(Phrase.clockLength(8_263) == "02:17:43" && Phrase.clockLength(-18.4) == "−00:00:18" && Phrase.clockLength(-0.2) == "00:00:00")
        #expect(Phrase.signedLength(1_122) == "+00:18:42")
        var ws = attentionWorkspace()
        for index in 0..<10 { ws.add(plan(moment(9, 0, day: fixtureDay - 2 + index % 7).addingTimeInterval(Double(index / 7) * 14_400), minutes: 180, end: moment(12, 0, day: fixtureDay - 2 + index % 7).addingTimeInterval(Double(index / 7) * 14_400))) }
        #expect(week(ws).metrics.first { $0.id == "observed" }?.text == "≈ 30:00:00")
    }

    @Test("Missing partners stay missing") func absentEndpoints() {
        var ws = attentionWorkspace(); let app = UUID()
        ws.signal(.appOpened, moment(9, 0), app); ws.signal(.appOpened, moment(10, 0), app); ws.signal(.appClosed, moment(10, 5), app); ws.signal(.appClosed, moment(11, 0), app)
        ws.signal(.appOpened, moment(12, 0), app); ws.signal(.appClosed, moment(18, 0), app)
        let list = SignalEngine.stretches(ws.events)
        #expect(list.map(\.end) == [nil, moment(10, 5), nil])
        #expect(value(week(ws), "observed") == 300)
    }

    @Test("Nothing recorded is shown as nothing, not as zero") func empty() {
        let report = week(attentionWorkspace())
        #expect(value(report, "observed") == nil && value(report, "noExtension") == nil && value(report, "median") == nil && value(report, "helpful") == nil)
        #expect(report.headline == "Nothing recorded this week")
        #expect(report.metrics.allSatisfy { ($0.value ?? 0).isFinite })
        #expect(Set(report.metrics.map(\.id)).count == report.metrics.count)
        #expect(report.metrics.allSatisfy { !$0.definition.isEmpty && !$0.source.isEmpty && !$0.baseName.isEmpty })
    }

    @Test("Medians and percentiles come from known ends only") func distribution() {
        var ws = attentionWorkspace()
        for (index, minutes) in [2, 4, 6, 8, 30].enumerated() { ws.add(plan(moment(9 + index, 0), minutes: 5, end: moment(9 + index, minutes))) }
        ws.add(plan(moment(20, 0)))
        let report = week(ws)
        #expect(value(report, "median") == 360 && value(report, "p90") == 1_800 && value(report, "longest") == 1_800)
        #expect(value(report, "typicalOver") == 60 && value(report, "early") == 2 && value(report, "overOriginal") == 2)
        #expect(report.metrics.first { $0.id == "median" }?.excluded.count == 1)
        #expect(report.headline == "5 of 5 plans finished without extra time")
    }

    @Test("A half-finished week only meets the same half of the last one") func partialWeek() {
        var ws = attentionWorkspace()
        let monday = fixtureDay - 2
        for shift in [0, -7] { ws.add(plan(moment(9, 0, day: monday + shift), end: moment(9, 5, day: monday + shift))) }
        // Later in last week than "now" is in this one.
        ws.add(plan(moment(20, 0, day: fixtureDay - 7), end: moment(20, 30, day: fixtureDay - 7)))
        let live = week(ws, now: reading(moment(12, 0)))
        #expect(live.isPartial && live.metrics.first { $0.id == "plans" }?.previous == 1)
        let closed = week(ws)
        #expect(!closed.isPartial && closed.metrics.first { $0.id == "plans" }?.previous == 2)
        #expect(closed.metrics.first { $0.id == "plans" }?.baseline == nil)
    }

    @Test("Filters narrow every number the same way") func filters() {
        var ws = attentionWorkspace()
        ws.add(plan(moment(9, 0), end: moment(9, 5), purpose: PurposeOption.reply))
        ws.add(plan(moment(10, 0), end: moment(10, 30), purpose: PurposeOption.watch))
        ws.routines = [RoutineBlock(createdAt: moment(8, 0), modifiedAt: moment(8, 0), title: "School", kind: .school, weekdays: Weekday.weekdays, startMinute: 480, endMinute: 900, firstDay: fixtureDay - 30)]
        #expect(value(week(ws, filter: ReplayFilter(purposeID: PurposeOption.watch)), "observed") == 1_800)
        #expect(value(week(ws, filter: ReplayFilter(schoolDays: true)), "plans") == 2)
        #expect(value(week(ws, filter: ReplayFilter(schoolDays: false)), "plans") == 0)
    }

    @Test("Coming back soon is counted from gaps") func returns() {
        var ws = attentionWorkspace()
        for start in [moment(9, 0), moment(9, 6), moment(9, 15), moment(9, 34)] { ws.add(plan(start, end: start.addingTimeInterval(300))) }
        let report = week(ws)
        #expect(value(report, "return2") == 1 && value(report, "return5") == 2 && value(report, "return15") == 3)
    }

    @Test("Report, ledger and export agree") func oneTruth() {
        var ws = attentionWorkspace()
        for hour in 9..<14 { ws.add(plan(moment(hour, 0), end: moment(hour, 7, 13))) }
        let range = ReportEngine.week(containing: fixtureDay, ws), rows = Ledger.rows(ws, range: range)
        let csv = AssignmentCSV.parse(AttentionCSV.make(rows, options: ExportOptions()))
        let ends = csv.dropFirst().filter { $0[3] == EventKind.planDone.rawValue }.compactMap { Double($0[5]) }.reduce(0, +)
        let total: Double = 2_165, ledger: Double = rows.filter { $0.kind == .planDone }.compactMap(\.value).reduce(0, +)
        #expect(value(week(ws), "observed") == total)
        #expect(ends == total)
        #expect(ledger == total)
        // Removing a record changes all three.
        let gone = ws.intents[0].id
        ws.intents.removeAll { $0.id == gone }; ws.events.removeAll { $0.planID == gone }
        #expect(value(week(ws), "observed") == total - 433)
    }

    @Test("Exports defuse formulas and leave school names out") func exports() {
        #expect(AttentionCSV.escape("=HYPERLINK(\"x\")") == "\"'=HYPERLINK(\"\"x\"\")\"")
        for (raw, safe) in [("+cmd", "'+cmd"), ("@sum", "'@sum"), ("-300", "-300"), ("a,b", "\"a,b\"")] { #expect(AttentionCSV.escape(raw) == safe) }
        var (ws, task) = labReport()
        ws.events.append(TimelineEvent(.turnedIn, at: moment(21, 53, 37), recordedAt: moment(22, 0), zone: newYork, source: .classroom, scope: .school, taskID: task.id))
        let rows = Ledger.rows(ws, range: nil)
        let plain = AttentionCSV.make(rows, options: ExportOptions()), full = AttentionCSV.make(rows, options: ExportOptions(includesSchoolNames: true, includesAppNames: true))
        #expect(!plain.contains("Lab write-up") && !plain.contains("Video app") && !plain.contains(task.id.uuidString))
        #expect(full.contains("Lab write-up") && full.contains("Video app"))
        #expect(plain.contains("21:53:37") && plain.contains("America/New_York") && plain.contains("estimated"))
    }

    @Test("The PDF keeps the same things out, and says when records were removed") func paper() throws {
        var (ws, task) = labReport()
        ws.events.append(TimelineEvent(.turnedIn, at: moment(21, 53, 37), recordedAt: moment(22, 0), zone: newYork, source: .classroom, scope: .school, taskID: task.id))
        let rows = Ledger.rows(ws, range: nil), report = week(ws)
        func words(_ data: Data) throws -> String { try #require(PDFDocument(data: data)?.string).replacingOccurrences(of: "\n", with: " ") }
        let whole = try words(ReportPDF.make(report, rows: rows, options: ExportOptions()))
        #expect(!whole.contains("Lab write-up") && !whole.contains("Video app") && whole.contains("9:53:37") && !whole.contains("left out before sharing"))
        let cut = try words(ReportPDF.make(report, rows: rows.filter { $0.kind != .turnedIn }, leftOut: 1, options: ExportOptions(includesSchoolNames: true)))
        #expect(!cut.contains("9:53:37") && cut.contains("left out before sharing: 1"))
    }

    @Test("A quiet stretch is only quiet on a confirmed day") func coverage() {
        var ws = attentionWorkspace()
        ws.add(plan(moment(9, 0), end: moment(9, 5)))
        #expect(ReplayEngine.day(fixtureDay, ws, zone: newYork, now: now.wall).coverage == .partial)
        #expect(ReplayEngine.day(fixtureDay + 1, ws, zone: newYork, now: now.wall).coverage == .nothing)
        ws.confirm(fixtureDay)
        #expect(ReplayEngine.day(fixtureDay, ws, zone: newYork, now: now.wall).coverage == .confirmed)
    }

    @Test("Scrubbing can stop only at real moments") func stops() {
        let (ws, _) = labReport()
        let day = ReplayEngine.day(fixtureDay, ws, zone: newYork, now: now.wall)
        #expect(day.stops == day.stops.sorted() && day.stops.contains(moment(17, 18, 42)) && day.stops.contains(moment(21, 53, 37)))
    }
}

@Suite("Homework and the time around it") struct SlipTests {
    let now = reading(moment(23, 0))

    @Test("5:00:00 planned, 5:18:42 started, 9:53:37 turned in") func theExample() {
        let (ws, task) = labReport(), story = SlipEngine.story(task, ws, zone: newYork, now: now)
        #expect(story.slip == 1_122 && Phrase.signedLength(story.slip ?? 0) == "+00:18:42")
        #expect(story.before == .seconds(360) && story.during == .seconds(360))
        #expect(story.currentMargin == .seconds(383) && Phrase.clockLength(383) == "00:06:23")
        #expect(story.worked == 2_478 && story.asksAboutElsewhere && story.coverage == .partial)
    }

    @Test("Seeing nothing isn't the same as nothing happening") func unknownExposure() {
        var (ws, task) = labReport()
        ws.events.removeAll { $0.kind.family == .signal }
        #expect(SlipEngine.story(task, ws, zone: newYork, now: now).before == .unknown)
        ws.confirm(fixtureDay)
        #expect(SlipEngine.story(task, ws, zone: newYork, now: now).before == .seconds(0))
        // School use is never counted against homework.
        ws.add(plan(moment(16, 40), minutes: 15, end: moment(16, 55), purpose: PurposeOption.school))
        #expect(SlipEngine.story(task, ws, zone: newYork, now: now).before == .seconds(0))
        task.startedElsewhere = true; task.elsewhereStart = moment(16, 50)
        ws.tasks = [task]
        #expect(SlipEngine.story(task, ws, zone: newYork, now: now).slip == -600)
    }

    @Test("Taken back, returned and turned in again stay separate") func submissions() {
        var (_, task) = labReport()
        func change(_ kind: SubmissionChange.Kind, _ at: Date) -> SubmissionChange { SubmissionChange(kind: kind, at: at, source: .classroom) }
        task.changes.append(change(.reclaimed, moment(21, 55)))
        #expect(task.currentSubmission == nil && task.wasTakenBack && SchoolEngine.state(task, now: now.wall, today: fixtureDay) == .takenBack)
        task.changes.append(change(.turnedIn, moment(22, 10)))
        #expect(task.firstTurnIn?.at == moment(21, 53, 37) && task.currentSubmission?.at == moment(22, 10))
        #expect(SlipEngine.margin(task, task.firstTurnIn) == .seconds(383) && SlipEngine.margin(task, task.currentSubmission) == .seconds(-600))
        #expect(SchoolEngine.state(task, now: now.wall, today: fixtureDay) == .submittedLate)
        task.changes.append(change(.returned, moment(9, 0, day: fixtureDay + 2)))
        #expect(task.currentSubmission?.at == moment(22, 10) && task.isReturned)
    }

    @Test("A moved deadline is judged as it stood then") func movedDeadline() {
        var (_, task) = labReport()
        let later = DueMoment(day: fixtureDay + 1, minute: 22 * 60, timeZoneID: newYork.identifier)
        task.dueHistory.append(DueRevision(observedAt: moment(8, 0, day: fixtureDay + 1), due: later, source: .classroom)); task.due = later
        #expect(task.dueMoved && SlipEngine.margin(task, task.currentSubmission) == .seconds(383))
    }

    @Test("A date with no time is compared by day") func dateOnly() {
        let turned = SubmissionChange(kind: .turnedIn, at: moment(23, 59), source: .person)
        #expect(SchoolEngine.margin(turned, due: DueMoment(day: fixtureDay, minute: nil, timeZoneID: newYork.identifier)) == .days(0))
        #expect(SchoolEngine.margin(turned, due: DueMoment(day: fixtureDay, minute: 1_320, timeZoneID: nil)) == .unknown)
        #expect(SchoolEngine.margin(SubmissionChange(kind: .turnedIn, at: nil, source: .classroom), due: DueMoment(day: fixtureDay, minute: 0, timeZoneID: newYork.identifier)) == .unknown)
        let exact = SubmissionChange(kind: .turnedIn, at: moment(22, 0), source: .person)
        #expect(SchoolEngine.margin(exact, due: DueMoment(day: fixtureDay, minute: 1_320, timeZoneID: newYork.identifier)) == .seconds(0) && SchoolEngine.isLate(.seconds(0)) == false)
    }

    @Test("Syncing twice changes nothing and keeps what you wrote") func merging() {
        var incoming = SchoolTask(title: "Essay", course: "English", due: DueMoment(day: fixtureDay, minute: 1_320, timeZoneID: newYork.identifier), now: moment(8, 0))
        incoming.source = .classroom; incoming.external = ExternalWork(courseID: "1", workID: "2")
        incoming.changes = [SubmissionChange(kind: .turnedIn, at: moment(20, 0), source: .classroom)]
        var stored = SchoolEngine.merge(incoming, into: nil, seenAt: moment(9, 0))
        stored.plannedStart = moment(17, 0); stored.reasons = [.family]; stored.course = "My class"
        var again = incoming; again.id = UUID(); again.changes[0].id = UUID()
        let merged = SchoolEngine.merge(again, into: stored, seenAt: moment(10, 0))
        #expect(merged == stored)
        again.due = DueMoment(day: fixtureDay + 1, minute: nil, timeZoneID: nil)
        let moved = SchoolEngine.merge(again, into: stored, seenAt: moment(11, 0))
        #expect(moved.dueHistory.count == 2 && moved.plannedStart == moment(17, 0) && moved.reasons == [.family] && moved.course == "My class")
    }

    @Test("Paused work isn't counted, and an early start stays negative") func work() {
        var block = WorkBlock(taskID: UUID(), start: reading(moment(16, 50)), zone: newYork)
        block = SchoolEngine.pause(block, at: reading(moment(17, 0)))
        block = SchoolEngine.resume(block, at: reading(moment(17, 30)))
        block = SchoolEngine.close(block, at: reading(moment(17, 45)))
        #expect(SchoolEngine.worked([block], now: now) == 1_500 && !block.isOpen)
        var task = SchoolTask(title: "Problem set", now: moment(8, 0)); task.id = block.taskID; task.plannedStart = moment(17, 0)
        #expect(SchoolEngine.startSlip(task, blocks: [block]) == -600)
    }

    /// `pairs` matched days: 15 estimated minutes and a late start against none and a prompt one.
    func matched(_ pairs: Int, opposite: Int = 0) -> Workspace {
        var ws = attentionWorkspace(); let app = UUID()
        for index in 0..<pairs {
            for (offset, busy) in [(0, true), (1, false)] {
                let day = fixtureDay - 60 + (index / 2) * 7 + (index % 2) * 2 + offset
                var task = SchoolTask(title: "Reading \(index)\(busy)", course: "History", due: DueMoment(day: day + 3, minute: 480, timeZoneID: newYork.identifier), now: moment(8, 0, day: day))
                task.plannedStart = moment(17, 0, day: day); task.effortMinutes = 30
                ws.tasks.append(task); ws.confirm(day)
                if busy { ws.signal(.appOpened, moment(16, 40, day: day), app); ws.signal(.appClosed, moment(16, 55, day: day), app) }
                let late = busy ? (index < opposite ? 1 : 20) : 5
                ws.work(task.id, from: moment(17, late, day: day), to: moment(17, 45, day: day))
            }
        }
        return ws
    }

    @Test("No headline before six matched pairs over three weeks") func evidence() {
        let few = SlipEngine.compare(matched(5), zone: newYork, now: now)
        #expect(few.pairs.count == 5 && !few.isReady && !few.pointsOneWay)
        let enough = SlipEngine.compare(matched(6), zone: newYork, now: now)
        #expect(enough.pairs.count == 6 && enough.weeks >= 3 && enough.isReady && enough.pointsOneWay)
        #expect(enough.medianDifference == 900 && enough.medianExposed == 1_200 && enough.medianClear == 300)
        #expect(Set(enough.pairs.map(\.clear.day)).count == 6)
    }

    @Test("Days that point the other way are kept and can stop a headline") func opposites() {
        let mixed = SlipEngine.compare(matched(6, opposite: 3), zone: newYork, now: now)
        #expect(mixed.isReady && mixed.opposites.count == 3 && !mixed.pointsOneWay)
    }

    @Test("Unconfirmed days and unlike days aren't compared") func matching() {
        var ws = matched(6)
        ws.events.removeAll { $0.kind == .coverageConfirmed }
        let open = SlipEngine.compare(ws, zone: newYork, now: now)
        #expect(open.pairs.isEmpty && open.daysWithoutCoverage == 12)
        var uneven = matched(6)
        for index in uneven.tasks.indices where uneven.tasks[index].title.hasSuffix("false") { uneven.tasks[index].effortMinutes = 120 }
        let apart = SlipEngine.compare(uneven, zone: newYork, now: now)
        #expect(apart.pairs.isEmpty && apart.unmatched.count == 12)
    }
}

@Suite("Assignments from a file") struct AssignmentCSVTests {
    func read(_ text: String, existing: [SchoolTask] = []) -> AssignmentCSV.Preview { AssignmentCSV.read(Data(text.utf8), existing: existing, now: moment(8, 0), zone: newYork) }

    @Test("The template reads back") func template() {
        let result = read(AssignmentCSV.template)
        #expect(result.problems.isEmpty && result.tasks.count == 2)
        #expect(result.tasks[0].due?.instant != nil && result.tasks[0].plannedStart != nil && result.tasks[0].effortMinutes == 45)
        #expect(result.tasks[1].due?.minute == nil && result.tasks[1].due?.instant == nil)
    }

    @Test("Mistakes are pointed out by line and skipped") func problems() {
        let text = "title,due_date,due_time,time_zone\n\"Essay, part \"\"one\"\"\",2026-03-06,22:00,America/New_York\n,2026-03-06,,\nBad date,2026-02-30,,\nBad zone,2026-03-06,10:00,Mars/Base\n"
        let result = read(text)
        #expect(result.tasks.map(\.title) == ["Essay, part \"one\""] && result.problems.map(\.line) == [3, 4, 5])
        #expect(read(text, existing: result.tasks).duplicates == 1 && read(text, existing: result.tasks).tasks.isEmpty)
        #expect(read("name\nEssay").tasks.isEmpty && !read("name\nEssay").problems.isEmpty && !read("").problems.isEmpty)
    }
}
