import Foundation

/// Looks at what was recorded around a planned start. Describes overlap in time and never says
/// that one thing caused another.
enum SlipEngine {
    static let lookBack: Double = 30 * 60
    static let exposedFrom: Double = 10 * 60
    static let clearUpTo: Double = 2 * 60
    static let minimumPairs = 6
    static let minimumWeeks = 3

    enum Exposure: Equatable, Sendable {
        case seconds(Double)
        /// Nothing was seen, and nobody confirmed that nothing was missed.
        case unknown
        var known: Double? { if case .seconds(let value) = self { value } else { nil } }
    }

    struct Story: Equatable, Sendable {
        var task: SchoolTask
        var plannedStart: Date?
        var firstStart: Date?
        var slip: Double?
        var before: Exposure
        /// Only between the planned and the recorded start.
        var during: Exposure
        var coverage: DayCoverage
        var firstMargin: SchoolEngine.Margin
        var currentMargin: SchoolEngine.Margin
        var worked: Double
        var spans: [ReplaySpan]
        var marks: [ReplayMark]
        var asksAboutElsewhere: Bool
    }

    static func story(_ task: SchoolTask, _ ws: Workspace, zone: TimeZone, now: ClockReading) -> Story {
        let blocks = ws.workBlocks.filter { $0.taskID == task.id }
        let first = SchoolEngine.firstStart(task, blocks: blocks), slip = SchoolEngine.startSlip(task, blocks: blocks)
        let anchor = task.plannedStart ?? first ?? task.currentSubmission?.at ?? task.due?.instant ?? now.wall
        let last = [first, task.firstTurnIn?.at, task.currentSubmission?.at, task.due?.instant, blocks.flatMap { SchoolEngine.spans($0, now: now.wall) }.map(\.end).max()].compactMap { $0 }.max() ?? anchor
        let window = anchor.addingTimeInterval(-3 * 3600)..<max(last, anchor).addingTimeInterval(3600)
        let spans = ReplayEngine.allSpans(ws, zone: zone, now: now.wall, around: window).filter { $0.end >= window.lowerBound && $0.start < window.upperBound }
        let day = LocalDay(anchor, in: zone)
        let coverage = ReplayEngine.day(day, ws, zone: zone, now: now.wall).coverage
        var before = Exposure.unknown, during = Exposure.unknown
        if let planned = task.plannedStart {
            before = exposure(spans, planned.addingTimeInterval(-lookBack)..<planned, confirmed: coverage == .confirmed)
            if let first, first > planned { during = exposure(spans, planned..<first, confirmed: coverage == .confirmed) }
        }
        return Story(task: task, plannedStart: task.plannedStart, firstStart: first, slip: slip, before: before, during: during, coverage: coverage,
                     firstMargin: margin(task, task.firstTurnIn), currentMargin: margin(task, task.currentSubmission),
                     worked: SchoolEngine.worked(blocks, now: now), spans: spans.sorted { ($0.start, $0.id) < ($1.start, $1.id) },
                     marks: ReplayEngine.allMarks(ws, zone: zone).filter { $0.taskID == task.id && window.contains($0.at) }.sorted { $0.at < $1.at },
                     asksAboutElsewhere: (slip ?? 0) > 60 && task.startedElsewhere == nil)
    }

    static func margin(_ task: SchoolTask, _ change: SubmissionChange?) -> SchoolEngine.Margin {
        SchoolEngine.margin(change, due: change?.at.flatMap(task.effectiveDue(at:)) ?? task.due)
    }

    /// Phone time not marked as school, inside the window. Overlaps count once.
    static func exposure(_ spans: [ReplaySpan], _ window: Range<Date>, confirmed: Bool) -> Exposure {
        let seen = ReplayEngine.clip(ReplayEngine.phone(spans, school: false), to: window)
        if seen.isEmpty { return confirmed ? .seconds(0) : .unknown }
        return .seconds(ReplayEngine.total(seen))
    }

    // MARK: Similar days

    struct Observation: Equatable, Sendable, Identifiable {
        var taskID: UUID
        var day: LocalDay
        var exposure: Double
        var slip: Double
        var course: String
        var effort: Int
        var isSchoolDay: Bool
        var hasPractice: Bool
        var isDueSoon: Bool
        var id: Int { day.number }
    }

    struct Pair: Equatable, Sendable, Identifiable {
        var exposed: Observation
        var clear: Observation
        var id: Int { exposed.day.number }
        /// How much later the start was on the day with more phone time.
        var difference: Double { exposed.slip - clear.slip }
        var isOpposite: Bool { difference <= 0 }
        var shared: [String] {
            var list: [String] = []
            if !exposed.course.isEmpty, exposed.course == clear.course { list.append(exposed.course) }
            if exposed.hasPractice && clear.hasPractice { list.append(String(localized: "practice day")) }
            list.append(exposed.isSchoolDay ? String(localized: "school day") : String(localized: "no school"))
            return list
        }
    }

    struct Comparison: Equatable, Sendable {
        var pairs: [Pair] = []
        var unmatched: [Observation] = []
        /// Between two and ten minutes. Listed, never compared.
        var between: [Observation] = []
        var daysWithoutCoverage = 0
        var daysWithoutStart = 0
        var weeks: Int { Set(pairs.flatMap { [$0.exposed.day, $0.clear.day] }.map { $0.weekStart(startingOn: .monday) }).count }
        var isReady: Bool { pairs.count >= SlipEngine.minimumPairs && weeks >= SlipEngine.minimumWeeks }
        var medianExposed: Double? { ReplayEngine.median(pairs.map(\.exposed.slip)) }
        var medianClear: Double? { ReplayEngine.median(pairs.map(\.clear.slip)) }
        var medianDifference: Double? { ReplayEngine.median(pairs.map(\.difference)) }
        var opposites: [Pair] { pairs.filter(\.isOpposite) }
        /// A tidy headline needs enough pairs and most of them pointing the same way.
        var pointsOneWay: Bool { isReady && (medianDifference ?? 0) > 60 && Double(opposites.count) <= Double(pairs.count) / 3 }
    }

    /// One question, fixed in advance: on days with at least ten minutes of other phone time in the
    /// half hour before a planned start, was the recorded start later than on similar days with
    /// almost none?
    static func compare(_ ws: Workspace, zone: TimeZone, now: ClockReading, last days: Int = 120) -> Comparison {
        let today = LocalDay(now.wall, in: zone)
        var result = Comparison(), seen: Set<LocalDay> = [], exposed: [Observation] = [], clear: [Observation] = []
        let candidates = ws.tasks.filter { $0.plannedStart != nil }.sorted { ($0.plannedStart ?? .distantPast, $0.id.uuidString) < ($1.plannedStart ?? .distantPast, $1.id.uuidString) }
        for task in candidates {
            guard let planned = task.plannedStart, planned <= now.wall else { continue }
            let day = LocalDay(planned, in: zone)
            // One observation per day, so a busy evening can't outvote a quiet one.
            guard today - day <= days, !seen.contains(day) else { continue }
            guard let slip = SchoolEngine.startSlip(task, blocks: ws.workBlocks) else { result.daysWithoutStart += 1; continue }
            seen.insert(day)
            guard ws.events.contains(where: { $0.kind == .coverageConfirmed && $0.day == day }) else { result.daysWithoutCoverage += 1; continue }
            let window = planned.addingTimeInterval(-lookBack)..<planned
            guard let seconds = exposure(ReplayEngine.allSpans(ws, zone: zone, now: now.wall, around: window), window, confirmed: true).known else { continue }
            let observation = Observation(taskID: task.id, day: day, exposure: seconds, slip: slip, course: task.course, effort: effortBand(task.effortMinutes),
                                          isSchoolDay: ReplayEngine.isSchoolDay(day, ws), hasPractice: ws.routines.contains { $0.kind == .practice && $0.happens(on: day) },
                                          isDueSoon: (task.due?.day).map { $0 - day <= 1 } ?? false)
            if seconds >= exposedFrom { exposed.append(observation) } else if seconds <= clearUpTo { clear.append(observation) } else { result.between.append(observation) }
        }
        // School days only match school days and similar effort. Within those, the closest match wins.
        for day in exposed {
            let ranked = clear.enumerated().filter { $0.element.isSchoolDay == day.isSchoolDay && $0.element.effort == day.effort }
                .map { (index: $0.offset, score: closeness(day, $0.element), gap: abs($0.element.day - day.day)) }
                .sorted { ($1.score, $0.gap, $0.index) < ($0.score, $1.gap, $1.index) }
            if let best = ranked.first { result.pairs.append(Pair(exposed: day, clear: clear.remove(at: best.index))) } else { result.unmatched.append(day) }
        }
        result.unmatched += clear
        return result
    }

    static func effortBand(_ minutes: Int?) -> Int { guard let minutes else { return 0 }; return minutes <= 20 ? 1 : minutes <= 45 ? 2 : 3 }

    private static func closeness(_ a: Observation, _ b: Observation) -> Int {
        (!a.course.isEmpty && a.course == b.course ? 4 : 0) + (a.hasPractice == b.hasPractice ? 2 : 0) + (a.isDueSoon == b.isDueSoon ? 1 : 0)
    }
}
