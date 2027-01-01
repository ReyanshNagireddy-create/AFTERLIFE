import Foundation

enum ExperimentEngine {
    static let minimumPerCondition = 5
    static let minimumCoverage = 0.7
    static let startWindowMinutes = 15

    // MARK: Schedule

    /// The next `count` eligible days on or after `start`.
    static func eligibleDays(from start: LocalDay, weekdays: Set<Weekday>, count: Int) -> [LocalDay] {
        guard !weekdays.isEmpty, count > 0 else { return [] }
        var days: [LocalDay] = []
        var day = start
        while days.count < count {
            if weekdays.contains(day.weekday) { days.append(day) }
            day = day + 1
        }
        return days
    }

    /// Pairs the same weekday across weeks and randomizes the order inside each pair, so neither
    /// routine is stuck with Mondays. Leftover days are paired in date order and balanced too.
    static func schedule(experimentID: UUID, days: [LocalDay], design: TrialDesign, seed: UInt64,
                         now: Date) -> [TrialAssignment] {
        let days = days.sorted()
        var conditions: [LocalDay: TrialCondition] = [:]
        switch design {
        case .beforeAfter:
            for (index, day) in days.enumerated() { conditions[day] = index < (days.count + 1) / 2 ? .a : .b }
        case .randomizedPairs:
            var generator = SeededGenerator(seed: seed)
            var leftovers: [LocalDay] = []
            func assign(_ first: LocalDay, _ second: LocalDay) {
                let condition: TrialCondition = Bool.random(using: &generator) ? .a : .b
                conditions[first] = condition
                conditions[second] = condition.other
            }
            for weekday in Weekday.allCases {
                let matching = days.filter { $0.weekday == weekday }
                for index in stride(from: 0, to: matching.count - 1, by: 2) { assign(matching[index], matching[index + 1]) }
                if matching.count % 2 == 1, let last = matching.last { leftovers.append(last) }
            }
            leftovers.sort()
            for index in stride(from: 0, to: leftovers.count - 1, by: 2) { assign(leftovers[index], leftovers[index + 1]) }
            if leftovers.count % 2 == 1, let last = leftovers.last { conditions[last] = Bool.random(using: &generator) ? .a : .b }
        }
        return days.enumerated().map { index, day in
            TrialAssignment(createdAt: now, modifiedAt: now, experimentID: experimentID, index: index,
                            day: day, condition: conditions[day] ?? .a, originalDay: day)
        }
    }

    /// After a pause, unobserved slots from the pause onward move to later eligible days in the
    /// same order. Recorded days and earlier missed days stay where they were.
    static func resume(_ assignments: [TrialAssignment], observed: Set<UUID>, pausedOn: LocalDay,
                       resumeOn: LocalDay, weekdays: Set<Weekday>) -> [TrialAssignment] {
        let moving = assignments.filter { $0.day >= pausedOn && !observed.contains($0.id) }.sorted { $0.day < $1.day }
        let taken = Set(assignments.filter { slot in !moving.contains { $0.id == slot.id } }.map(\.day))
        var free = eligibleDays(from: max(pausedOn, resumeOn), weekdays: weekdays, count: moving.count + taken.count)
            .filter { !taken.contains($0) }[...]
        var result = assignments
        for slot in moving {
            guard let day = free.popFirst(), let index = result.firstIndex(where: { $0.id == slot.id }) else { continue }
            result[index].day = day
            if day != slot.day { result[index].plannedMinute = nil }
        }
        return result
    }

    // MARK: Outcome from a real session

    /// Whether a session began close enough to the time chosen beforehand.
    static func startedInWindow(_ session: SessionRecord, assignment: TrialAssignment, within window: Int = startWindowMinutes) -> Bool? {
        guard let minute = assignment.plannedMinute, session.day == assignment.day else { return nil }
        let zone = TimeZone(identifier: session.timeZoneID) ?? .current
        let planned = assignment.day.date(minuteOfDay: minute, in: zone)
        return abs(session.startedAt.timeIntervalSince(planned)) <= Double(window * 60)
    }

    // MARK: Results

    struct Arm: Equatable, Sendable {
        var planned = 0
        var values: [Double] = []
        var notFollowed = 0
        var recorded: Int { values.count }
        var missing: Int { planned - recorded }
        var successes: Int { values.filter { $0 >= 0.5 }.count }
        var rate: Double? { values.isEmpty ? nil : Double(successes) / Double(values.count) }
        var median: Double? {
            guard !values.isEmpty else { return nil }
            let sorted = values.sorted()
            let middle = sorted.count / 2
            return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
        }
    }

    struct Result: Equatable, Sendable {
        var metric: TrialMetric
        var a: Arm
        var b: Arm
        var missingDays: [LocalDay]
        var planned: Int { a.planned + b.planned }
        var recorded: Int { a.recorded + b.recorded }

        /// B minus A: percentage points for yes/no outcomes, units for numeric ones.
        var difference: Double? {
            if metric.isBinary {
                guard let x = a.rate, let y = b.rate else { return nil }
                return (y - x) * 100
            }
            guard let x = a.median, let y = b.median else { return nil }
            return y - x
        }

        var hasEnough: Bool {
            a.recorded >= ExperimentEngine.minimumPerCondition && b.recorded >= ExperimentEngine.minimumPerCondition
                && planned > 0 && Double(recorded) / Double(planned) >= ExperimentEngine.minimumCoverage
        }
    }

    static func analyze(_ experiment: Experiment, assignments: [TrialAssignment],
                        observations: [TrialObservation]) -> Result {
        let byAssignment = Dictionary(observations.map { ($0.assignmentID, $0) }, uniquingKeysWith: { _, last in last })
        var arms: [TrialCondition: Arm] = [.a: Arm(), .b: Arm()]
        var missing: [LocalDay] = []
        for assignment in assignments.sorted(by: { $0.day < $1.day }) {
            var arm = arms[assignment.condition] ?? Arm()
            arm.planned += 1
            if let observation = byAssignment[assignment.id], let value = observation.value, value.isFinite {
                arm.values.append(value)
                if let adherence = observation.adherence, adherence != .followed { arm.notFollowed += 1 }
            } else {
                missing.append(assignment.day)
            }
            arms[assignment.condition] = arm
        }
        return Result(metric: experiment.metric, a: arms[.a] ?? Arm(), b: arms[.b] ?? Arm(), missingDays: missing)
    }

    static func isComplete(_ assignments: [TrialAssignment], observed: Set<UUID>, today: LocalDay) -> Bool {
        !assignments.isEmpty && assignments.allSatisfy { $0.day < today || observed.contains($0.id) }
    }
}

struct ExperimentTemplate: Identifiable, Sendable {
    var id: String
    var question: String
    var routineA: String
    var routineB: String
    var metric: TrialMetric
    var outcomeQuestion: String
    var usefulDifference: Double
    var symbol: String
    var minutesA: Int?
    var minutesB: Int?

    static let all: [ExperimentTemplate] = [
        .init(id: "setup", question: String(localized: "Does a two-minute setup help me start?"),
              routineA: String(localized: "Start the way you usually do"),
              routineB: String(localized: "Spend two minutes getting your materials ready first"),
              metric: .startedWithin15, outcomeQuestion: String(localized: "Did you start within 15 minutes of the time you picked?"),
              usefulDifference: 20, symbol: "tray.full"),
        .init(id: "short", question: String(localized: "Do shorter practice blocks feel more worthwhile?"),
              routineA: String(localized: "One 30-minute block"), routineB: String(localized: "One 10-minute block"),
              metric: .feltWorthwhile, outcomeQuestion: String(localized: "Was it worth your time?"),
              usefulDifference: 20, symbol: "timer", minutesA: 30, minutesB: 10),
        .init(id: "written", question: String(localized: "Does starting with a written first step help?"),
              routineA: String(localized: "Start without writing anything down"),
              routineB: String(localized: "Write your first step, then start"),
              metric: .startedWithin15, outcomeQuestion: String(localized: "Did you start within 15 minutes of the time you picked?"),
              usefulDifference: 20, symbol: "pencil.line"),
        .init(id: "phonefree", question: String(localized: "Does a phone-free first 15 minutes after school help me start my plan?"),
              routineA: String(localized: "Your usual first 15 minutes"),
              routineB: String(localized: "Put your phone in another room for the first 15 minutes"),
              metric: .startedWithin15, outcomeQuestion: String(localized: "Did you start your plan within 15 minutes of the time you picked?"),
              usefulDifference: 20, symbol: "house"),
        .init(id: replyFirst, question: String(localized: "Does a five-minute reply plan before homework help me start on time?"),
              routineA: String(localized: "Your usual routine before homework"),
              routineB: String(localized: "Start a five-minute “Reply to someone” plan before homework"),
              metric: .startedWithin10, outcomeQuestion: String(localized: "Did you start within 10 minutes of the time you planned?"),
              usefulDifference: 20, symbol: "bubble.left"),
        .init(id: cueTrial, question: String(localized: "Is a bell more helpful to me than a silent reminder?"),
              routineA: String(localized: "A silent banner when time is up"),
              routineB: String(localized: "A short bell when time is up"),
              metric: .yesNo, outcomeQuestion: String(localized: "Was today’s reminder helpful?"),
              usefulDifference: 20, symbol: "bell")
    ]

    static let replyFirst = "replyFirst", cueTrial = "cue"
}
