import Foundation

enum ReplayLane: String, CaseIterable, Sendable, Identifiable {
    case phone, routine, planned, work, marks
    var id: String { rawValue }
}

/// How sure a stretch of time is. Each one is drawn differently, not only colored differently.
enum Evidence: String, CaseIterable, Sendable, Comparable {
    /// Both ends were recorded by an action in the app.
    case recorded
    /// Bounded by two shortcut signals. Always shown with ≈.
    case estimated
    /// Set up beforehand. Says nothing about what happened.
    case planned
    /// It began, and nobody knows when it ended.
    case openEnded
    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    static func < (a: Evidence, b: Evidence) -> Bool { a.rank < b.rank }
}

struct ReplaySpan: Identifiable, Equatable, Sendable {
    var id: String
    var lane: ReplayLane
    var start: Date
    var end: Date
    var evidence: Evidence
    var title: String
    var isSchool = false
    var planID: UUID?
    var taskID: UUID?
    var aliasID: UUID?
    /// Where the first plan ran out. Anything recorded after it is time past the plan.
    var plannedEnd: Date?
    var length: Double { max(0, end.timeIntervalSince(start)) }
}

struct ReplayMark: Identifiable, Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable { case turnedIn, due, reclaimed, returned, answered, started, signal }
    var id: String
    var kind: Kind
    /// For a deadline with no time, the start of its day. `precision` says how to show it.
    var at: Date
    var precision: TimePrecision
    var title: String
    var planID: UUID?
    var taskID: UUID?
}

enum DayCoverage: String, Sendable { case confirmed, partial, nothing, upcoming }

struct ReplayDay: Identifiable, Equatable, Sendable {
    var day: LocalDay
    var start: Date
    /// The next local midnight, so a day can be 23, 24 or 25 hours long.
    var end: Date
    var spans: [ReplaySpan]
    var marks: [ReplayMark]
    var coverage: DayCoverage
    var id: Int { day.number }
    var length: Double { end.timeIntervalSince(start) }

    func fraction(_ date: Date) -> Double { min(1, max(0, date.timeIntervalSince(start) / max(1, length))) }

    /// Everything a scrubber can snap to, in order.
    var stops: [Date] {
        var all = spans.flatMap { $0.evidence == .openEnded ? [$0.start] : [$0.start, $0.end] }
        all += marks.filter { $0.precision != .day }.map(\.at)
        return Array(Set(all.filter { $0 >= start && $0 < end })).sorted()
    }
}

struct ReplayWeek: Equatable, Sendable {
    var range: DayRange
    var zone: TimeZone
    var days: [ReplayDay]
}

/// What the report is narrowed to. An empty filter shows everything.
struct ReplayFilter: Equatable, Sendable {
    var purposeID: String?
    var aliasID: UUID?
    var course: String?
    var schoolDays: Bool?
    var routine: RoutineKind?
    var evidence: Evidence?
    var cue: CueKind?
    var isEmpty: Bool { self == ReplayFilter() }

    func allows(_ plan: IntentPlan) -> Bool {
        (purposeID == nil || plan.purposeID == purposeID) && (aliasID == nil || plan.aliasID == aliasID) && (cue == nil || plan.cue.kind == cue)
            && (evidence == nil || evidence == (plan.hasEndpoint ? .recorded : .openEnded))
    }
    func allows(_ stretch: SignalEngine.Stretch) -> Bool {
        (purposeID == nil && cue == nil) && (aliasID == nil || stretch.aliasID == aliasID) && (evidence == nil || evidence == (stretch.end == nil ? .openEnded : .estimated))
    }
    func allows(_ task: SchoolTask) -> Bool { course == nil || task.course == course }
    func allows(_ day: LocalDay, _ ws: Workspace) -> Bool {
        if let schoolDays, ReplayEngine.isSchoolDay(day, ws) != schoolDays { return false }
        if let routine { return ws.routines.contains { $0.kind == routine && $0.happens(on: day) } }
        return true
    }
}

/// Turns records into something that can be drawn, day by day in local time.
enum ReplayEngine {
    static func isSchoolDay(_ day: LocalDay, _ ws: Workspace) -> Bool { ws.routines.contains { $0.kind == .school && $0.happens(on: day) } }

    static func week(_ ws: Workspace, range: DayRange, zone: TimeZone, now: Date, filter: ReplayFilter = ReplayFilter()) -> ReplayWeek {
        ReplayWeek(range: range, zone: zone, days: range.days.map { day($0, ws, zone: zone, now: now, filter: filter) })
    }

    static func day(_ day: LocalDay, _ ws: Workspace, zone: TimeZone, now: Date, filter: ReplayFilter = ReplayFilter()) -> ReplayDay {
        let start = day.start(in: zone), end = (day + 1).start(in: zone)
        guard filter.allows(day, ws) else { return ReplayDay(day: day, start: start, end: end, spans: [], marks: [], coverage: start > now ? .upcoming : .nothing) }
        // Cut at midnight for drawing and day totals. The stored records keep their full length.
        let spans = allSpans(ws, zone: zone, now: now, around: start.addingTimeInterval(-86_400)..<end.addingTimeInterval(86_400), filter: filter).compactMap { span -> ReplaySpan? in
            guard span.end > start || (span.start >= start && span.start == span.end), span.start < end else { return nil }
            var cut = span
            cut.start = max(span.start, start)
            cut.end = min(span.end, end)
            return cut
        }
        let marks = allMarks(ws, zone: zone, filter: filter).filter { $0.at >= start && $0.at < end }.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
        let confirmed = ws.events.contains { $0.kind == .coverageConfirmed && $0.day == day }
        let hasRecords = spans.contains { $0.lane == .phone || $0.lane == .work } || !marks.isEmpty
        return ReplayDay(day: day, start: start, end: end, spans: spans.sorted { ($0.start, $0.id) < ($1.start, $1.id) }, marks: marks,
                         coverage: start > now ? .upcoming : confirmed ? .confirmed : hasRecords ? .partial : .nothing)
    }

    static func allSpans(_ ws: Workspace, zone: TimeZone, now: Date, around window: Range<Date>, filter: ReplayFilter = ReplayFilter()) -> [ReplaySpan] {
        func near(_ start: Date, _ end: Date) -> Bool { end >= window.lowerBound && start < window.upperBound }
        let settings = ws.profile.attention
        var result: [ReplaySpan] = []
        for plan in ws.intents where near(plan.startedAt, max(plan.deadline, plan.endedAt ?? plan.deadline)) && filter.allows(plan) {
            let title = settings.purposeTitle(plan.purposeID)
            result.append(ReplaySpan(id: "plan.\(plan.id)", lane: .phone, start: plan.startedAt, end: plan.deadline, evidence: .planned, title: title, isSchool: plan.isSchool, planID: plan.id, aliasID: plan.aliasID))
            if let ended = plan.endedAt {
                result.append(ReplaySpan(id: "use.\(plan.id)", lane: .phone, start: plan.startedAt, end: max(ended, plan.startedAt), evidence: .recorded, title: title, isSchool: plan.isSchool, planID: plan.id, aliasID: plan.aliasID,
                                         plannedEnd: plan.startedAt.addingTimeInterval(Double(plan.originalSeconds))))
            } else if plan.isActive {
                result.append(ReplaySpan(id: "use.\(plan.id)", lane: .phone, start: plan.startedAt, end: max(plan.startedAt, min(now, plan.deadline)), evidence: .openEnded, title: title, isSchool: plan.isSchool, planID: plan.id, aliasID: plan.aliasID))
            }
        }
        for stretch in SignalEngine.stretches(ws.events.filter { $0.kind.family == .signal && window.contains($0.occurredAt) }) where filter.allows(stretch) {
            let alias = ws.aliases[id: stretch.aliasID]
            result.append(ReplaySpan(id: "signal.\(stretch.eventIDs[0])", lane: .phone, start: stretch.start, end: stretch.end ?? stretch.start, evidence: stretch.end == nil ? .openEnded : .estimated,
                                     title: alias?.name ?? String(localized: "An app"), isSchool: alias?.isSchool ?? false, aliasID: stretch.aliasID))
        }
        var day = LocalDay(window.lowerBound, in: zone)
        let last = LocalDay(window.upperBound, in: zone)
        while day <= last {
            for block in ws.routines where block.happens(on: day) {
                result.append(ReplaySpan(id: "routine.\(block.id).\(day.number)", lane: .routine, start: day.date(minuteOfDay: block.startMinute, in: zone),
                                         end: (day + block.endMinute / 1440).date(minuteOfDay: block.endMinute % 1440, in: zone), evidence: .planned, title: block.title, isSchool: block.kind == .school))
            }
            day = day + 1
        }
        for task in ws.tasks where filter.allows(task) {
            if let planned = task.plannedStart {
                let end = planned.addingTimeInterval(Double(task.effortMinutes ?? 30) * 60)
                if near(planned, end) { result.append(ReplaySpan(id: "planned.\(task.id)", lane: .planned, start: planned, end: end, evidence: .planned, title: task.title, isSchool: true, taskID: task.id)) }
            }
        }
        for block in ws.workBlocks {
            guard let task = ws.tasks[id: block.taskID], filter.allows(task) else { continue }
            for (index, span) in SchoolEngine.spans(block, now: now).enumerated() where near(span.start, span.end) {
                result.append(ReplaySpan(id: "work.\(block.id).\(index)", lane: .work, start: span.start, end: span.end, evidence: .recorded, title: task.title, isSchool: true, taskID: task.id))
            }
        }
        return result
    }

    static func allMarks(_ ws: Workspace, zone: TimeZone, filter: ReplayFilter = ReplayFilter()) -> [ReplayMark] {
        var result: [ReplayMark] = []
        for task in ws.tasks where filter.allows(task) {
            if let due = task.due {
                let shown = due.instant ?? due.day.start(in: zone)
                result.append(ReplayMark(id: "due.\(task.id)", kind: .due, at: shown, precision: due.instant == nil ? .day : .minute, title: task.title, taskID: task.id))
            }
            for change in task.changes {
                guard let at = change.at, let kind = ReplayMark.Kind(change.kind) else { continue }
                result.append(ReplayMark(id: "change.\(change.id)", kind: kind, at: at, precision: change.precision, title: task.title, taskID: task.id))
            }
        }
        for plan in ws.intents where filter.allows(plan) {
            if let answered = plan.reminder.respondedAt { result.append(ReplayMark(id: "answer.\(plan.id)", kind: .answered, at: answered, precision: .second, title: ws.profile.attention.purposeTitle(plan.purposeID), planID: plan.id)) }
        }
        return result
    }

    // MARK: Arithmetic

    /// Joins overlapping stretches so the same minute is never counted twice.
    static func union(_ spans: [(start: Date, end: Date)]) -> [(start: Date, end: Date)] {
        var result: [(start: Date, end: Date)] = []
        for span in spans.filter({ $0.end > $0.start }).sorted(by: { $0.start < $1.start }) {
            if let last = result.last, span.start <= last.end { result[result.count - 1].end = max(last.end, span.end) } else { result.append(span) }
        }
        return result
    }

    static func total(_ spans: [(start: Date, end: Date)]) -> Double { union(spans).reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } }

    static func clip(_ spans: [(start: Date, end: Date)], to window: Range<Date>) -> [(start: Date, end: Date)] {
        spans.compactMap { span in
            let start = max(span.start, window.lowerBound), end = min(span.end, window.upperBound)
            return end > start ? (start, end) : nil
        }
    }

    /// Phone time that has two known ends, from plans or signals.
    static func phone(_ spans: [ReplaySpan], school: Bool? = nil) -> [(start: Date, end: Date)] {
        spans.filter { $0.lane == .phone && ($0.evidence == .recorded || $0.evidence == .estimated) && (school == nil || $0.isSchool == school) }.map { ($0.start, $0.end) }
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted(), middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    /// Nearest-rank percentile, so the answer is always a value that really happened.
    static func percentile(_ share: Double, _ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return sorted[min(sorted.count - 1, max(0, Int((share * Double(sorted.count)).rounded(.up)) - 1))]
    }
}

extension ReplayMark.Kind {
    init?(_ kind: SubmissionChange.Kind) {
        switch kind {
        case .turnedIn: self = .turnedIn
        case .reclaimed: self = .reclaimed
        case .returned: self = .returned
        case .created, .editedAfterTurnIn: return nil
        }
    }
}
