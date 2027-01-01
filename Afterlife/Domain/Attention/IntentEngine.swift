import Foundation

/// Pure rules for a screen-use plan. Every step returns the new plan plus what to write in the
/// timeline, so the two are always saved together.
enum IntentEngine {
    static let extensionSeconds = 300
    /// After this long past the deadline, an answer still says how it went but not when it ended.
    static let trustWindow: Double = 30 * 60

    struct Step: Equatable, Sendable {
        var plan: IntentPlan
        var events: [TimelineEvent]
    }

    static func clamp(minutes: Int) -> Int { min(AttentionSettings.durationRange.upperBound, max(AttentionSettings.durationRange.lowerBound, minutes)) }

    static func start(purposeID: String, note: String = "", seconds: Int, aliasID: UUID?, entry: IntentEntry, cue: CueDecision,
                      at now: ClockReading, zone: TimeZone) -> Step {
        let plan = IntentPlan(createdAt: now.wall, modifiedAt: now.wall, purposeID: purposeID, purposeNote: String(note.prefix(200)),
                              aliasID: aliasID, entry: entry, started: now, timeZoneID: zone.identifier, day: LocalDay(now.wall, in: zone),
                              originalSeconds: seconds, deadline: now.wall.addingTimeInterval(Double(seconds)), cue: cue)
        return Step(plan: plan, events: [event(.planStarted, plan, at: now.wall, zone: zone, source: source(entry), value: Double(seconds))])
    }

    /// Adds five minutes. In time, the deadline moves by exactly that. Late, a new stretch begins
    /// now and the gap since the old deadline is kept separately.
    static func extend(_ plan: IntentPlan, seconds: Int = extensionSeconds, at now: ClockReading, zone: TimeZone, source: EventSource) -> Step? {
        guard plan.isActive else { return nil }
        var next = plan
        let late = pastDeadline(plan, at: now)
        next.extensions.append(PlanExtension(at: now.wall, seconds: seconds, gap: max(0, late)))
        // Counted from the start by the steady clock, so a changed date can't add or remove time.
        next.deadline = late > 0 ? plan.started.wall.addingTimeInterval(elapsed(plan, at: now) + Double(seconds)) : plan.deadline.addingTimeInterval(Double(seconds))
        next.revision += 1
        next.reminder.respondedAt = now.wall
        next.reminder.response = .extended
        return Step(plan: next, events: [event(.planExtended, next, at: now.wall, zone: zone, source: source, value: Double(seconds))])
    }

    static func finish(_ plan: IntentPlan, as ending: IntentEnding, at now: ClockReading, zone: TimeZone, source: EventSource) -> Step? {
        // A plan already closed as unknown can still be answered once, but not given an end time.
        let isLateAnswer = plan.ending == .unknown && plan.reminder.respondedAt == nil && ending != .replaced
        guard plan.isActive || isLateAnswer, ending != .unknown else { return nil }
        var next = plan
        next.ending = ending
        if ending != .replaced {
            next.reminder.respondedAt = now.wall
            next.reminder.response = ending == .done ? .done : .ended
        }
        if plan.isActive, pastDeadline(plan, at: now) <= trustWindow {
            next.endedAt = now.wall
            next.elapsedSeconds = elapsed(plan, at: now)
        }
        let kind: EventKind = ending == .done ? .planDone : ending == .replaced ? .planReplaced : .planEnded
        return Step(plan: next, events: [event(kind, next, at: now.wall, zone: zone, source: source, value: next.elapsedSeconds)])
    }

    /// Closes a plan nobody answered. The time since then is never counted as use.
    /// `wait` is how long an answer can still come in. Starting another plan ends that wait.
    static func settle(_ plan: IntentPlan, at now: ClockReading, zone: TimeZone, wait: Double = trustWindow) -> Step? {
        guard plan.isActive, pastDeadline(plan, at: now) > wait else { return nil }
        var next = plan
        next.ending = .unknown
        return Step(plan: next, events: [event(.planUnknown, next, at: plan.deadline, recordedAt: now.wall, zone: zone, source: .system)])
    }

    /// Seconds left. Uses the steady clock while the phone stays on, so changing the date can't
    /// stretch or cut a plan short. After a restart only the saved deadline is left.
    static func remaining(_ plan: IntentPlan, at now: ClockReading) -> Double { -pastDeadline(plan, at: now) }

    static func pastDeadline(_ plan: IntentPlan, at now: ClockReading) -> Double {
        elapsed(plan, at: now) - plan.deadline.timeIntervalSince(plan.started.wall)
    }

    static func elapsed(_ plan: IntentPlan, at now: ClockReading) -> Double {
        max(0, SessionEngine.measure(from: plan.started, to: now).seconds)
    }

    static func event(_ kind: EventKind, _ plan: IntentPlan, at date: Date, recordedAt: Date? = nil, zone: TimeZone, source: EventSource,
                      scope: ConsentScope = .intent, value: Double? = nil) -> TimelineEvent {
        TimelineEvent(kind, at: date, recordedAt: recordedAt ?? date, zone: zone, source: source, scope: scope, revision: plan.revision,
                      planID: plan.id, aliasID: plan.aliasID, value: value)
    }

    private static func source(_ entry: IntentEntry) -> EventSource { entry == .app ? .app : .shortcut }
}

// MARK: - Signals from Shortcuts automations

enum SignalEngine {
    /// The same signal again this soon is one event reported twice.
    static let duplicateWindow: Double = 3
    /// Longest stretch two signals can bound. Beyond it a callback was probably missed.
    static let longestStretch: Double = 4 * 3600
    /// Shortcuts runs a moment after the app changes, so each edge is only close.
    static let edgeUncertainty: Double = 5

    static func isDuplicate(_ kind: EventKind, aliasID: UUID, at date: Date, in events: [TimelineEvent]) -> Bool {
        events.reversed().prefix(20).contains { $0.kind == kind && $0.aliasID == aliasID && abs(date.timeIntervalSince($0.occurredAt)) <= duplicateWindow }
    }

    struct Stretch: Equatable, Sendable {
        var aliasID: UUID
        var start: Date
        /// `nil` when no closing signal arrived before the next opening one.
        var end: Date?
        var eventIDs: [UUID]
    }

    /// Pairs each opening with the next closing of the same app. A missing partner stays missing.
    static func stretches(_ events: [TimelineEvent]) -> [Stretch] {
        var open: [UUID: TimelineEvent] = [:], result: [Stretch] = []
        for event in events.filter({ $0.kind.family == .signal }).sorted(by: { ($0.occurredAt, $0.id.uuidString) < ($1.occurredAt, $1.id.uuidString) }) {
            guard let alias = event.aliasID else { continue }
            if event.kind == .appOpened {
                if let earlier = open[alias] { result.append(Stretch(aliasID: alias, start: earlier.occurredAt, end: nil, eventIDs: [earlier.id])) }
                open[alias] = event
            } else if let first = open.removeValue(forKey: alias) {
                let isPlausible = event.occurredAt.timeIntervalSince(first.occurredAt) <= longestStretch
                result.append(Stretch(aliasID: alias, start: first.occurredAt, end: isPlausible ? event.occurredAt : nil, eventIDs: [first.id, event.id]))
            }
        }
        for (alias, event) in open { result.append(Stretch(aliasID: alias, start: event.occurredAt, end: nil, eventIDs: [event.id])) }
        return result.sorted { ($0.start, $0.aliasID.uuidString) < ($1.start, $1.aliasID.uuidString) }
    }
}
