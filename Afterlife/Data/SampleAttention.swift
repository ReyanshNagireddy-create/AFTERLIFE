import Foundation

/// Fictional phone plans, schoolwork and reminder ratings for the same made-up month.
/// Everything goes through the real engines, so the sample can't show something the app wouldn't record.
extension SampleData {
    static func addAttention(to ws: inout Workspace, today: LocalDay, now: Date, zone: TimeZone, days: Int) {
        var random = SeededGenerator(seed: 4_117)
        var builder = AttentionBuilder(ws: ws, zone: zone, now: now, random: random)
        let first = today - min(days, 34), created = first.date(minuteOfDay: 480, in: zone)
        builder.settings(created: created, first: first)
        for offset in stride(from: today - first, through: 0, by: -1) { builder.day(today - offset, isToday: offset == 0) }
        builder.upcoming(today)
        ws = builder.ws
        random = builder.random
    }
}

private struct AttentionBuilder {
    var ws: Workspace
    var zone: TimeZone
    var now: Date
    var random: SeededGenerator
    var video = UUID()
    var chat = UUID()
    var evenings = 0

    // What each school evening looks like: minutes of other phone time just before the plan, then how late the start was.
    // Four of these go against the pattern on purpose.
    private static let script: [(before: Double, late: Double)] = [
        (18, 19), (0, 4), (21, 26), (1, 2), (0, 16), (14, 12), (0, 6), (24, 31), (1.5, 1), (12, 3), (0, 3), (19, 17), (5, 8), (0, 9), (16, 22), (1, 5), (22, 2), (0, 7)]
    private static let work: [(title: String, course: String, minutes: Int)] = [
        (String(localized: "Cell lab write-up"), String(localized: "Biology"), 40), (String(localized: "Read chapters 4 and 5"), String(localized: "English"), 30),
        (String(localized: "Problem set 9"), String(localized: "Algebra"), 35), (String(localized: "Source notes"), String(localized: "History"), 30),
        (String(localized: "Osmosis questions"), String(localized: "Biology"), 25), (String(localized: "Essay outline"), String(localized: "English"), 40),
        (String(localized: "Problem set 10"), String(localized: "Algebra"), 35), (String(localized: "Map and timeline"), String(localized: "History"), 40),
        (String(localized: "Vocabulary review"), String(localized: "Biology"), 25)]

    private mutating func unit() -> Double { Double.random(in: 0..<1, using: &random) }
    private func at(_ day: LocalDay, _ minute: Double) -> Date { day.date(minuteOfDay: Int(minute), in: zone).addingTimeInterval((minute - minute.rounded(.down)) * 60) }
    private func reading(_ date: Date) -> ClockReading { ClockReading(wall: date, monotonic: date.timeIntervalSinceReferenceDate) }

    mutating func settings(created: Date, first: LocalDay) {
        var app = AppAlias(name: String(localized: "Video app"), now: created), talk = AppAlias(name: String(localized: "Messages"), now: created)
        app.sendsSignals = true
        talk.sendsSignals = true
        video = app.id
        chat = talk.id
        ws.aliases = [app, talk]
        var settings = AttentionSettings()
        settings.favorite = FavoritePairing(purposeID: PurposeOption.reply, minutes: 5, aliasID: chat)
        settings.lastPurposeID = PurposeOption.reply
        settings.lastMinutes = 5
        settings.learns = true
        settings.explores = true
        settings.automationOn = true
        settings.schoolOn = true
        ws.profile.attention = settings
        ws.routines = [
            RoutineBlock(createdAt: created, modifiedAt: created, title: String(localized: "School"), kind: .school, weekdays: Weekday.weekdays, startMinute: 8 * 60 + 5, endMinute: 15 * 60 + 10, firstDay: first),
            RoutineBlock(createdAt: created, modifiedAt: created, title: String(localized: "Practice"), kind: .practice, weekdays: [.tuesday, .thursday], startMinute: 15 * 60 + 45, endMinute: 17 * 60 + 10, firstDay: first)]
    }

    // MARK: One day

    mutating func day(_ day: LocalDay, isToday: Bool) {
        let isWeekday = Weekday.weekdays.contains(day.weekday)
        plan(day, 7 * 60 + 24 + unit() * 12, purpose: PurposeOption.reply, minutes: 5, uses: 3 + unit() * 2.4, app: chat, cue: .silentBanner, likes: 0.9)
        if isWeekday, day.weekday != .friday { schoolEvening(day) } else {
            plan(day, 14 * 60 + unit() * 90, purpose: PurposeOption.watch, minutes: 20, uses: 17 + unit() * 12, app: video, cue: .bell, likes: 0.75)
        }
        // The late plan is the one that tends to run over.
        plan(day, 21 * 60 + 12 + unit() * 25, purpose: PurposeOption.watch, minutes: 10, uses: 8 + unit() * 16, app: video, cue: unit() < 0.55 ? .bell : .silentBanner, likes: 0.4)
        if unit() < 0.88, !isToday { confirm(day) }
    }

    private mutating func schoolEvening(_ day: LocalDay) {
        let step = Self.script[evenings % Self.script.count], job = Self.work[evenings % Self.work.count], due = day + (evenings % 3 == 1 ? 2 : evenings % 3 == 0 ? 0 : 1)
        evenings += 1
        let planned: Double = day.weekday == .tuesday || day.weekday == .thursday ? 18 * 60 + 15 : 17 * 60 + 30
        plan(day, 15 * 60 + 22 + unit() * 8, purpose: PurposeOption.find, minutes: 5, uses: 4 + unit() * 3, app: nil, cue: .bell, likes: 0.66)
        if step.before > 0 { signal(day, from: planned - step.before - 1, minutes: step.before) }
        guard at(day, planned) < now else { return }
        var task = SchoolTask(title: job.title, course: job.course, due: DueMoment(day: due, minute: 21 * 60 + 30, timeZoneID: zone.identifier), now: at(day - 1, 16 * 60))
        task.assignedDay = day - 1
        task.effortMinutes = job.minutes
        task.plannedStart = at(day, planned)
        task.plannedZoneID = zone.identifier
        let started = planned + step.late + unit() * 0.8, ended = started + Double(job.minutes) * (0.8 + unit() * 0.5)
        if at(day, started) < now {
            var block = WorkBlock(taskID: task.id, start: reading(at(day, started)), zone: zone)
            if at(day, ended) < now {
                block = SchoolEngine.close(block, at: reading(at(day, ended)))
                // Most work goes in soon after. Now and then it's after the deadline.
                let handed = due == day && evenings % 9 == 0 ? 21 * 60 + 41.6 : ended + 6 + unit() * 20
                if at(day, handed) < now { task.changes = [SubmissionChange(kind: .turnedIn, at: at(day, handed), source: .person)] }
            }
            ws.workBlocks.append(block)
        }
        ws.tasks.append(task)
    }

    private mutating func plan(_ day: LocalDay, _ start: Double, purpose: String, minutes: Int, uses: Double, app: UUID?, cue kind: CueKind, likes: Double) {
        let from = at(day, start)
        guard at(day, start + uses + 1) < now else { return }
        let part = DayPart(from, in: zone), others = AttentionSettings().approvedCues
        let context = CueContext(purposeID: purpose, duration: DurationBand(minutes: minutes), dayPart: part, isWeekend: !Weekday.weekdays.contains(day.weekday), extends: .sometimes)
        let decision = CueDecision(kind: kind, baseline: .bell, reason: kind == .bell ? .yourChoice : .learned, policy: CueLearner.policy, eligible: CueKind.rotating.filter(others.contains), probability: 0.5, context: context, generation: 0)
        var step = IntentEngine.start(purposeID: purpose, seconds: minutes * 60, aliasID: app, entry: app == chat ? .favorite : .shortcut, cue: decision, at: reading(from), zone: zone)
        var plan = step.plan, events = step.events
        func take(_ next: IntentEngine.Step?) { if let next { plan = next.plan; events += next.events } }
        let isForgotten = unit() < 0.10
        if uses > Double(minutes) + 2, !isForgotten { take(IntentEngine.extend(plan, at: reading(at(day, start + Double(minutes) + 0.3)), zone: zone, source: .reminder)) }
        plan.reminder.requestedAt = from
        plan.reminder.intendedFire = plan.deadline
        if isForgotten { take(IntentEngine.settle(plan, at: reading(from.addingTimeInterval(20 * 3600)), zone: zone)) } else {
            take(IntentEngine.finish(plan, as: unit() < 0.7 ? .done : .ended, at: reading(at(day, start + uses)), zone: zone, source: .reminder))
            if unit() < 0.86 {
                let helped = unit() < (kind == .silentBanner && part == .evening ? 0.85 : likes), rated = at(day, start + uses + 0.2)
                plan.helpful = helped
                plan.ratedAt = rated
                events.append(IntentEngine.event(.cueRated, plan, at: rated, zone: zone, source: .person, scope: .learning, value: helped ? 1 : 0))
            }
        }
        if let app {
            events.append(TimelineEvent(.appOpened, at: at(day, start + 0.2), recordedAt: at(day, start + 0.2), zone: zone, source: .automation, scope: .automation, uncertainty: SignalEngine.edgeUncertainty, aliasID: app))
            events.append(TimelineEvent(.appClosed, at: at(day, start + uses + 0.4), recordedAt: at(day, start + uses + 0.4), zone: zone, source: .automation, scope: .automation, uncertainty: SignalEngine.edgeUncertainty, aliasID: app))
        }
        step.plan = plan
        ws.intents.append(plan)
        ws.events += events
    }

    /// An app opened and closed with no plan around it.
    private mutating func signal(_ day: LocalDay, from start: Double, minutes: Double) {
        guard at(day, start + minutes) < now else { return }
        for (kind, minute) in [(EventKind.appOpened, start), (.appClosed, start + minutes)] {
            ws.events.append(TimelineEvent(kind, at: at(day, minute), recordedAt: at(day, minute), zone: zone, source: .automation, scope: .automation, uncertainty: SignalEngine.edgeUncertainty, aliasID: video))
        }
    }

    private mutating func confirm(_ day: LocalDay) {
        let noon = day.date(minuteOfDay: 720, in: zone)
        ws.events.append(TimelineEvent(.coverageConfirmed, at: noon, recordedAt: noon, zone: zone, source: .person, scope: .intent, precision: .day))
    }

    /// Two things still to do, one of them with a date and no time.
    mutating func upcoming(_ today: LocalDay) {
        let entered = today.date(minuteOfDay: 450, in: zone)
        var essay = SchoolTask(title: String(localized: "Essay first draft"), course: String(localized: "English"), due: DueMoment(day: today + 2, minute: 21 * 60 + 30, timeZoneID: zone.identifier), now: entered)
        essay.effortMinutes = 45
        essay.plannedStart = (today + 1).date(minuteOfDay: 17 * 60 + 30, in: zone)
        essay.plannedZoneID = zone.identifier
        var poster = SchoolTask(title: String(localized: "Ecosystem poster"), course: String(localized: "Biology"), due: DueMoment(day: today + 5, minute: nil, timeZoneID: nil), now: entered)
        poster.effortMinutes = 60
        ws.tasks += [essay, poster]
    }
}
