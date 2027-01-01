import Foundation
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

/// Fictional times on Wednesday 4 March 2026 in New York, unless a day is given.
func moment(_ hour: Int, _ minute: Int, _ second: Int = 0, day: LocalDay = fixtureDay, zone: TimeZone = newYork) -> Date {
    day.date(minuteOfDay: hour * 60 + minute, in: zone).addingTimeInterval(Double(second))
}

func reading(_ date: Date) -> ClockReading { ClockReading(wall: date, monotonic: date.timeIntervalSinceReferenceDate) }

func cue(_ kind: CueKind = .bell, part: DayPart = .afternoon, band: DurationBand = .short, generation: Int = 0, reason: CueReason = .yourChoice) -> CueDecision {
    CueDecision(kind: kind, baseline: .bell, reason: reason, policy: CueLearner.policy, eligible: [kind], probability: 1,
                context: CueContext(purposeID: PurposeOption.reply, duration: band, dayPart: part, isWeekend: false, extends: .rarely), generation: generation)
}

/// A plan that ran from `start` to `end`, or one with no known end.
func plan(_ start: Date, minutes: Int = 5, end: Date? = nil, ending: IntentEnding = .done, purpose: String = PurposeOption.reply, alias: UUID? = nil, zone: TimeZone = newYork,
          cue decision: CueDecision = cue()) -> (IntentPlan, [TimelineEvent]) {
    let begun = IntentEngine.start(purposeID: purpose, seconds: minutes * 60, aliasID: alias, entry: .shortcut, cue: decision, at: reading(start), zone: zone)
    let next = end.map { IntentEngine.finish(begun.plan, as: ending, at: reading($0), zone: zone, source: .reminder) } ?? IntentEngine.settle(begun.plan, at: reading(start.addingTimeInterval(86_400)), zone: zone)
    return (next?.plan ?? begun.plan, begun.events + (next?.events ?? []))
}

extension Workspace {
    mutating func add(_ made: (IntentPlan, [TimelineEvent])) { intents.append(made.0); events += made.1 }
    mutating func signal(_ kind: EventKind, _ at: Date, _ alias: UUID, zone: TimeZone = newYork) {
        events.append(TimelineEvent(kind, at: at, recordedAt: at, zone: zone, source: .automation, scope: .automation, uncertainty: SignalEngine.edgeUncertainty, aliasID: alias))
    }
    mutating func confirm(_ day: LocalDay, zone: TimeZone = newYork) {
        let noon = day.date(minuteOfDay: 720, in: zone)
        events.append(TimelineEvent(.coverageConfirmed, at: noon, recordedAt: noon, zone: zone, source: .person, scope: .intent, precision: .day))
    }
    mutating func work(_ task: UUID, from start: Date, to end: Date?) {
        var block = WorkBlock(taskID: task, start: reading(start), zone: newYork)
        if let end { block = SchoolEngine.close(block, at: reading(end)) }
        workBlocks.append(block)
    }
}

func attentionWorkspace() -> Workspace { Workspace(now: moment(8, 0)) }

/// Planned 5:00:00 PM, started 5:18:42, phone 4:54–5:06, turned in 9:53:37 PM for 10:00:00 PM.
func labReport() -> (Workspace, SchoolTask) {
    var ws = attentionWorkspace()
    var task = SchoolTask(title: "Lab write-up", course: "Biology", due: DueMoment(day: fixtureDay, minute: 22 * 60, timeZoneID: newYork.identifier), now: moment(8, 0))
    task.plannedStart = moment(17, 0)
    task.effortMinutes = 45
    task.changes = [SubmissionChange(kind: .turnedIn, at: moment(21, 53, 37), source: .classroom)]
    ws.tasks = [task]
    ws.work(task.id, from: moment(17, 18, 42), to: moment(18, 0))
    let app = AppAlias(name: "Video app", now: moment(8, 0))
    ws.aliases = [app]
    ws.signal(.appOpened, moment(16, 54), app.id)
    ws.signal(.appClosed, moment(17, 6), app.id)
    return (ws, task)
}
