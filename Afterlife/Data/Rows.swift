import Foundation
import SwiftData

/// Storage shape shared by every table: a unique key, dates, a few columns worth constraining or
/// looking up, and the record itself. Encoding the record once keeps storage, backup and the
/// in-memory value identical, so a field cannot be saved in one place and forgotten in another.
protocol StoredRow: PersistentModel {
    associatedtype Value: Record
    var key: String { get set }
    var createdAt: Date { get set }
    var modifiedAt: Date { get set }
    var payload: Data { get set }
    init(key: String, createdAt: Date, payload: Data)
    func index(_ value: Value)
    static func matching(_ keys: [String]) -> Predicate<Self>
}

extension StoredRow {
    func index(_ value: Value) {}
}

@Model final class ProfileRow: StoredRow {
    typealias Value = Profile
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    static func matching(_ keys: [String]) -> Predicate<ProfileRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class GoalRow: StoredRow {
    typealias Value = Goal
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var archivedAt: Date?
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: Goal) { archivedAt = value.archivedAt }
    static func matching(_ keys: [String]) -> Predicate<GoalRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class ActivityRow: StoredRow {
    typealias Value = ActivityItem
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var isHidden = false
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: ActivityItem) { isHidden = value.isHidden }
    static func matching(_ keys: [String]) -> Predicate<ActivityRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class PlanItemRow: StoredRow {
    typealias Value = PlanItem
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var dayNumber = 0
    var status = ""
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: PlanItem) { dayNumber = value.day.number; status = value.status.rawValue }
    static func matching(_ keys: [String]) -> Predicate<PlanItemRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class PlanSeriesRow: StoredRow {
    typealias Value = PlanSeries
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    static func matching(_ keys: [String]) -> Predicate<PlanSeriesRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class SessionRow: StoredRow {
    typealias Value = SessionRecord
    @Attribute(.unique) var key: String
    /// Unique in the database, so a repeated finish can never become a second record.
    @Attribute(.unique) var completionKey: String
    var createdAt: Date
    var modifiedAt: Date
    var dayNumber = 0
    var status = ""
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) {
        self.key = key; completionKey = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload
    }
    func index(_ value: SessionRecord) {
        completionKey = value.completionID.uuidString
        dayNumber = value.day.number
        status = value.status.rawValue
    }
    static func matching(_ keys: [String]) -> Predicate<SessionRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class ReflectionRow: StoredRow {
    typealias Value = UsageReflection
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var dayNumber = 0
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: UsageReflection) { dayNumber = value.day.number }
    static func matching(_ keys: [String]) -> Predicate<ReflectionRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class SuggestionRow: StoredRow {
    typealias Value = SuggestionEvent
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    static func matching(_ keys: [String]) -> Predicate<SuggestionRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class ExperimentRow: StoredRow {
    typealias Value = Experiment
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var status = ""
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: Experiment) { status = value.status.rawValue }
    static func matching(_ keys: [String]) -> Predicate<ExperimentRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class AssignmentRow: StoredRow {
    typealias Value = TrialAssignment
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var ownerKey = ""
    var dayNumber = 0
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: TrialAssignment) { ownerKey = value.experimentID.uuidString; dayNumber = value.day.number }
    static func matching(_ keys: [String]) -> Predicate<AssignmentRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class ObservationRow: StoredRow {
    typealias Value = TrialObservation
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var ownerKey = ""
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: TrialObservation) { ownerKey = value.assignmentID.uuidString }
    static func matching(_ keys: [String]) -> Predicate<ObservationRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class MemoryRow: StoredRow {
    typealias Value = Memory
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var dayNumber = 0
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: Memory) { dayNumber = value.day.number }
    static func matching(_ keys: [String]) -> Predicate<MemoryRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class AssetRow: StoredRow {
    typealias Value = MediaAsset
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var fileName = ""
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: MediaAsset) { fileName = value.fileName }
    static func matching(_ keys: [String]) -> Predicate<AssetRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class CapsuleRow: StoredRow {
    typealias Value = TimeCapsule
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var revealDay = 0
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: TimeCapsule) { revealDay = value.revealDay.number }
    static func matching(_ keys: [String]) -> Predicate<CapsuleRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class MilestoneRow: StoredRow {
    typealias Value = Milestone
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var ownerKey = ""
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: Milestone) { ownerKey = value.goalID.uuidString }
    static func matching(_ keys: [String]) -> Predicate<MilestoneRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class ScenarioRow: StoredRow {
    typealias Value = SavedScenario
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var ownerKey = ""
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: SavedScenario) { ownerKey = value.goalID.uuidString }
    static func matching(_ keys: [String]) -> Predicate<ScenarioRow> { #Predicate { keys.contains($0.key) } }
}

// Added in schema version 2.

@Model final class WeekNoteRow: StoredRow {
    typealias Value = WeekNote
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var weekStart = 0
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: WeekNote) { weekStart = value.weekStart.number }
    static func matching(_ keys: [String]) -> Predicate<WeekNoteRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class ChallengeRow: StoredRow {
    typealias Value = Challenge
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    static func matching(_ keys: [String]) -> Predicate<ChallengeRow> { #Predicate { keys.contains($0.key) } }
}

// Added in schema version 3.

@Model final class AliasRow: StoredRow {
    typealias Value = AppAlias
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    static func matching(_ keys: [String]) -> Predicate<AliasRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class IntentPlanRow: StoredRow {
    typealias Value = IntentPlan
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var dayNumber = 0
    var status = ""
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: IntentPlan) { dayNumber = value.day.number; status = value.ending?.rawValue ?? "active" }
    static func matching(_ keys: [String]) -> Predicate<IntentPlanRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class EventRow: StoredRow {
    typealias Value = TimelineEvent
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var dayNumber = 0
    var kind = ""
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: TimelineEvent) { dayNumber = value.day.number; kind = value.kind.rawValue }
    static func matching(_ keys: [String]) -> Predicate<EventRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class SchoolTaskRow: StoredRow {
    typealias Value = SchoolTask
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var dueDay = 0
    var externalKey = ""
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: SchoolTask) { dueDay = value.due?.day.number ?? 0; externalKey = value.external.map { "\($0.courseID)/\($0.workID)" } ?? "" }
    static func matching(_ keys: [String]) -> Predicate<SchoolTaskRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class WorkBlockRow: StoredRow {
    typealias Value = WorkBlock
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var ownerKey = ""
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    func index(_ value: WorkBlock) { ownerKey = value.taskID.uuidString }
    static func matching(_ keys: [String]) -> Predicate<WorkBlockRow> { #Predicate { keys.contains($0.key) } }
}

@Model final class RoutineRow: StoredRow {
    typealias Value = RoutineBlock
    @Attribute(.unique) var key: String
    var createdAt: Date
    var modifiedAt: Date
    var payload: Data
    init(key: String, createdAt: Date, payload: Data) { self.key = key; self.createdAt = createdAt; modifiedAt = createdAt; self.payload = payload }
    static func matching(_ keys: [String]) -> Predicate<RoutineRow> { #Predicate { keys.contains($0.key) } }
}

// MARK: - Versions

enum AfterlifeSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [ProfileRow.self, GoalRow.self, ActivityRow.self, PlanItemRow.self, PlanSeriesRow.self, SessionRow.self,
         ReflectionRow.self, SuggestionRow.self, ExperimentRow.self, AssignmentRow.self, ObservationRow.self,
         MemoryRow.self, AssetRow.self, CapsuleRow.self, MilestoneRow.self, ScenarioRow.self]
    }
}

/// Adds weekly notes and shared challenges.
enum AfterlifeSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] {
        AfterlifeSchemaV1.models + [WeekNoteRow.self, ChallengeRow.self]
    }
}

/// Adds screen-use plans, the timeline, school work and routines.
enum AfterlifeSchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] {
        AfterlifeSchemaV2.models + [AliasRow.self, IntentPlanRow.self, EventRow.self, SchoolTaskRow.self, WorkBlockRow.self, RoutineRow.self]
    }
}

enum AfterlifeMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [AfterlifeSchemaV1.self, AfterlifeSchemaV2.self, AfterlifeSchemaV3.self] }
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: AfterlifeSchemaV1.self, toVersion: AfterlifeSchemaV2.self),
         .lightweight(fromVersion: AfterlifeSchemaV2.self, toVersion: AfterlifeSchemaV3.self)]
    }
}
