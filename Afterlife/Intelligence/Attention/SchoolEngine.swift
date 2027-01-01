import Foundation

enum TaskState: String, Sendable, CaseIterable {
    case planned, dueSoon, submitted, submittedLate, takenBack, pastDue, unclear
}

extension SchoolTask {
    var datedChanges: [SubmissionChange] { changes.filter { $0.at != nil }.sorted { ($0.at ?? .distantPast) < ($1.at ?? .distantPast) } }
    var turnIns: [SubmissionChange] { datedChanges.filter { $0.kind == .turnedIn } }
    var firstTurnIn: SubmissionChange? { turnIns.first }

    /// The turn-in that currently stands. Taking work back cancels the ones before it; a teacher
    /// returning it does not.
    var currentSubmission: SubmissionChange? {
        if let undated = changes.last(where: { $0.at == nil }), datedChanges.isEmpty { return undated.kind == .turnedIn ? undated : nil }
        var standing: SubmissionChange?
        for change in datedChanges {
            switch change.kind {
            case .turnedIn: standing = change
            case .reclaimed: standing = nil
            case .created, .returned, .editedAfterTurnIn: break
            }
        }
        return standing
    }

    var wasTakenBack: Bool { currentSubmission == nil && changes.contains { $0.kind == .reclaimed } }
    var isReturned: Bool { datedChanges.last?.kind == .returned }

    /// The deadline that applied when work was turned in: the newest version seen by then.
    func effectiveDue(at moment: Date) -> DueMoment? {
        let seen = dueHistory.filter { $0.observedAt <= moment }
        return seen.last?.due ?? dueHistory.first?.due ?? due
    }

    /// True when the deadline changed around a turn-in, so more than one margin could be right.
    var dueMoved: Bool { Set(dueHistory.map(\.due)).count > 1 }
}

/// Dates and margins for school work. Says "unknown" rather than guessing.
enum SchoolEngine {
    enum Margin: Equatable, Sendable {
        /// Positive is early, negative is late, zero is exactly on time.
        case seconds(Double)
        /// Only the day is known, so only days are compared.
        case days(Int)
        case unknown
    }

    static func margin(_ change: SubmissionChange?, due: DueMoment?) -> Margin {
        guard let change, let at = change.at, let due else { return .unknown }
        if let instant = due.instant, change.precision == .second || change.precision == .minute { return .seconds(instant.timeIntervalSince(at)) }
        // Without a time or a zone there is no honest way to count seconds.
        guard due.minute == nil else { return .unknown }
        let zone = due.timeZoneID.flatMap(TimeZone.init(identifier:)) ?? .current
        return .days(due.day - LocalDay(at, in: zone))
    }

    static func isLate(_ margin: Margin) -> Bool? {
        switch margin {
        case .seconds(let value): value < 0
        case .days(let value): value < 0
        case .unknown: nil
        }
    }

    static func state(_ task: SchoolTask, now: Date, today: LocalDay) -> TaskState {
        if let current = task.currentSubmission {
            let result = margin(current, due: current.at.map(task.effectiveDue(at:)) ?? task.due)
            guard task.hasFullHistory || current.at != nil else { return .submitted }
            return isLate(result) == true ? .submittedLate : .submitted
        }
        if task.wasTakenBack { return .takenBack }
        if !task.hasFullHistory && task.knownState == nil && task.source == .classroom { return .unclear }
        guard let due = task.due else { return .planned }
        if let instant = due.instant { return now > instant ? .pastDue : instant.timeIntervalSince(now) < 2 * 86_400 ? .dueSoon : .planned }
        return today > due.day ? .pastDue : due.day - today <= 2 ? .dueSoon : .planned
    }

    // MARK: Work

    struct Span: Equatable, Sendable { var start: Date; var end: Date; var length: Double { max(0, end.timeIntervalSince(start)) } }

    static func spans(_ block: WorkBlock, now: Date) -> [Span] {
        block.segments.map { Span(start: $0.start.wall, end: $0.end?.wall ?? (block.isOpen ? now : $0.start.wall)) }
    }

    /// Time actually worked, by the steady clock where it was available.
    static func worked(_ blocks: [WorkBlock], now: ClockReading) -> Double {
        blocks.reduce(0) { sum, block in
            sum + block.segments.reduce(0) { part, segment in
                guard let end = segment.end ?? (block.isOpen ? now : nil) else { return part }
                return part + SessionEngine.measure(from: segment.start, to: end).seconds
            }
        }
    }

    static func firstStart(_ task: SchoolTask, blocks: [WorkBlock]) -> Date? {
        let recorded = blocks.filter { $0.taskID == task.id }.map(\.startedAt).min()
        guard task.startedElsewhere == true, let earlier = task.elsewhereStart else { return recorded }
        return min(earlier, recorded ?? earlier)
    }

    /// Recorded start minus planned start. Early starts stay negative.
    static func startSlip(_ task: SchoolTask, blocks: [WorkBlock]) -> Double? {
        guard let planned = task.plannedStart, let first = firstStart(task, blocks: blocks) else { return nil }
        return first.timeIntervalSince(planned)
    }

    static func pause(_ block: WorkBlock, at now: ClockReading) -> WorkBlock {
        guard block.isRunning, let last = block.segments.indices.last else { return block }
        var next = block
        next.segments[last].end = now
        return next
    }

    static func resume(_ block: WorkBlock, at now: ClockReading) -> WorkBlock {
        guard block.isOpen, !block.isRunning else { return block }
        var next = block
        next.segments.append(WorkSegment(start: now))
        return next
    }

    static func close(_ block: WorkBlock, at now: ClockReading) -> WorkBlock {
        var next = pause(block, at: now)
        next.isOpen = false
        return next
    }

    // MARK: Merging what a provider sent

    /// Folds a fresh copy into what is stored. Running it twice changes nothing, and everything the
    /// person wrote is kept.
    static func merge(_ incoming: SchoolTask, into existing: SchoolTask?, seenAt: Date) -> SchoolTask {
        guard var next = existing else {
            var fresh = incoming
            fresh.dueHistory = incoming.due.map { [DueRevision(observedAt: seenAt, due: $0, source: incoming.source)] } ?? []
            return fresh
        }
        next.title = incoming.title
        if next.course.isEmpty { next.course = incoming.course }
        next.assignedDay = incoming.assignedDay ?? next.assignedDay
        // The same instant written in another time zone isn't a new deadline.
        let isSameMoment = incoming.due?.instant != nil && incoming.due?.instant == next.due?.instant
        if incoming.due != next.due, !isSameMoment {
            next.due = incoming.due
            next.dueHistory.append(DueRevision(observedAt: seenAt, due: incoming.due, source: incoming.source))
        }
        next.providerSaysLate = incoming.providerSaysLate ?? next.providerSaysLate
        next.knownState = incoming.knownState ?? next.knownState
        next.hasFullHistory = incoming.hasFullHistory
        struct Key: Hashable { var kind: SubmissionChange.Kind; var second: Int? }
        func key(_ c: SubmissionChange) -> Key { Key(kind: c.kind, second: c.at.map { Int($0.timeIntervalSince1970.rounded(.down)) }) }
        let have = Set(next.changes.map(key))
        next.changes += incoming.changes.filter { !have.contains(key($0)) }
        // A dated event replaces the undated placeholder for the same step.
        let dated = Set(next.changes.filter { $0.at != nil }.map(\.kind))
        next.changes.removeAll { $0.at == nil && dated.contains($0.kind) }
        return next
    }
}
