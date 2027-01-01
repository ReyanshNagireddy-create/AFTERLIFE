import Foundation

/// A deadline exactly as it was given. A missing time stays missing: no invented midnight.
struct DueMoment: Codable, Equatable, Hashable, Sendable {
    var day: LocalDay
    var minute: Int?
    /// The zone the time was given in. `nil` means the source didn't say.
    var timeZoneID: String?

    /// The exact moment, when both a time and a zone are known.
    var instant: Date? {
        guard let minute, let timeZoneID, let zone = TimeZone(identifier: timeZoneID) else { return nil }
        return day.date(minuteOfDay: minute, in: zone)
    }
}

struct DueRevision: Codable, Equatable, Sendable {
    var observedAt: Date
    var due: DueMoment?
    var source: EventSource
}

struct SubmissionChange: Codable, Equatable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable { case created, turnedIn, reclaimed, returned, editedAfterTurnIn }
    var id = UUID()
    var kind: Kind
    /// `nil` when the source knows it happened but not when.
    var at: Date?
    var precision = TimePrecision.second
    var source: EventSource
}

enum DelayReason: String, Codable, CaseIterable, Sendable, Identifiable {
    case practiceRanLate, anotherDeadline, assignmentChanged, family, tookABreak, choseToWait, startedElsewhere, unclear
    var id: String { rawValue }
}

struct ExternalWork: Codable, Equatable, Hashable, Sendable {
    var courseID: String
    var workID: String
}

/// One piece of school or other work with a deadline.
struct SchoolTask: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var title: String
    var course = ""
    var assignedDay: LocalDay?
    var due: DueMoment?
    /// Every version of the deadline that was seen, oldest first.
    var dueHistory: [DueRevision] = []
    var effortMinutes: Int?
    var plannedStart: Date?
    var plannedZoneID: String?
    var importance = GoalPriority.normal
    var source = EventSource.person
    var external: ExternalWork?
    var changes: [SubmissionChange] = []
    /// The provider's own late flag. Shown beside the calculated margin, never merged with it.
    var providerSaysLate: Bool?
    /// False when a provider reported a state without its full history.
    var hasFullHistory = true
    var knownState: SubmissionChange.Kind?
    var reasons: Set<DelayReason> = []
    /// "Did you start earlier somewhere else?" `nil` until answered.
    var startedElsewhere: Bool?
    var elsewhereStart: Date?
    var archivedAt: Date?

    init(title: String, course: String = "", due: DueMoment? = nil, now: Date) {
        self.title = title
        self.course = course
        self.due = due
        createdAt = now
        modifiedAt = now
        if let due { dueHistory = [DueRevision(observedAt: now, due: due, source: .person)] }
    }
}

struct WorkSegment: Codable, Equatable, Sendable {
    var start: ClockReading
    var end: ClockReading?
}

/// Time spent on a task, recorded with Start and Pause. Separate from planned time.
struct WorkBlock: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var taskID: UUID
    var segments: [WorkSegment]
    var timeZoneID: String
    var isOpen = true
    var precision = TimePrecision.second

    init(taskID: UUID, start: ClockReading, zone: TimeZone) {
        self.taskID = taskID
        segments = [WorkSegment(start: start)]
        timeZoneID = zone.identifier
        createdAt = start.wall
        modifiedAt = start.wall
    }

    var startedAt: Date { segments.first?.start.wall ?? createdAt }
    var isRunning: Bool { isOpen && segments.last?.end == nil }
}

enum RoutineKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case school, practice, shift, other
    var id: String { rawValue }
}

/// A repeating part of the week, such as school or practice.
struct RoutineBlock: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var title: String
    var kind: RoutineKind
    var weekdays: Set<Weekday>
    var startMinute: Int
    /// May pass midnight, up to a day later.
    var endMinute: Int
    var firstDay: LocalDay
    var lastDay: LocalDay?
    var skippedDays: Set<LocalDay> = []

    func happens(on day: LocalDay) -> Bool {
        weekdays.contains(day.weekday) && day >= firstDay && day <= (lastDay ?? day) && !skippedDays.contains(day)
    }
}
