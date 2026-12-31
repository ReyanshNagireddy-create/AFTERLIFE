import Foundation

enum DayState: Equatable, Sendable {
    /// Before the first record. Not zero.
    case beforeStart
    /// In use, but nothing was written down. Unknown, not zero.
    case noRecords
    /// Something was recorded and it adds up to no minutes.
    case zero
    case recorded
    case inProgress
    case upcoming
}

struct DaySummary: Identifiable, Equatable, Sendable {
    var day: LocalDay
    var state: DayState
    var secondsByArea: [Area: Int]
    var moments: Int
    var id: Int { day.number }
    var seconds: Int { secondsByArea.values.reduce(0, +) }
}

struct GoalTotal: Identifiable, Equatable, Sendable {
    var goalID: UUID?
    var title: String
    var area: Area
    var seconds: Int
    var moments: Int
    var id: String { goalID?.uuidString ?? "area." + area.rawValue }
}

struct WeekTotal: Identifiable, Equatable, Sendable {
    var weekStart: LocalDay
    var seconds: Int
    var moments: Int
    /// Days of the week that fall inside the chosen range.
    var daysCovered: Int
    var hasRecords: Bool
    var id: Int { weekStart.number }
    var isPartial: Bool { daysCovered < 7 }
}

struct InsightsSummary: Equatable, Sendable {
    var range: DayRange
    var days: [DaySummary]
    var goals: [GoalTotal]
    var weeks: [WeekTotal]
    var seconds: Int
    var moments: Int
    var rated: Int
    var headline: String
    var usage: [UsagePurpose: Int]
    var usageDays: Int
    var knownDays: Int { days.filter { $0.state == .recorded || $0.state == .zero }.count }
    var unknownDays: Int { days.filter { $0.state == .noRecords }.count }
}

enum InsightsEngine {
    static func summarize(_ workspace: Workspace, range: DayRange, today: LocalDay) -> InsightsSummary {
        let sessions = workspace.sessions.filter { $0.isConfirmed && range.contains($0.day) }
        let reflections = workspace.reflections.filter { range.contains($0.day) }
        let first = workspace.firstRecordedDay
        let byDay = Dictionary(grouping: sessions, by: \.day)
        let reflectionDays = Set(reflections.map(\.day))

        let days = range.days.map { day -> DaySummary in
            let list = byDay[day] ?? []
            var areas: [Area: Int] = [:]
            for session in list { areas[session.activity.area, default: 0] += session.confirmedSeconds ?? 0 }
            let total = areas.values.reduce(0, +)
            let state: DayState
            if day > today { state = .upcoming }
            else if total > 0 { state = .recorded }
            else if day == today { state = .inProgress }
            else if !list.isEmpty || reflectionDays.contains(day) { state = .zero }
            else if first == nil || day < first! { state = .beforeStart }
            else { state = .noRecords }
            return DaySummary(day: day, state: state, secondsByArea: areas.filter { $0.value > 0 },
                              moments: list.filter(\.isMoment).count)
        }

        var goals: [String: GoalTotal] = [:]
        for session in sessions where session.isMoment {
            let goal = workspace.goals[id: session.activity.goalID]
            var entry = GoalTotal(goalID: goal?.id, title: goal?.title ?? session.activity.area.title,
                                  area: goal?.area ?? session.activity.area, seconds: 0, moments: 0)
            entry = goals[entry.id] ?? entry
            entry.seconds += session.confirmedSeconds ?? 0
            entry.moments += 1
            goals[entry.id] = entry
        }

        let weekStart = workspace.profile.weekStart
        let weeks = Dictionary(grouping: days) { $0.day.weekStart(startingOn: weekStart) }.map { start, list in
            WeekTotal(weekStart: start, seconds: list.reduce(0) { $0 + $1.seconds },
                      moments: list.reduce(0) { $0 + $1.moments }, daysCovered: list.count,
                      hasRecords: list.contains { $0.state == .recorded || $0.state == .zero })
        }.sorted { $0.weekStart < $1.weekStart }

        let moments = sessions.filter(\.isMoment)
        var usage: [UsagePurpose: Int] = [:]
        for reflection in reflections { usage[reflection.purpose, default: 0] += reflection.seconds }

        return InsightsSummary(
            range: range, days: days,
            goals: goals.values.sorted { ($1.seconds, $0.title) < ($0.seconds, $1.title) }, weeks: weeks,
            seconds: moments.reduce(0) { $0 + ($1.confirmedSeconds ?? 0) }, moments: moments.count,
            rated: moments.filter { $0.rating != nil }.count,
            headline: headline(moments), usage: usage, usageDays: reflectionDays.count)
    }

    /// One factual observation. Says nothing about causes.
    static func headline(_ moments: [SessionRecord]) -> String {
        guard !moments.isEmpty else { return String(localized: "Nothing recorded in this range yet.") }
        if let top = mostRepeated(moments), top.count >= 2 {
            let title = top[0].activity.title
            let count = top.count
            let worth = top.filter { $0.rating == .yes }.count
            if worth >= 2 {
                return String(localized: "You came back to “\(title)” \(count) times and marked it worth your time \(worth) times.")
            }
            return String(localized: "You came back to “\(title)” \(count) times.")
        }
        guard let longest = moments.max(by: { $0.credit < $1.credit }) else { return "" }
        let length = Phrase.duration(longest.credit)
        return String(localized: "Your longest moment was \(length) of “\(longest.activity.title)”.")
    }

    /// The activity that came up most often. Ties go to the longer total, then the title.
    static func mostRepeated(_ moments: [SessionRecord]) -> [SessionRecord]? {
        var best: [SessionRecord]?
        for (title, list) in Dictionary(grouping: moments, by: \.activity.title) {
            guard let current = best else { best = list; continue }
            let mine = list.reduce(0) { $0 + $1.credit }
            let theirs = current.reduce(0) { $0 + $1.credit }
            if list.count != current.count { if list.count > current.count { best = list } }
            else if mine != theirs { if mine > theirs { best = list } }
            else if title < current[0].activity.title { best = list }
        }
        return best
    }

    // MARK: Opportunity cost

    struct Opportunity: Equatable, Sendable {
        var unplannedSeconds: Int
        var title: String
        var minutes: Int
        var times: Int
    }

    /// Uses only time the person marked as unplanned, compared with something from their goals.
    static func opportunity(_ workspace: Workspace, range: DayRange) -> Opportunity? {
        let unplanned = workspace.reflections
            .filter { $0.purpose == .unplanned && range.contains($0.day) }.reduce(0) { $0 + $1.seconds }
        guard unplanned >= 300 else { return nil }
        let goals = workspace.activeGoals
        var pick: ActivityItem?
        var bestMatch = -1.0
        for activity in Catalog.resolved(with: workspace.activities) {
            guard !activity.isHidden, activity.suggestedMinutes * 60 <= unplanned else { continue }
            let match = Recommender.goalMatch(activity, goals: goals).value
            if match > bestMatch || (match == bestMatch && activity.id < (pick?.id ?? "")) {
                pick = activity
                bestMatch = match
            }
        }
        guard let pick else { return nil }
        return Opportunity(unplannedSeconds: unplanned, title: pick.title, minutes: pick.suggestedMinutes,
                           times: unplanned / (pick.suggestedMinutes * 60))
    }
}

// MARK: - Patterns

enum PatternKind: String, CaseIterable, Sendable, Identifiable {
    case earlierLater, shortLong, plannedSpontaneous
    var id: String { rawValue }
}

struct PatternFinding: Identifiable, Equatable, Sendable {
    struct Side: Equatable, Sendable {
        var name: String
        var days: Int
        var weeks: Int
        var share: Double
    }
    var kind: PatternKind
    var area: Area?
    var first: Side
    var second: Side
    var range: DayRange
    var id: String { kind.rawValue + (area?.rawValue ?? "") }
    var points: Double { (second.share - first.share) * 100 }
}

/// A short fixed list of comparisons. Nothing is searched for.
enum PatternEngine {
    static let minimumDays = 6
    static let minimumWeeks = 3
    static let windowDays = 84

    static func findings(_ workspace: Workspace, today: LocalDay) -> [PatternFinding] {
        let range = DayRange(today - (windowDays - 1), today)
        let rated = workspace.sessions.filter { $0.isMoment && range.contains($0.day) && ($0.rating == .yes || $0.rating == .no) }
        let topArea = Dictionary(grouping: rated, by: \.activity.area)
            .max { ($0.value.count, $1.key.rawValue) < ($1.value.count, $0.key.rawValue) }?.key
        return PatternKind.allCases.compactMap { kind in
            // Like with like first; everything together only when one area is too small.
            if let topArea, let finding = compare(kind, rated.filter { $0.activity.area == topArea }, topArea, range, workspace) { return finding }
            return compare(kind, rated, nil, range, workspace)
        }.filter { !workspace.profile.dismissedPatterns.contains($0.id) }
    }

    private static func compare(_ kind: PatternKind, _ sessions: [SessionRecord], _ area: Area?,
                                _ range: DayRange, _ workspace: Workspace) -> PatternFinding? {
        let pool = kind == .earlierLater ? sessions.filter { $0.planItemID != nil } : sessions
        let first = pool.filter { belongsToFirst($0, kind) }
        let second = pool.filter { !belongsToFirst($0, kind) }
        let names = names(kind)
        guard let x = side(names.0, first, workspace.profile.weekStart),
              let y = side(names.1, second, workspace.profile.weekStart) else { return nil }
        return PatternFinding(kind: kind, area: area, first: x, second: y, range: range)
    }

    private static func belongsToFirst(_ session: SessionRecord, _ kind: PatternKind) -> Bool {
        switch kind {
        case .earlierLater: session.dayPart == .morning || session.dayPart == .afternoon
        case .shortLong: (session.confirmedSeconds ?? 0) <= 15 * 60
        case .plannedSpontaneous: session.planItemID != nil
        }
    }

    private static func names(_ kind: PatternKind) -> (String, String) {
        switch kind {
        case .earlierLater: (String(localized: "Planned before 5 pm"), String(localized: "Planned after 5 pm"))
        case .shortLong: (String(localized: "15 minutes or less"), String(localized: "Longer than 15 minutes"))
        case .plannedSpontaneous: (String(localized: "Planned ahead"), String(localized: "Decided on the spot"))
        }
    }

    /// One value per day: the share of that day's ratings that were "worth it".
    private static func side(_ name: String, _ sessions: [SessionRecord], _ weekStart: Weekday) -> PatternFinding.Side? {
        let days = Dictionary(grouping: sessions, by: \.day).mapValues { list in
            Double(list.filter { $0.rating == .yes }.count) / Double(list.count)
        }
        let weeks = Set(days.keys.map { $0.weekStart(startingOn: weekStart) }).count
        guard days.count >= minimumDays, weeks >= minimumWeeks else { return nil }
        let share = days.keys.sorted().reduce(0) { $0 + days[$1]! } / Double(days.count)
        return .init(name: name, days: days.count, weeks: weeks, share: share)
    }
}
