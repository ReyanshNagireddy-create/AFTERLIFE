import Foundation

extension Workspace {
    var activeIntent: IntentPlan? { intents.last { $0.isActive } }
    func intents(on day: LocalDay) -> [IntentPlan] { intents.filter { $0.day == day } }
    var openWork: WorkBlock? { workBlocks.last { $0.isOpen } }
    func work(for taskID: UUID) -> [WorkBlock] { workBlocks.filter { $0.taskID == taskID } }

    /// Removes attention records older than the chosen limit. Everything calculated from them is
    /// worked out again each time, so nothing derived is left behind.
    mutating func expireAttention(today: LocalDay) {
        let first = today - profile.attention.retentionDays
        guard !(intents.isEmpty && events.isEmpty && tasks.isEmpty && workBlocks.isEmpty) else { return }
        intents.removeAll { $0.day < first && !$0.isActive }
        let expired = Set(tasks.filter { task in
            guard let last = [task.due?.day, task.plannedStart.map { LocalDay($0, in: .current) }, task.assignedDay].compactMap({ $0 }).max() else { return false }
            return last < first
        }.map(\.id))
        tasks.removeAll { expired.contains($0.id) }
        workBlocks.removeAll { expired.contains($0.taskID) || (!$0.isOpen && LocalDay($0.startedAt, in: TimeZone(identifier: $0.timeZoneID) ?? .current) < first) }
        events.removeAll { $0.day < first }
    }

    /// Every attention record from one consent, for "turn off and delete".
    mutating func forget(_ scope: ConsentScope) {
        switch scope {
        case .intent:
            intents.removeAll()
            events.removeAll { $0.scope == .intent || $0.scope == .learning }
        case .automation:
            events.removeAll { $0.scope == .automation }
            for index in aliases.indices { aliases[index].sendsSignals = false }
        case .school:
            tasks.removeAll()
            workBlocks.removeAll()
            events.removeAll { $0.scope == .school }
            for index in intents.indices { intents[index].cue.context.deadline = nil }
        case .learning:
            for index in intents.indices { intents[index].helpful = nil; intents[index].ratedAt = nil; intents[index].saidTooOften = false; intents[index].isForgotten = false }
            events.removeAll { $0.scope == .learning }
        }
    }
}
