import Foundation

struct Projection: Equatable, Sendable {
    struct Point: Identifiable, Equatable, Sendable {
        var week: Int
        var minutes: Double
        var id: Int { week }
    }
    var sessions: Int
    var scheduledMinutes: Int
    var adjustedMinutes: Double
    var points: [Point]
    var lastDay: LocalDay
}

/// Plain arithmetic. Projections are never mixed into logged totals.
enum FutureEngine {
    static let horizons = [4, 12, 26, 52]

    static func project(_ plan: ScenarioPlan) -> Projection {
        let weeks = max(1, plan.weeks)
        let minutes = max(0, plan.minutes)
        let share = min(1, max(0, plan.followThrough))
        let perWeek = (0..<weeks).map { week -> Int in
            guard !plan.weekdays.isEmpty else { return max(0, plan.sessionsPerWeek) }
            let start = plan.startDay + week * 7
            return DayRange(start, start + 6).days.filter { plan.weekdays.contains($0.weekday) }.count
        }
        var total = 0
        var points = [Projection.Point(week: 0, minutes: 0)]
        for (index, count) in perWeek.enumerated() {
            total += count
            points.append(.init(week: index + 1, minutes: Double(total * minutes) * share))
        }
        return Projection(sessions: total, scheduledMinutes: total * minutes,
                          adjustedMinutes: Double(total * minutes) * share, points: points,
                          lastDay: plan.startDay + weeks * 7 - 1)
    }

    /// Eligible dates in an exact range. Counts days, so clock changes cannot add or drop one.
    static func eligibleDates(in range: DayRange, weekdays: Set<Weekday>) -> Int {
        range.days.filter { weekdays.contains($0.weekday) }.count
    }
}

struct MilestoneProgress: Identifiable, Equatable, Sendable {
    var milestone: Milestone
    var current: Int
    var target: Int
    var evidence: [UUID]
    var id: UUID { milestone.id }
    var isMet: Bool { milestone.rule == .personal ? milestone.confirmedAt != nil : current >= target }
}

enum SkillEngine {
    static func progress(_ workspace: Workspace, goalID: UUID) -> [MilestoneProgress] {
        let sessions = workspace.sessions.filter { $0.isMoment && $0.activity.goalID == goalID }
        return workspace.milestones.filter { $0.goalID == goalID }.sorted { $0.order < $1.order }.map { milestone in
            switch milestone.rule {
            case .sessions(let count, let ids):
                let matching = ids.isEmpty ? sessions : sessions.filter { ids.contains($0.activity.activityID ?? "") }
                return .init(milestone: milestone, current: matching.count, target: count, evidence: matching.map(\.id))
            case .minutes(let target):
                return .init(milestone: milestone, current: sessions.reduce(0) { $0 + ($1.confirmedSeconds ?? 0) } / 60,
                             target: target, evidence: sessions.map(\.id))
            case .memories(let target):
                let matching = workspace.memories.filter { $0.goalID == goalID }
                return .init(milestone: milestone, current: matching.count, target: target, evidence: matching.map(\.id))
            case .personal:
                return .init(milestone: milestone, current: milestone.confirmedAt == nil ? 0 : 1, target: 1, evidence: [])
            }
        }
    }

    /// A starting path the person can edit freely.
    static func starterPath(for goal: Goal, now: Date) -> [Milestone] {
        let photo = (goal.title + goal.firstAction).localizedCaseInsensitiveContains("photo")
        let rows: [(String, MilestoneRule)]
        if photo {
            rows = [(String(localized: "Pick a theme"), .personal),
                    (String(localized: "Complete three photo walks"), .sessions(count: 3, activityIDs: ["catalog.create.photowalk"])),
                    (String(localized: "Save five photos you like"), .memories(5)),
                    (String(localized: "Assemble a collection"), .personal)]
        } else {
            switch goal.area {
            case .study:
                rows = [(String(localized: "Choose one topic to know well"), .personal),
                        (String(localized: "Complete five study sessions"), .sessions(count: 5, activityIDs: [])),
                        (String(localized: "Spend two hours on it"), .minutes(120)),
                        (String(localized: "Explain it to someone"), .personal)]
            case .create:
                rows = [(String(localized: "Pick a theme"), .personal),
                        (String(localized: "Make something five times"), .sessions(count: 5, activityIDs: [])),
                        (String(localized: "Save three results you like"), .memories(3)),
                        (String(localized: "Finish one piece"), .personal)]
            case .move:
                rows = [(String(localized: "Move three times"), .sessions(count: 3, activityIDs: [])),
                        (String(localized: "Find a route or routine you enjoy"), .personal),
                        (String(localized: "Move ten times"), .sessions(count: 10, activityIDs: []))]
            case .build:
                rows = [(String(localized: "Describe what you want to build"), .personal),
                        (String(localized: "Complete five build sessions"), .sessions(count: 5, activityIDs: [])),
                        (String(localized: "Get one part working"), .personal),
                        (String(localized: "Show it to someone"), .personal)]
            case .friends:
                rows = [(String(localized: "Make time for someone three times"), .sessions(count: 3, activityIDs: [])),
                        (String(localized: "Save a moment together"), .memories(1)),
                        (String(localized: "Start a small tradition"), .personal)]
            case .rest:
                rows = [(String(localized: "Rest on purpose three times"), .sessions(count: 3, activityIDs: [])),
                        (String(localized: "Notice what restores you"), .personal)]
            case .custom:
                rows = [(String(localized: "Take the first step"), .sessions(count: 1, activityIDs: [])),
                        (String(localized: "Come back five times"), .sessions(count: 5, activityIDs: [])),
                        (String(localized: "Reach something you’re proud of"), .personal)]
            }
        }
        return rows.enumerated().map { index, row in
            Milestone(createdAt: now, modifiedAt: now, goalID: goal.id, title: row.0, order: index, rule: row.1)
        }
    }

    /// Achievements are derived from records, so correcting a record corrects them too.
    static func achievements(_ workspace: Workspace) -> [AchievementKind: Bool] {
        let weeks = Dictionary(grouping: workspace.sessions.filter(\.isMoment)) {
            $0.day.weekStart(startingOn: workspace.profile.weekStart)
        }
        let chosen = workspace.milestones[id: workspace.profile.chosenMilestoneID]
        return [
            .firstReflection: !workspace.reflections.isEmpty || workspace.sessions.contains { $0.isConfirmed && $0.rating != nil },
            .firstExperiment: workspace.experiments.contains { experiment in
                (experiment.status == .ended || experiment.status == .archived)
                    && workspace.observations.contains { $0.experimentID == experiment.id && $0.value != nil }
            },
            .threeActivities: weeks.values.contains { Set($0.map(\.activity.title)).count >= 3 },
            .firstMemory: !workspace.memories.isEmpty,
            .chosenMilestone: chosen.map { milestone in
                progress(workspace, goalID: milestone.goalID).first { $0.id == milestone.id }?.isMet ?? false
            } ?? false
        ]
    }
}
