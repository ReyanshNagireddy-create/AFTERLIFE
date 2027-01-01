import Foundation

/// A persisted value. Everything in this file is a plain immutable-by-copy snapshot that can
/// cross actors freely. Fields added later must be optional or decoded with a default.
protocol Record: Codable, Equatable, Sendable {
    var recordKey: String { get }
    var createdAt: Date { get set }
    var modifiedAt: Date { get set }
}

extension Record where Self: Identifiable, ID == UUID {
    var recordKey: String { id.uuidString }
}

// MARK: - Person

struct ReminderSettings: Codable, Equatable, Sendable {
    var dailyPlanning = false
    var dailyPlanningMinute = 16 * 60
    var sessionFinish = false
    var experimentCheckIn = false
    var weeklyRecap = false
    var capsules = false
    var dailyCap = 2
    var quietStart = 21 * 60
    var quietEnd = 8 * 60

    var anyProactive: Bool { dailyPlanning || experimentCheckIn || weeklyRecap || capsules }
}

enum OnboardingStep: String, Codable, CaseIterable, Sendable {
    case welcome, areas, goal, time, suggestion, finished
}

struct OnboardingDraft: Codable, Equatable, Sendable {
    var areas: [Area] = []
    var goalTitle = ""
    var firstAction = ""
}

struct Profile: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var displayName = ""
    var onboarding = OnboardingStep.welcome
    var draft = OnboardingDraft()
    var appearance = Appearance.system
    var defaultMinutes = 15
    var defaultEnergy: EnergyLevel?
    var defaultPlace = PlaceContext.anywhere
    var windows: Set<FreeWindow> = []
    var weekStart = Weekday.monday
    var personalize = true
    /// Ratings before this moment no longer influence suggestions.
    var learningCutoff: Date?
    var reminders = ReminderSettings()
    var widgetShowsPlan = false
    var lastOpenedDay: LocalDay?
    var previousOpenedDay: LocalDay?
    var lastRecapOffered: LocalDay?
    var chosenMilestoneID: UUID?
    var seenAchievements: Set<AchievementKind> = []
    var dismissedPatterns: Set<String> = []
    /// Added in 2.0. `nil` in older records means nothing was switched on.
    var attentionSettings: AttentionSettings?

    init(now: Date) { createdAt = now; modifiedAt = now }
}

enum AchievementKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case firstReflection, firstExperiment, threeActivities, firstMemory, chosenMilestone
    var id: String { rawValue }
}

// MARK: - Goals and activities

struct Goal: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var title: String
    var area: Area
    var priority = GoalPriority.normal
    var preferredDays: Set<Weekday> = []
    var minutes = 15
    var sessionsPerWeek = 3
    var firstAction = ""
    var archivedAt: Date?

    init(id: UUID = UUID(), title: String, area: Area, firstAction: String = "",
         priority: GoalPriority = .normal, minutes: Int = 15, now: Date) {
        self.id = id
        self.title = title
        self.area = area
        self.firstAction = firstAction
        self.priority = priority
        self.minutes = minutes
        createdAt = now
        modifiedAt = now
    }

    var isActive: Bool { archivedAt == nil }
}

/// Something a person can do. Catalog entries have fixed identifiers; a saved copy with the same
/// identifier is an edit or a hidden flag layered over the original.
struct ActivityItem: Record, Identifiable {
    var id: String
    var createdAt = Date(timeIntervalSinceReferenceDate: 0)
    var modifiedAt = Date(timeIntervalSinceReferenceDate: 0)
    var title: String
    var steps: [String] = []
    var minMinutes: Int
    var suggestedMinutes: Int
    var area: Area
    var goalIDs: Set<UUID> = []
    /// Empty means it works anywhere.
    var places: Set<PlaceContext> = []
    var energy: EnergyLevel
    var doneWhen: String = ""
    var isHidden = false
    var version = 1

    var recordKey: String { id }
    var isCustom: Bool { !id.hasPrefix(ActivityItem.catalogPrefix) }
    static let catalogPrefix = "catalog."
}

/// What an activity looked like when it was planned or started. Later edits never rewrite history.
struct ActivitySnapshot: Codable, Equatable, Sendable {
    var activityID: String?
    var title: String
    var minutes: Int
    var area: Area
    var goalID: UUID?
    var steps: [String] = []
    var doneWhen: String = ""
}

// MARK: - Plan

struct PlanItem: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var day: LocalDay
    /// Local clock time, so a plan made before a flight still means "4 pm where I am".
    var minuteOfDay: Int?
    var activity: ActivitySnapshot
    var order: Int
    var status = PlanStatus.planned
    var seriesID: UUID?
    var reminder = false

    init(day: LocalDay, minuteOfDay: Int? = nil, activity: ActivitySnapshot, order: Int, now: Date) {
        self.day = day
        self.minuteOfDay = minuteOfDay
        self.activity = activity
        self.order = order
        createdAt = now
        modifiedAt = now
    }
}

/// A repeating plan. Concrete `PlanItem`s are created a week ahead from it.
struct PlanSeries: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var activity: ActivitySnapshot
    var weekdays: Set<Weekday>
    var minuteOfDay: Int?
    var firstDay: LocalDay
    var lastDay: LocalDay?
    var reminder = false

    init(activity: ActivitySnapshot, weekdays: Set<Weekday>, minuteOfDay: Int? = nil,
         firstDay: LocalDay, lastDay: LocalDay? = nil, now: Date) {
        self.activity = activity
        self.weekdays = weekdays
        self.minuteOfDay = minuteOfDay
        self.firstDay = firstDay
        self.lastDay = lastDay
        createdAt = now
        modifiedAt = now
    }
}

// MARK: - Sessions

struct PauseInterval: Codable, Equatable, Sendable {
    var start: Date
    var end: Date?
}

struct SessionRecord: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    /// One per session, unique in storage. Saving twice can never count twice.
    var completionID = UUID()
    var activity: ActivitySnapshot
    var planItemID: UUID?
    var assignmentID: UUID?
    var status = SessionStatus.planned
    var startedAt: Date
    var timeZoneID: String
    var day: LocalDay
    var dayPart: DayPart
    var plannedSeconds: Int
    var extraSeconds = 0
    /// Active time from finished stretches. The current stretch is measured from `runningSince`.
    var accumulated: Double = 0
    var runningSince: ClockReading?
    var pauses: [PauseInterval] = []
    var endedAt: Date?
    var endedWhileAway = false
    var clockAnomaly = false
    var isManual = false
    var confirmedSeconds: Int?
    var outcome: Outcome?
    var rating: WorthRating?
    var note = ""

    /// A confirmed activity that adds a line to the horizon.
    var isMoment: Bool { status == .finished && outcome != nil && outcome != .skipped }
    var isConfirmed: Bool { status == .finished && outcome != nil }
    var budgetSeconds: Int { plannedSeconds + extraSeconds }
    /// Confirmed active time. Zero until the person says what happened.
    var credit: Int { isConfirmed ? confirmedSeconds ?? 0 : 0 }
}

// MARK: - Phone use

struct UsageReflection: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var day: LocalDay
    var minuteOfDay: Int?
    var seconds: Int
    var category: UsageCategory
    var purpose: UsagePurpose
    var linkedSessionID: UUID?
    var note = ""

    init(day: LocalDay, minuteOfDay: Int? = nil, seconds: Int, category: UsageCategory,
         purpose: UsagePurpose, now: Date) {
        self.day = day
        self.minuteOfDay = minuteOfDay
        self.seconds = seconds
        self.category = category
        self.purpose = purpose
        createdAt = now
        modifiedAt = now
    }
}

// MARK: - Suggestions

enum SuggestionFeedback: String, Codable, Sendable {
    case accepted, planned, another, tooHard, wrongTime, hidden
    var isDecline: Bool { self != .accepted && self != .planned }
}

struct SuggestionEvent: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var day: LocalDay
    var dayPart: DayPart
    var minutes: Int
    var energy: EnergyLevel?
    var place: PlaceContext
    var candidateIDs: [String]
    var shownID: String
    var strongestFactors: [RankFactor]
    var modelVersion: String
    var feedback: SuggestionFeedback?
}

enum RankFactor: String, Codable, CaseIterable, Sendable {
    case preference, goal, energy, time, novelty
}

// MARK: - Experiments

enum TrialCondition: String, Codable, CaseIterable, Sendable, Identifiable {
    case a, b
    var id: String { rawValue }
    var other: TrialCondition { self == .a ? .b : .a }
}

enum TrialMetric: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Did the chosen task start within fifteen minutes of the time picked beforehand?
    case startedWithin15
    /// The same question with a ten-minute window, used for homework plans.
    case startedWithin10
    case feltWorthwhile
    case yesNo
    case minutes
    var id: String { rawValue }
    var isBinary: Bool { self != .minutes }
    var asksForStartTime: Bool { startWindowMinutes != nil }
    var startWindowMinutes: Int? {
        switch self {
        case .startedWithin15: 15
        case .startedWithin10: 10
        case .feltWorthwhile, .yesNo, .minutes: nil
        }
    }
}

enum TrialDesign: String, Codable, Sendable { case randomizedPairs, beforeAfter }

enum ExperimentStatus: String, Codable, Sendable { case active, paused, ended, archived }

struct Experiment: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var templateID: String?
    var question: String
    var routineA: String
    var routineB: String
    var metric: TrialMetric
    var outcomeQuestion: String
    var weekdays: Set<Weekday>
    var startDay: LocalDay
    var plannedCount: Int
    /// Percentage points for yes/no outcomes, minutes for numeric ones.
    var usefulDifference: Double
    var seed: UInt64
    var design = TrialDesign.randomizedPairs
    var status = ExperimentStatus.active
    var activity: ActivitySnapshot?
    var version = 1
    var previousVersionID: UUID?
    var pausedDay: LocalDay?
    var endedDay: LocalDay?
    var reminder = false
    /// Set only when the routines differ in length, such as one long block against one short one.
    var minutesA: Int?
    var minutesB: Int?
}

struct TrialAssignment: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var experimentID: UUID
    var index: Int
    var day: LocalDay
    var condition: TrialCondition
    /// Local clock time chosen before the routine is revealed.
    var plannedMinute: Int?
    /// The calendar slot this assignment held before a pause moved it.
    var originalDay: LocalDay
}

enum Adherence: String, Codable, CaseIterable, Sendable, Identifiable {
    case followed, partly, notFollowed
    var id: String { rawValue }
}

struct TrialRevision: Codable, Equatable, Sendable {
    var at: Date
    var value: Double?
    var adherence: Adherence?
}

struct TrialObservation: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var experimentID: UUID
    var assignmentID: UUID
    var day: LocalDay
    /// 1 or 0 for yes/no outcomes. `nil` means unknown, never failure.
    var value: Double?
    var adherence: Adherence?
    var missingReason: String?
    var sessionID: UUID?
    var revisions: [TrialRevision] = []
}

// MARK: - Memories

struct Memory: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var day: LocalDay
    var title: String
    var note = ""
    var assetID: UUID?
    var goalID: UUID?
    var sessionID: UUID?

    init(day: LocalDay, title: String, note: String = "", assetID: UUID? = nil,
         goalID: UUID? = nil, sessionID: UUID? = nil, now: Date) {
        self.day = day
        self.title = title
        self.note = note
        self.assetID = assetID
        self.goalID = goalID
        self.sessionID = sessionID
        createdAt = now
        modifiedAt = now
    }
}

struct MediaAsset: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var fileName: String
    var thumbnailName: String
    var width: Int
    var height: Int
    var byteCount: Int
}

struct TimeCapsule: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var title: String
    var note: String
    var revealDay: LocalDay
    var assetID: UUID?
    var openedAt: Date?

    init(title: String, note: String, revealDay: LocalDay, assetID: UUID? = nil, now: Date) {
        self.title = title
        self.note = note
        self.revealDay = revealDay
        self.assetID = assetID
        createdAt = now
        modifiedAt = now
    }
}

/// What the person chose to say about one week.
struct WeekNote: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var weekStart: LocalDay
    var highlightMemoryID: UUID?
    var highlightText = ""
    var intention = ""

    init(weekStart: LocalDay, now: Date) {
        self.weekStart = weekStart
        createdAt = now
        modifiedAt = now
    }
}

// MARK: - Skills, scenarios, challenges

enum MilestoneRule: Codable, Equatable, Sendable {
    /// Counts confirmed sessions. An empty list accepts any activity linked to the goal.
    case sessions(count: Int, activityIDs: [String])
    case minutes(Int)
    case memories(Int)
    /// The person decides when it is met.
    case personal
}

struct Milestone: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var goalID: UUID
    var title: String
    var order: Int
    var rule: MilestoneRule
    var confirmedAt: Date?
    /// The calendar day it was where the person was, so travelling later doesn't move it. Missing on older records.
    var confirmedDay: LocalDay?
}

struct SavedScenario: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var goalID: UUID
    var name: String
    var plan: ScenarioPlan
}

struct ScenarioPlan: Codable, Equatable, Hashable, Sendable {
    var minutes: Int
    var sessionsPerWeek: Int
    /// Hypothetical share of sessions that happen, 0...1.
    var followThrough: Double
    var startDay: LocalDay
    var weeks: Int
    /// When set, exact dates are counted instead of `sessionsPerWeek`.
    var weekdays: Set<Weekday> = []
}

struct Challenge: Record, Identifiable {
    var id = UUID()
    var createdAt: Date
    var modifiedAt: Date
    var title: String
    var activity: String
    var firstDay: LocalDay
    var lastDay: LocalDay
    var isInvitation = false
    /// Days this person marked for themselves.
    var checkedDays: Set<LocalDay> = []
}
