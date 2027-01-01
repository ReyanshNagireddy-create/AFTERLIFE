import Foundation

/// An app the person named. Afterlife never learns which app it really is.
struct AppAlias: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var name: String
    var isSchool = false
    /// Expects opened and closed signals from a Shortcuts automation.
    var sendsSignals = false

    init(name: String, isSchool: Bool = false, now: Date) {
        self.name = name
        self.isSchool = isSchool
        createdAt = now
        modifiedAt = now
    }
}

// MARK: - Screen-use plans

struct PlanExtension: Codable, Equatable, Sendable {
    var at: Date
    var seconds: Int
    /// How long after the deadline it was asked for. Zero for an extension made in time.
    var gap: Double
    var isLate: Bool { gap > 0 }
}

enum PlanResponse: String, Codable, Sendable { case done, extended, ended }

enum IntentEnding: String, Codable, CaseIterable, Sendable {
    /// The stated purpose was reached. Says nothing about whether an app closed.
    case done
    case ended
    case replaced
    /// The deadline passed and nobody said what happened.
    case unknown
}

enum IntentEntry: String, Codable, Sendable { case app, shortcut, favorite }

/// What was asked of iOS, and what was actually seen. Asking is not proof of delivery.
struct ReminderTrace: Codable, Equatable, Sendable {
    var requestedAt: Date?
    var intendedFire: Date?
    var seenDeliveredAt: Date?
    var respondedAt: Date?
    var response: PlanResponse?
    var wasDenied = false
}

/// Someone's plan for using their phone. Kept apart from activity sessions: these minutes never
/// count as homework, practice or anything else.
struct IntentPlan: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var purposeID: String
    /// Optional words for "Something else". Never leaves the phone.
    var purposeNote = ""
    var aliasID: UUID?
    var entry: IntentEntry
    var started: ClockReading
    var timeZoneID: String
    var day: LocalDay
    var originalSeconds: Int
    var deadline: Date
    /// Goes up with every change to the deadline. A reminder from an older revision is ignored.
    var revision = 1
    var extensions: [PlanExtension] = []
    var ending: IntentEnding?
    /// When the person said they were finished. `nil` if that isn't known.
    var endedAt: Date?
    /// Time from start to finish by the clock that can't be changed, when it was available.
    var elapsedSeconds: Double?
    var cue: CueDecision
    var reminder = ReminderTrace()
    var helpful: Bool?
    var ratedAt: Date?
    var saidTooOften = false
    /// Set by "Forget this pattern". The rating stays in the ledger but teaches nothing.
    var isForgotten = false

    var isActive: Bool { ending == nil }
    var startedAt: Date { started.wall }
    var extraSeconds: Int { extensions.reduce(0) { $0 + $1.seconds } }
    var revisedSeconds: Int { originalSeconds + extraSeconds }
    var isSchool: Bool { purposeID == PurposeOption.school }
    /// Finished with a moment that can be trusted to the second.
    var hasEndpoint: Bool { endedAt != nil && elapsedSeconds != nil }
}

// MARK: - Learning snapshot

enum DurationBand: String, Codable, CaseIterable, Sendable {
    case short, medium, long
    init(minutes: Int) { self = minutes <= 5 ? .short : minutes <= 15 ? .medium : .long }
}

enum DeadlineBand: String, Codable, CaseIterable, Sendable { case today, soon, later }

enum ExtensionBand: String, Codable, CaseIterable, Sendable { case rarely, sometimes, often }

/// What was known when a cue was chosen. Names and words are never stored here.
struct CueContext: Codable, Equatable, Hashable, Sendable {
    var purposeID: String
    var duration: DurationBand
    var dayPart: DayPart
    var isWeekend: Bool
    var routine: RoutineKind?
    /// Only filled in when school context is switched on.
    var deadline: DeadlineBand?
    var extends: ExtensionBand
    /// How this person had rated earlier cues, counted before this one.
    var ratedBefore = 0
    var helpfulBefore = 0

    /// Situations that count as alike. Broad on purpose, so a few ratings can say something.
    func matches(_ other: CueContext) -> Bool { dayPart == other.dayPart && duration == other.duration }
}

enum CueReason: String, Codable, Sendable {
    case yourChoice, learned, trying, experiment, silencedForQuietHours, dailyLimit
}

struct CueDecision: Codable, Equatable, Sendable {
    var kind: CueKind
    /// What the person's own setting was at that moment.
    var baseline: CueKind
    var reason: CueReason
    var policy: String
    var eligible: [CueKind]
    /// The chance this cue had of being picked.
    var probability: Double
    var context: CueContext
    var generation: Int
    /// The sound was left out because of quiet hours.
    var isSilenced = false
    var assignmentID: UUID?
}

// MARK: - Timeline

enum EventFamily: String, Codable, CaseIterable, Sendable, Identifiable {
    case intent, signal, endpoint, reminder, rating, workPlan, work, due, submission, routine, experiment, learning, coverage
    var id: String { rawValue }
}

enum EventKind: String, Codable, CaseIterable, Sendable {
    case planStarted, planExtended, planReplaced
    case planDone, planEnded, planUnknown
    case appOpened, appClosed
    case cueRequested, cueDelivered, cueAnswered
    case cueRated, cueTooOften
    case workPlanned, workStarted, workPaused, workResumed, workFinished, workElsewhere
    case dueObserved
    case submissionCreated, turnedIn, reclaimed, returned, editedAfterTurnIn
    case experimentAssigned
    case learningReset, learningForgot, learningSwitched
    case coverageConfirmed

    var family: EventFamily {
        switch self {
        case .planStarted, .planExtended, .planReplaced: .intent
        case .planDone, .planEnded, .planUnknown: .endpoint
        case .appOpened, .appClosed: .signal
        case .cueRequested, .cueDelivered, .cueAnswered: .reminder
        case .cueRated, .cueTooOften: .rating
        case .workPlanned: .workPlan
        case .workStarted, .workPaused, .workResumed, .workFinished, .workElsewhere: .work
        case .dueObserved: .due
        case .submissionCreated, .turnedIn, .reclaimed, .returned, .editedAfterTurnIn: .submission
        case .experimentAssigned: .experiment
        case .learningReset, .learningForgot, .learningSwitched: .learning
        case .coverageConfirmed: .coverage
        }
    }
}

enum EventSource: String, Codable, CaseIterable, Sendable {
    case app, reminder, shortcut, automation, person, classroom, file, calendar, system
}

/// How exactly a moment is known. Nothing finer than this is ever shown.
enum TimePrecision: String, Codable, CaseIterable, Sendable { case second, minute, day, unknown }

enum ConsentScope: String, Codable, CaseIterable, Sendable { case intent, automation, school, learning }

/// One thing that happened, kept as it was first seen.
struct TimelineEvent: Record, Identifiable {
    var id = UUID()
    /// When it was written down.
    var createdAt: Date
    var modifiedAt: Date
    /// When it happened.
    var occurredAt: Date
    var timeZoneID: String
    var day: LocalDay
    var kind: EventKind
    var source: EventSource
    var precision = TimePrecision.second
    /// Seconds either side, for moments that are only close.
    var uncertainty: Double?
    var scope: ConsentScope
    var revision = 1
    var planID: UUID?
    var taskID: UUID?
    var aliasID: UUID?
    var experimentID: UUID?
    var value: Double?

    init(_ kind: EventKind, at occurredAt: Date, recordedAt: Date, zone: TimeZone, source: EventSource, scope: ConsentScope,
         precision: TimePrecision = .second, uncertainty: Double? = nil, revision: Int = 1, planID: UUID? = nil, taskID: UUID? = nil,
         aliasID: UUID? = nil, experimentID: UUID? = nil, value: Double? = nil) {
        self.kind = kind
        self.occurredAt = occurredAt
        createdAt = recordedAt
        modifiedAt = recordedAt
        timeZoneID = zone.identifier
        day = LocalDay(occurredAt, in: zone)
        self.source = source
        self.scope = scope
        self.precision = precision
        self.uncertainty = uncertainty
        self.revision = revision
        self.planID = planID
        self.taskID = taskID
        self.aliasID = aliasID
        self.experimentID = experimentID
        self.value = value
    }
}
