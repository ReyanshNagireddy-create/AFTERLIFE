import Foundation

enum ReportSection: String, CaseIterable, Sendable, Identifiable {
    case coverage, intent, timing, drift, school, routine, mirror
    var id: String { rawValue }
}

/// One number and everything needed to question it.
struct ReportMetric: Identifiable, Equatable, Sendable {
    enum Format: Sendable { case duration, count, percent, clock }
    enum Record: Hashable, Sendable { case plan(UUID), task(UUID), event(UUID) }

    var id: String
    var section: ReportSection
    var title: String
    var format: Format
    /// `nil` means there wasn't enough to work it out. Never shown as zero.
    var value: Double?
    var definition: String
    var source: String
    /// How many records the number is based on.
    var base: Int
    var baseName: String
    var excluded: [String] = []
    var records: [Record] = []
    var previous: Double?
    var baseline: Double?
    var isEstimate = false

    var change: Double? { value.flatMap { now in previous.map { now - $0 } } }
}

struct ReportBreakdown: Identifiable, Equatable, Sendable {
    struct Row: Identifiable, Equatable, Sendable { var id: String; var title: String; var count: Int; var seconds: Double? }
    var id: String
    var section: ReportSection
    var title: String
    var rows: [Row]
}

struct AttentionReport: Equatable, Sendable {
    var range: DayRange
    var zone: TimeZone
    /// Set while the week is still going. Earlier weeks are then cut at the same point.
    var isPartial: Bool
    var headline: String
    var detail: String
    var metrics: [ReportMetric]
    var breakdowns: [ReportBreakdown]
    /// Observed seconds by weekday (0 is the first day of the week) and hour.
    var heat: [[Double]]
    func metrics(_ section: ReportSection) -> [ReportMetric] { metrics.filter { $0.section == section } }
}

/// The records inside one stretch of time, gathered once and shared by every number.
struct ReportFacts {
    var plans: [IntentPlan]
    var spans: [ReplaySpan]
    var events: [TimelineEvent]
    var dueTasks: [SchoolTask]
    var turnedIn: [(task: SchoolTask, change: SubmissionChange)]
    var days: [LocalDay]
    var window: Range<Date>
    var workspace: Workspace
    var zone: TimeZone
    var now: ClockReading

    init(_ ws: Workspace, window: Range<Date>, zone: TimeZone, now: ClockReading, filter: ReplayFilter) {
        self.window = window
        workspace = ws
        self.zone = zone
        self.now = now
        func allowed(_ date: Date) -> Bool { window.contains(date) && filter.allows(LocalDay(date, in: zone), ws) }
        plans = ws.intents.filter { allowed($0.startedAt) && filter.allows($0) }
        spans = ReplayEngine.allSpans(ws, zone: zone, now: now.wall, around: window, filter: filter)
            .filter { $0.end > window.lowerBound && $0.start < window.upperBound && filter.allows(LocalDay($0.start, in: zone), ws) }
        events = ws.events.filter { allowed($0.occurredAt) }
        dueTasks = ws.tasks.filter { task in
            guard filter.allows(task), let due = task.due else { return false }
            return allowed(due.instant ?? due.day.date(minuteOfDay: 720, in: zone))
        }
        turnedIn = ws.tasks.filter(filter.allows).flatMap { task in task.turnIns.compactMap { change in change.at.map(allowed) == true ? (task, change) : nil } }
        var list: [LocalDay] = [], day = LocalDay(window.lowerBound, in: zone)
        while day.start(in: zone) < window.upperBound { if filter.allows(day, ws) { list.append(day) }; day = day + 1 }
        days = list
    }

    var phone: [(start: Date, end: Date)] { ReplayEngine.clip(ReplayEngine.phone(spans), to: window) }
    var ended: [IntentPlan] { plans.filter(\.hasEndpoint) }
    var lengths: [Double] { ended.compactMap(\.elapsedSeconds) }
    var recordedDays: Set<LocalDay> {
        Set(plans.map(\.day)).union(events.filter { [.signal, .work, .submission].contains($0.kind.family) }.map(\.day))
    }
    func inside(_ minutes: ClosedRange<Int>) -> Double {
        days.reduce(0) { sum, day in
            let start = day.date(minuteOfDay: minutes.lowerBound, in: zone), end = (day + minutes.upperBound / 1440).date(minuteOfDay: minutes.upperBound % 1440, in: zone)
            return end > start ? sum + ReplayEngine.total(ReplayEngine.clip(phone, to: start..<end)) : sum
        }
    }

    /// Gaps between one stretch of phone use ending and the next one beginning.
    var returns: [Double] {
        let stretches = spans.filter { $0.lane == .phone && ($0.evidence == .recorded || $0.evidence == .estimated) }.sorted { $0.start < $1.start }
        return zip(stretches, stretches.dropFirst()).compactMap { $1.start >= $0.end ? $1.start.timeIntervalSince($0.end) : nil }
    }
}

enum ReportEngine {
    private struct Answer { var value: Double?; var base = 0; var excluded: [String] = []; var records: [ReportMetric.Record] = [] }
    private struct Spec {
        var id: String, section: ReportSection, title: String, format: ReportMetric.Format, definition: String, source: String, baseName: String
        var isEstimate = false, compares = true
        var work: (ReportFacts) -> Answer
    }

    static func week(containing day: LocalDay, _ ws: Workspace) -> DayRange { DayRange.week(containing: day, startingOn: ws.profile.weekStart) }

    static func make(_ ws: Workspace, range: DayRange, zone: TimeZone, now: ClockReading, filter: ReplayFilter = ReplayFilter()) -> AttentionReport {
        func window(_ shift: Int) -> Range<Date> {
            let start = (range.first + shift).start(in: zone), end = (range.last + 1 + shift).start(in: zone)
            // Compare like with like: a half-finished week only meets the same half of earlier ones.
            let cut = now.wall < (range.last + 1).start(in: zone) && now.wall >= range.first.start(in: zone)
            guard cut else { return start..<end }
            let day = LocalDay(now.wall, in: zone) + shift, minute = CueLearner.minuteOfDay(now.wall, zone)
            return start..<max(start.addingTimeInterval(1), shift == 0 ? now.wall : day.date(minuteOfDay: minute, in: zone))
        }
        let facts = ReportFacts(ws, window: window(0), zone: zone, now: now, filter: filter)
        let earlier = (1...4).map { ReportFacts(ws, window: window(-7 * $0), zone: zone, now: now, filter: filter) }.map { $0.recordedDays.isEmpty ? nil : $0 }
        let metrics = specs(ws).map { spec -> ReportMetric in
            let answer = spec.work(facts)
            var metric = ReportMetric(id: spec.id, section: spec.section, title: spec.title, format: spec.format, value: answer.value, definition: spec.definition, source: spec.source,
                                      base: answer.base, baseName: spec.baseName, excluded: answer.excluded, records: answer.records, isEstimate: spec.isEstimate)
            if spec.compares {
                metric.previous = earlier[0].flatMap { spec.work($0).value }
                let all = earlier.compactMap { $0.flatMap { spec.work($0).value } }
                metric.baseline = all.count == 4 ? all.reduce(0, +) / 4 : nil
            }
            return metric
        }
        let (headline, detail) = finding(facts, metrics)
        return AttentionReport(range: range, zone: zone, isPartial: now.wall < (range.last + 1).start(in: zone), headline: headline, detail: detail, metrics: metrics,
                               breakdowns: breakdowns(facts, ws), heat: heat(facts, range))
    }

    /// One plain sentence, chosen in a fixed order so it never cherry-picks.
    private static func finding(_ facts: ReportFacts, _ metrics: [ReportMetric]) -> (String, String) {
        let plans = facts.plans.count
        guard plans > 0 || !facts.dueTasks.isEmpty || !facts.phone.isEmpty else {
            return (String(localized: "Nothing recorded this week"), String(localized: "Start a plan before you open an app and it will show up here."))
        }
        let ended = facts.ended, kept = ended.filter { $0.extensions.isEmpty }.count
        if ended.count >= 3 {
            let unknown = plans - ended.count
            let detail = unknown == 0 ? String(localized: "Every plan this week has a known end.") : String(localized: "\(unknown) more have no known end, so they aren’t counted.")
            return (String(localized: "\(kept) of \(ended.count) plans finished without extra time"), detail)
        }
        if plans > 0 { return (String(localized: "\(plans) plans so far"), String(localized: "Three finished ones are enough for a first summary.")) }
        if !facts.dueTasks.isEmpty {
            let done = facts.dueTasks.filter { $0.currentSubmission != nil }.count
            return (String(localized: "\(done) of \(facts.dueTasks.count) assignments due this week are turned in"), String(localized: "Counted from what you or Classroom recorded."))
        }
        return (String(localized: "Some app signals, no plans yet"), String(localized: "Signals show rough times only."))
    }

    static func heat(_ facts: ReportFacts, _ range: DayRange) -> [[Double]] {
        range.days.map { day in
            (0..<24).map { hour in
                let start = day.date(minuteOfDay: hour * 60, in: facts.zone), end = hour == 23 ? (day + 1).start(in: facts.zone) : day.date(minuteOfDay: hour * 60 + 60, in: facts.zone)
                return end > start ? ReplayEngine.total(ReplayEngine.clip(facts.phone, to: start..<end)) : 0
            }
        }
    }

    private static func breakdowns(_ facts: ReportFacts, _ ws: Workspace) -> [ReportBreakdown] {
        let settings = ws.profile.attention
        func group(_ id: String, _ section: ReportSection, _ title: String, _ key: (IntentPlan) -> String?, _ name: (String) -> String, _ seconds: (([IntentPlan]) -> Double?)? = nil) -> ReportBreakdown {
            let groups = Dictionary(grouping: facts.plans.filter { key($0) != nil }) { key($0) ?? "" }
            return ReportBreakdown(id: id, section: section, title: title,
                                   rows: groups.map { .init(id: $0.key, title: name($0.key), count: $0.value.count, seconds: seconds?($0.value)) }.sorted { ($1.count, $0.title) < ($0.count, $1.title) })
        }
        let length: ([IntentPlan]) -> Double? = { list in let known = list.compactMap(\.elapsedSeconds); return known.isEmpty ? nil : known.reduce(0, +) }
        let over: ([IntentPlan]) -> Double? = { ReplayEngine.median($0.compactMap { plan in plan.elapsedSeconds.map { $0 - Double(plan.originalSeconds) } }) }
        return [
            group("ending", .intent, String(localized: "How plans ended"), { $0.ending?.rawValue }, { IntentEnding(rawValue: $0)?.title ?? $0 }),
            group("reason", .intent, String(localized: "By reason"), \.purposeID, settings.purposeTitle, length),
            group("app", .intent, String(localized: "By app"), { $0.aliasID?.uuidString }, { id in ws.aliases.first { $0.id.uuidString == id }?.name ?? String(localized: "Deleted name") }, length),
            group("part", .timing, String(localized: "By time of day"), { $0.cue.context.dayPart.rawValue }, { DayPart(rawValue: $0)?.title ?? $0 }, length),
            group("overBy", .drift, String(localized: "Typical time over or under, by reason"), { $0.hasEndpoint ? $0.purposeID : nil }, settings.purposeTitle, over),
            ReportBreakdown(id: "delay", section: .school, title: String(localized: "Reasons you gave"), rows: DelayReason.allCases.compactMap { reason in
                let count = facts.dueTasks.filter { $0.reasons.contains(reason) }.count
                return count == 0 ? nil : .init(id: reason.rawValue, title: reason.title, count: count, seconds: nil)
            }),
            group("cue", .mirror, String(localized: "Reminders used"), { $0.cue.kind.rawValue }, { CueKind(rawValue: $0)?.title ?? $0 })
        ].filter { !$0.rows.isEmpty }
    }

    // MARK: Definitions

    private static func specs(_ ws: Workspace) -> [Spec] {
        let settings = ws.profile.attention
        let yourPlans = String(localized: "Plans you started"), signals = String(localized: "Plans and app signals"), schoolwork = String(localized: "Assignments and turn-ins")
        let plansName = String(localized: "plans"), endedName = String(localized: "plans with a known end"), daysName = String(localized: "days"), tasksName = String(localized: "assignments")
        func refs(_ plans: [IntentPlan]) -> [ReportMetric.Record] { plans.map { .plan($0.id) } }
        func noEnd(_ f: ReportFacts) -> [String] { let n = f.plans.count - f.ended.count; return n == 0 ? [] : [String(localized: "\(n) plans with no known end")] }
        func over(_ plan: IntentPlan, _ budget: Int) -> Double { (plan.elapsedSeconds ?? 0) - Double(budget) }
        func share(_ part: Int, _ whole: Int) -> Double? { whole == 0 ? nil : Double(part) / Double(whole) }
        func state(_ f: ReportFacts, _ wanted: Set<TaskState>) -> Answer {
            let today = LocalDay(f.now.wall, in: f.zone), hits = f.dueTasks.filter { wanted.contains(SchoolEngine.state($0, now: f.now.wall, today: today)) }
            return Answer(value: Double(hits.count), base: f.dueTasks.count, records: hits.map { .task($0.id) })
        }
        func slips(_ f: ReportFacts) -> [(SchoolTask, Double)] { f.dueTasks.compactMap { task in SchoolEngine.startSlip(task, blocks: ws.workBlocks).map { (task, $0) } } }
        func perDay(_ f: ReportFacts, _ keep: (LocalDay) -> Bool) -> Answer {
            let days = f.recordedDays.filter(keep)
            let totals = days.map { day in ReplayEngine.total(ReplayEngine.clip(f.phone, to: day.start(in: f.zone)..<(day + 1).start(in: f.zone))) }
            return Answer(value: ReplayEngine.median(totals), base: days.count, excluded: f.days.count > f.recordedDays.count ? [String(localized: "\(f.days.count - f.recordedDays.count) days with nothing recorded")] : [])
        }

        return [
            // Coverage
            Spec(id: "recordedDays", section: .coverage, title: String(localized: "Days with something recorded"), format: .count, definition: String(localized: "Days with at least one plan, app signal, work block or turn-in."), source: signals, baseName: daysName) { f in Answer(value: Double(f.recordedDays.count), base: f.days.count) },
            Spec(id: "confirmedDays", section: .coverage, title: String(localized: "Days you confirmed as complete"), format: .count, definition: String(localized: "Days you said nothing was missing from. Only these can show that a quiet stretch was really quiet."), source: String(localized: "Your confirmation"), baseName: daysName) { f in
                let days = Set(f.events.filter { $0.kind == .coverageConfirmed }.map(\.day)); return Answer(value: Double(days.count), base: f.days.count) },
            Spec(id: "unknownEnds", section: .coverage, title: String(localized: "Plans with no known end"), format: .count, definition: String(localized: "The deadline passed and nobody said what happened, or the answer came more than 30 minutes later. No time is counted for them."), source: yourPlans, baseName: plansName) { f in
                let open = f.plans.filter { !$0.isActive && !$0.hasEndpoint }; return Answer(value: Double(open.count), base: f.plans.count, records: refs(open)) },
            Spec(id: "unansweredCues", section: .coverage, title: String(localized: "Reminders with no answer"), format: .count, definition: String(localized: "Reminders Afterlife asked iOS for that got no response. This doesn’t say whether they were seen."), source: String(localized: "Reminder requests and answers"), baseName: String(localized: "reminders requested")) { f in
                let asked = f.plans.filter { $0.reminder.requestedAt != nil && !$0.isActive }, silent = asked.filter { $0.reminder.respondedAt == nil }; return Answer(value: Double(silent.count), base: asked.count, records: refs(silent)) },
            Spec(id: "estimates", section: .coverage, title: String(localized: "Estimated stretches"), format: .count, definition: String(localized: "Stretches between an app’s opened and closed signals. Each edge is about 5 seconds off, and time in the app isn’t verified."), source: String(localized: "Shortcuts automations"), baseName: String(localized: "stretches"), isEstimate: true) { f in
                let list = f.spans.filter { $0.id.hasPrefix("signal.") }; return Answer(value: Double(list.filter { $0.evidence == .estimated }.count), base: list.count, excluded: list.contains { $0.evidence == .openEnded } ? [String(localized: "\(list.filter { $0.evidence == .openEnded }.count) signals with no partner")] : []) },
            Spec(id: "needsReview", section: .coverage, title: String(localized: "Records to check"), format: .count, definition: String(localized: "Assignments whose deadline moved, or whose history is incomplete, so more than one answer could be right."), source: schoolwork, baseName: tasksName) { f in
                let list = f.dueTasks.filter { $0.dueMoved || !$0.hasFullHistory }; return Answer(value: Double(list.count), base: f.dueTasks.count, records: list.map { .task($0.id) }) },

            // Intent
            Spec(id: "plans", section: .intent, title: String(localized: "Plans started"), format: .count, definition: String(localized: "Every time you said what you were here for and for how long."), source: yourPlans, baseName: plansName) { f in Answer(value: Double(f.plans.count), base: f.plans.count, records: refs(f.plans)) },
            Spec(id: "planned", section: .intent, title: String(localized: "Time planned at the start"), format: .duration, definition: String(localized: "The lengths you first chose, added up."), source: yourPlans, baseName: plansName) { f in Answer(value: f.plans.isEmpty ? nil : Double(f.plans.reduce(0) { $0 + $1.originalSeconds }), base: f.plans.count, records: refs(f.plans)) },
            Spec(id: "revised", section: .intent, title: String(localized: "Time planned after changes"), format: .duration, definition: String(localized: "The same total with every added five minutes."), source: yourPlans, baseName: plansName) { f in Answer(value: f.plans.isEmpty ? nil : Double(f.plans.reduce(0) { $0 + $1.revisedSeconds }), base: f.plans.count) },
            Spec(id: "observed", section: .intent, title: String(localized: "Time between start and finish"), format: .duration, definition: String(localized: "From Start to your answer, plus stretches between app signals. Overlaps count once. This isn’t proof of time inside an app."), source: signals, baseName: String(localized: "stretches"), isEstimate: true) { f in Answer(value: f.phone.isEmpty ? nil : ReplayEngine.total(f.phone), base: f.phone.count, excluded: noEnd(f)) },
            Spec(id: "reached", section: .intent, title: String(localized: "Did what you came for"), format: .percent, definition: String(localized: "Plans you answered with Done, out of plans you answered at all."), source: String(localized: "Your answers"), baseName: String(localized: "answered plans")) { f in
                let answered = f.plans.filter { $0.ending == .done || $0.ending == .ended }; return Answer(value: share(answered.filter { $0.ending == .done }.count, answered.count), base: answered.count, records: refs(answered)) },
            Spec(id: "noExtension", section: .intent, title: String(localized: "Finished without extra time"), format: .percent, definition: String(localized: "Plans with a known end and no added minutes."), source: yourPlans, baseName: endedName) { f in Answer(value: share(f.ended.filter { $0.extensions.isEmpty }.count, f.ended.count), base: f.ended.count, excluded: noEnd(f), records: refs(f.ended)) },
            Spec(id: "median", section: .intent, title: String(localized: "Typical length"), format: .duration, definition: String(localized: "The middle length, from Start to your answer."), source: yourPlans, baseName: endedName) { f in Answer(value: ReplayEngine.median(f.lengths), base: f.lengths.count, excluded: noEnd(f)) },
            Spec(id: "p90", section: .intent, title: String(localized: "Nine in ten were shorter than"), format: .duration, definition: String(localized: "The 90th percentile. It’s always the length of a real plan."), source: yourPlans, baseName: endedName) { f in Answer(value: f.lengths.count >= 5 ? ReplayEngine.percentile(0.9, f.lengths) : nil, base: f.lengths.count, excluded: noEnd(f)) },
            Spec(id: "longest", section: .intent, title: String(localized: "Longest"), format: .duration, definition: String(localized: "The longest plan with both ends recorded."), source: yourPlans, baseName: endedName) { f in
                let top = f.ended.max { ($0.elapsedSeconds ?? 0) < ($1.elapsedSeconds ?? 0) }; return Answer(value: top?.elapsedSeconds, base: f.ended.count, records: refs(top.map { [$0] } ?? [])) },
            Spec(id: "return2", section: .intent, title: String(localized: "Back within 2 minutes"), format: .count, definition: String(localized: "Times a new stretch began within 2 minutes of the last one ending. Not the same as picking up your phone, which Afterlife can’t see."), source: signals, baseName: String(localized: "gaps between stretches"), isEstimate: true) { f in Answer(value: f.returns.isEmpty ? nil : Double(f.returns.filter { $0 <= 120 }.count), base: f.returns.count) },
            Spec(id: "return5", section: .intent, title: String(localized: "Back within 5 minutes"), format: .count, definition: String(localized: "The same, within 5 minutes."), source: signals, baseName: String(localized: "gaps between stretches"), isEstimate: true) { f in Answer(value: f.returns.isEmpty ? nil : Double(f.returns.filter { $0 <= 300 }.count), base: f.returns.count) },
            Spec(id: "return15", section: .intent, title: String(localized: "Back within 15 minutes"), format: .count, definition: String(localized: "The same, within 15 minutes."), source: signals, baseName: String(localized: "gaps between stretches"), isEstimate: true) { f in Answer(value: f.returns.isEmpty ? nil : Double(f.returns.filter { $0 <= 900 }.count), base: f.returns.count) },

            // Timing
            Spec(id: "firstTime", section: .timing, title: String(localized: "Earliest record of any day"), format: .clock, definition: String(localized: "The earliest clock time among this week’s plans and signals."), source: signals, baseName: String(localized: "records"), compares: false) { f in
                let times = f.events.filter { [.intent, .signal].contains($0.kind.family) }.map { Double(CueLearner.minuteOfDay($0.occurredAt, f.zone)) }; return Answer(value: times.min(), base: times.count) },
            Spec(id: "lastTime", section: .timing, title: String(localized: "Latest record of any day"), format: .clock, definition: String(localized: "The latest clock time among this week’s plans, answers and signals. It says nothing about sleep."), source: signals, baseName: String(localized: "records"), compares: false) { f in
                let times = f.events.filter { [.intent, .signal, .endpoint].contains($0.kind.family) }.map { Double(CueLearner.minuteOfDay($0.occurredAt, f.zone)) }; return Answer(value: times.max(), base: times.count) },
            Spec(id: "weekday", section: .timing, title: String(localized: "Typical weekday"), format: .duration, definition: String(localized: "The middle daily total for Monday to Friday, on days with something recorded."), source: signals, baseName: daysName, isEstimate: true) { f in perDay(f) { Weekday.weekdays.contains($0.weekday) } },
            Spec(id: "weekend", section: .timing, title: String(localized: "Typical weekend day"), format: .duration, definition: String(localized: "The middle daily total for Saturday and Sunday, on days with something recorded."), source: signals, baseName: daysName, isEstimate: true) { f in perDay(f) { !Weekday.weekdays.contains($0.weekday) } },
            Spec(id: "afterSchool", section: .timing, title: String(localized: "After school"), format: .duration, definition: String(localized: "Time between \(Phrase.time(minuteOfDay: settings.afterSchoolStart)) and \(Phrase.time(minuteOfDay: settings.afterSchoolEnd)). You can change the window in settings."), source: signals, baseName: daysName, isEstimate: true) { f in Answer(value: f.phone.isEmpty ? nil : f.inside(settings.afterSchoolStart...settings.afterSchoolEnd), base: f.recordedDays.count) },
            Spec(id: "bedtime", section: .timing, title: String(localized: "In your bedtime window"), format: .duration, definition: String(localized: "Time inside the bedtime window you entered. Without one, nothing is worked out."), source: signals, baseName: daysName, isEstimate: true) { f in
                guard let start = settings.bedtimeStart, let end = settings.bedtimeEnd, !f.phone.isEmpty else { return Answer(value: nil, base: f.recordedDays.count) }
                return Answer(value: f.inside(start...(end > start ? end : end + 1440)), base: f.recordedDays.count) },

            // Drift
            Spec(id: "early", section: .drift, title: String(localized: "Finished early"), format: .count, definition: String(localized: "Plans that ended before the first deadline. Unused minutes aren’t called time saved."), source: yourPlans, baseName: endedName) { f in let list = f.ended.filter { over($0, $0.originalSeconds) < 0 }; return Answer(value: f.ended.isEmpty ? nil : Double(list.count), base: f.ended.count, excluded: noEnd(f), records: refs(list)) },
            Spec(id: "overOriginal", section: .drift, title: String(localized: "Past the first length"), format: .count, definition: String(localized: "Plans that lasted more than a minute past the length you first chose."), source: yourPlans, baseName: endedName) { f in let list = f.ended.filter { over($0, $0.originalSeconds) > 60 }; return Answer(value: f.ended.isEmpty ? nil : Double(list.count), base: f.ended.count, excluded: noEnd(f), records: refs(list)) },
            Spec(id: "overRevised", section: .drift, title: String(localized: "Past the changed length"), format: .count, definition: String(localized: "Plans that lasted more than a minute past the final length, after any added time."), source: yourPlans, baseName: endedName) { f in let list = f.ended.filter { over($0, $0.revisedSeconds) > 60 }; return Answer(value: f.ended.isEmpty ? nil : Double(list.count), base: f.ended.count, excluded: noEnd(f), records: refs(list)) },
            Spec(id: "extensions", section: .drift, title: String(localized: "Times you added five minutes"), format: .count, definition: String(localized: "Every +5 min, before or after the deadline."), source: yourPlans, baseName: plansName) { f in let list = f.plans.filter { !$0.extensions.isEmpty }; return Answer(value: f.plans.isEmpty ? nil : Double(f.plans.reduce(0) { $0 + $1.extensions.count }), base: f.plans.count, records: refs(list)) },
            Spec(id: "extended", section: .drift, title: String(localized: "Minutes added"), format: .duration, definition: String(localized: "The time added by those extensions. Gaps before a late one aren’t included."), source: yourPlans, baseName: plansName) { f in Answer(value: f.plans.isEmpty ? nil : Double(f.plans.reduce(0) { $0 + $1.extraSeconds }), base: f.plans.count) },
            Spec(id: "typicalOver", section: .drift, title: String(localized: "Typical difference from plan"), format: .duration, definition: String(localized: "The middle of (time from start to finish) minus (first length). Negative means shorter."), source: yourPlans, baseName: endedName) { f in Answer(value: ReplayEngine.median(f.ended.map { over($0, $0.originalSeconds) }), base: f.ended.count, excluded: noEnd(f)) },
            Spec(id: "longestOver", section: .drift, title: String(localized: "Furthest past plan"), format: .duration, definition: String(localized: "The largest amount any plan went past its first length."), source: yourPlans, baseName: endedName) { f in
                let top = f.ended.max { over($0, $0.originalSeconds) < over($1, $1.originalSeconds) }; let value = top.map { over($0, $0.originalSeconds) }; return Answer(value: value.flatMap { $0 > 0 ? $0 : nil }, base: f.ended.count, excluded: noEnd(f), records: refs(top.map { [$0] } ?? [])) },

            // School
            Spec(id: "due", section: .school, title: String(localized: "Due this week"), format: .count, definition: String(localized: "Assignments whose deadline falls in this range."), source: schoolwork, baseName: tasksName) { f in Answer(value: Double(f.dueTasks.count), base: f.dueTasks.count, records: f.dueTasks.map { .task($0.id) }) },
            Spec(id: "onTime", section: .school, title: String(localized: "Turned in on time"), format: .count, definition: String(localized: "The turn-in that stands now, compared with the deadline that applied then. Deadlines without a time are compared by day."), source: schoolwork, baseName: tasksName) { f in
                let today = LocalDay(f.now.wall, in: f.zone); let sure = f.dueTasks.filter { SchoolEngine.state($0, now: f.now.wall, today: today) == .submitted && SlipEngine.margin($0, $0.currentSubmission) != .unknown }
                let vague = f.dueTasks.filter { $0.currentSubmission != nil && SlipEngine.margin($0, $0.currentSubmission) == .unknown }.count
                return Answer(value: Double(sure.count), base: f.dueTasks.count, excluded: vague == 0 ? [] : [String(localized: "\(vague) turned in at an unknown time")], records: sure.map { .task($0.id) }) },
            Spec(id: "late", section: .school, title: String(localized: "Turned in late"), format: .count, definition: String(localized: "The turn-in that stands now came after the deadline that applied then."), source: schoolwork, baseName: tasksName) { state($0, [.submittedLate]) },
            Spec(id: "dueSoon", section: .school, title: String(localized: "Due soon"), format: .count, definition: String(localized: "Not turned in, with less than two days left."), source: schoolwork, baseName: tasksName, compares: false) { state($0, [.dueSoon]) },
            Spec(id: "pastDue", section: .school, title: String(localized: "Past the deadline, no turn-in seen"), format: .count, definition: String(localized: "Afterlife hasn’t seen a turn-in. You may have handed it in another way."), source: schoolwork, baseName: tasksName, compares: false) { state($0, [.pastDue]) },
            Spec(id: "takenBack", section: .school, title: String(localized: "Taken back"), format: .count, definition: String(localized: "Turned in, then unsubmitted, with nothing turned in since."), source: schoolwork, baseName: tasksName, compares: false) { state($0, [.takenBack]) },
            Spec(id: "lead", section: .school, title: String(localized: "Typical time before the deadline"), format: .duration, definition: String(localized: "The middle gap between turning in and the deadline, where both have a time. Negative is late."), source: schoolwork, baseName: String(localized: "turn-ins with a time")) { f in
                let gaps = f.dueTasks.compactMap { task -> Double? in if case .seconds(let value) = SlipEngine.margin(task, task.currentSubmission) { value } else { nil } }; return Answer(value: ReplayEngine.median(gaps), base: gaps.count) },
            Spec(id: "slip", section: .school, title: String(localized: "Typical start, compared with plan"), format: .duration, definition: String(localized: "The middle of (first recorded start) minus (planned start). Negative is early. Work done elsewhere may be missing."), source: String(localized: "Work you recorded"), baseName: String(localized: "assignments with both")) { f in let list = slips(f); return Answer(value: ReplayEngine.median(list.map(\.1)), base: list.count, records: list.map { .task($0.0.id) }) },
            Spec(id: "worked", section: .school, title: String(localized: "Time working"), format: .duration, definition: String(localized: "Between Start and Pause on your assignments. Phone plans never count here."), source: String(localized: "Work you recorded"), baseName: String(localized: "work stretches")) { f in
                let work = ReplayEngine.clip(f.spans.filter { $0.lane == .work }.map { ($0.start, $0.end) }, to: f.window); return Answer(value: work.isEmpty ? nil : ReplayEngine.total(work), base: work.count) },
            Spec(id: "firstToTurnIn", section: .school, title: String(localized: "First start to turn-in"), format: .duration, definition: String(localized: "The middle of the whole span from first starting to turning in. Includes breaks, sleep and everything between."), source: schoolwork, baseName: String(localized: "assignments with both")) { f in
                let spans = f.dueTasks.compactMap { task -> Double? in guard let first = SchoolEngine.firstStart(task, blocks: ws.workBlocks), let at = task.currentSubmission?.at, at > first else { return nil }; return at.timeIntervalSince(first) }; return Answer(value: ReplayEngine.median(spans), base: spans.count) },

            // Routine
            Spec(id: "schoolDay", section: .routine, title: String(localized: "Typical school day"), format: .duration, definition: String(localized: "The middle daily phone total on days with a school block."), source: signals, baseName: daysName, isEstimate: true) { f in perDay(f) { ReplayEngine.isSchoolDay($0, ws) } },
            Spec(id: "practiceDay", section: .routine, title: String(localized: "Typical practice day"), format: .duration, definition: String(localized: "The middle daily phone total on days with practice."), source: signals, baseName: daysName, isEstimate: true) { f in perDay(f) { day in ws.routines.contains { $0.kind == .practice && $0.happens(on: day) } } },
            Spec(id: "shiftDay", section: .routine, title: String(localized: "Typical shift day"), format: .duration, definition: String(localized: "The middle daily phone total on days with a shift."), source: signals, baseName: daysName, isEstimate: true) { f in perDay(f) { day in ws.routines.contains { $0.kind == .shift && $0.happens(on: day) } } },
            Spec(id: "deadlineDay", section: .routine, title: String(localized: "Typical day with something due"), format: .duration, definition: String(localized: "The middle daily phone total on days when an assignment was due."), source: signals, baseName: daysName, isEstimate: true) { f in perDay(f) { day in f.dueTasks.contains { $0.due?.day == day } } },
            Spec(id: "overlap", section: .routine, title: String(localized: "Phone time during planned work"), format: .duration, definition: String(localized: "Phone time that wasn’t marked as school and overlapped a planned work window."), source: signals, baseName: String(localized: "planned work windows"), isEstimate: true) { f in
                let work = f.spans.filter { $0.lane == .planned }.map { ($0.start, $0.end) }, phone = ReplayEngine.union(ReplayEngine.phone(f.spans, school: false))
                guard !work.isEmpty else { return Answer(value: nil) }
                return Answer(value: ReplayEngine.union(work).reduce(0) { $0 + ReplayEngine.total(ReplayEngine.clip(phone, to: $1.start..<$1.end)) }, base: work.count) },
            Spec(id: "schoolUse", section: .routine, title: String(localized: "Phone time you marked as school"), format: .duration, definition: String(localized: "Plans for “\(settings.purposeTitle(PurposeOption.school))” and apps you marked as school. Kept out of every comparison with homework."), source: signals, baseName: String(localized: "stretches"), isEstimate: true) { f in
                let list = ReplayEngine.clip(ReplayEngine.phone(f.spans, school: true), to: f.window); return Answer(value: list.isEmpty ? nil : ReplayEngine.total(list), base: list.count) },

            // Mirror
            Spec(id: "cues", section: .mirror, title: String(localized: "Reminders requested"), format: .count, definition: String(localized: "Reminders Afterlife asked iOS to show. iOS decides whether and when."), source: String(localized: "Reminder requests"), baseName: plansName) { f in let list = f.plans.filter { $0.reminder.requestedAt != nil }; return Answer(value: Double(list.count), base: f.plans.count, records: refs(list)) },
            Spec(id: "seen", section: .mirror, title: String(localized: "Seen in Notification Center or answered"), format: .count, definition: String(localized: "The only proof Afterlife has that a reminder arrived. Cleared ones may be missing."), source: String(localized: "Notification Center and your answers"), baseName: String(localized: "reminders requested")) { f in let asked = f.plans.filter { $0.reminder.requestedAt != nil }, seen = asked.filter { $0.reminder.seenDeliveredAt != nil }; return Answer(value: Double(seen.count), base: asked.count) },
            Spec(id: "helpful", section: .mirror, title: String(localized: "Rated helpful"), format: .percent, definition: String(localized: "Yes answers out of all Yes and No answers. Reminders you didn’t rate aren’t counted either way."), source: String(localized: "Your ratings"), baseName: String(localized: "ratings")) { f in let rated = f.plans.filter { $0.helpful != nil }; return Answer(value: share(rated.filter { $0.helpful == true }.count, rated.count), base: rated.count, excluded: f.plans.count > rated.count ? [String(localized: "\(f.plans.count - rated.count) not rated")] : [], records: refs(rated)) },
            Spec(id: "tooOften", section: .mirror, title: String(localized: "Marked “Too often”"), format: .count, definition: String(localized: "Each one pauses trying different reminders until you turn it back on."), source: String(localized: "Your ratings"), baseName: plansName) { f in let list = f.plans.filter(\.saidTooOften); return Answer(value: Double(list.count), base: f.plans.count, records: refs(list)) },
            Spec(id: "tried", section: .mirror, title: String(localized: "Tried something different"), format: .count, definition: String(localized: "Plans where Afterlife picked another reminder you had approved. At most one a day."), source: String(localized: "Saved decisions"), baseName: plansName) { f in let list = f.plans.filter { $0.cue.reason == .trying }; return Answer(value: Double(list.count), base: f.plans.count, records: refs(list)) },
            Spec(id: "quiet", section: .mirror, title: String(localized: "Kept silent for quiet hours"), format: .count, definition: String(localized: "Reminders whose sound was left out because they fell in your quiet hours."), source: String(localized: "Saved decisions"), baseName: plansName) { f in let list = f.plans.filter(\.cue.isSilenced); return Answer(value: Double(list.count), base: f.plans.count, records: refs(list)) }
        ]
    }
}

extension ReportMetric {
    /// The number as people read it, or `nil` when there isn't one.
    var text: String? { value.map(show) }

    func show(_ value: Double) -> String {
        switch format {
        case .duration: (isEstimate ? "≈ " : "") + Phrase.clockLength(value)
        case .count: value.formatted(.number.precision(.fractionLength(0...1)))
        case .percent: value.formatted(.percent.precision(.fractionLength(0)))
        case .clock: Phrase.time(minuteOfDay: Int(value))
        }
    }

    /// Too small a change to show in this number's own units.
    func isSame(_ change: Double) -> Bool {
        switch format {
        case .duration: abs(change) < 1
        case .count: abs(change) < 0.05
        case .percent: abs(change) < 0.0005
        case .clock: abs(change) * 60 < 1
        }
    }

    func showChange(_ value: Double) -> String {
        switch format {
        case .duration: Phrase.signedLength(value)
        case .count: value.formatted(.number.precision(.fractionLength(0...1)).sign(strategy: .always(includingZero: false)))
        case .percent: Phrase.points(value * 100)
        case .clock: Phrase.signedLength(value * 60)
        }
    }
}

extension Phrase {
    /// "02:17:43", counting past 24 hours instead of wrapping. Rounds once, at the end.
    static func clockLength(_ seconds: Double) -> String {
        let whole = Int(abs(seconds).rounded())
        return (seconds < 0 && whole > 0 ? "−" : "") + String(format: "%02d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60)
    }

    static func signedLength(_ seconds: Double) -> String { (seconds.rounded() > 0 ? "+" : "") + clockLength(seconds) }

    static func spokenLength(_ seconds: Double) -> String {
        Duration.seconds(Int(abs(seconds).rounded())).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }

    /// A time of day at the precision it is really known.
    static func moment(_ date: Date, _ precision: TimePrecision, zone: TimeZone, isEstimate: Bool = false) -> String {
        var style = Date.FormatStyle(timeZone: zone).hour().minute()
        switch precision {
        case .second: style = style.second()
        case .minute: break
        case .day: return String(localized: "No time given")
        case .unknown: return String(localized: "Unknown time")
        }
        return (isEstimate ? "≈ " : "") + date.formatted(style)
    }

    static func zoneName(_ zone: TimeZone, at date: Date) -> String { zone.abbreviation(for: date) ?? zone.identifier }
}
