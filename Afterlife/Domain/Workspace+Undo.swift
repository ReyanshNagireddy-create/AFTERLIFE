import Foundation

extension Workspace {
    /// Puts back only the records that differ between `before` and `after`, leaving anything
    /// that changed since then alone.
    mutating func undo(from after: Workspace, to before: Workspace) {
        if before.profile != after.profile { profile = before.profile }
        Self.restore(before.goals, after.goals, &goals)
        Self.restore(before.activities, after.activities, &activities)
        Self.restore(before.plan, after.plan, &plan)
        Self.restore(before.series, after.series, &series)
        Self.restore(before.sessions, after.sessions, &sessions)
        Self.restore(before.reflections, after.reflections, &reflections)
        Self.restore(before.experiments, after.experiments, &experiments)
        Self.restore(before.assignments, after.assignments, &assignments)
        Self.restore(before.observations, after.observations, &observations)
        Self.restore(before.memories, after.memories, &memories)
        Self.restore(before.assets, after.assets, &assets)
        Self.restore(before.capsules, after.capsules, &capsules)
        Self.restore(before.weekNotes, after.weekNotes, &weekNotes)
        Self.restore(before.milestones, after.milestones, &milestones)
        Self.restore(before.scenarios, after.scenarios, &scenarios)
        Self.restore(before.challenges, after.challenges, &challenges)
        Self.restore(before.aliases, after.aliases, &aliases)
        Self.restore(before.intents, after.intents, &intents)
        Self.restore(before.events, after.events, &events)
        Self.restore(before.tasks, after.tasks, &tasks)
        Self.restore(before.workBlocks, after.workBlocks, &workBlocks)
        Self.restore(before.routines, after.routines, &routines)
    }

    private static func restore<T: Record>(_ before: [T], _ after: [T], _ current: inout [T]) {
        guard before != after else { return }
        let old = Dictionary(before.map { ($0.recordKey, $0) }, uniquingKeysWith: { first, _ in first })
        let new = Dictionary(after.map { ($0.recordKey, $0) }, uniquingKeysWith: { first, _ in first })
        for (key, value) in old where new[key] != value { current.upsert(value) }
        current.removeAll { new[$0.recordKey] != nil && old[$0.recordKey] == nil }
    }
}

enum PlanRoller {
    static let daysAhead = 7

    /// Creates the coming week's items for repeating plans. Existing items, including ones the
    /// person removed for a day, are left alone.
    static func roll(_ workspace: inout Workspace, today: LocalDay, now: Date) {
        for series in workspace.series {
            let existing = Set(workspace.plan.filter { $0.seriesID == series.id }.map(\.day))
            for offset in 0..<daysAhead {
                let day = today + offset
                guard day >= series.firstDay, day <= (series.lastDay ?? day), series.weekdays.contains(day.weekday),
                      !existing.contains(day) else { continue }
                var item = PlanItem(day: day, minuteOfDay: series.minuteOfDay, activity: series.activity,
                                    order: (workspace.plan(on: day).map(\.order).max() ?? -1) + 1, now: now)
                item.seriesID = series.id
                item.reminder = series.reminder
                workspace.plan.append(item)
            }
        }
    }
}
