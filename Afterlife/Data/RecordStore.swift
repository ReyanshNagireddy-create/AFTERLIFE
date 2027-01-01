import CoreData
import Foundation
import SwiftData

struct LoadedWorkspace: Sendable {
    /// `nil` on a brand-new install.
    var workspace: Workspace?
    /// Records that could not be read. They stay in storage untouched.
    var damaged: Int
}

/// What the app needs from storage. Tests substitute a store that fails on demand.
protocol RecordStoring: Actor {
    func load() async throws -> LoadedWorkspace
    func apply(_ changes: ChangeSet) async throws
    func replaceAll(with workspace: Workspace) async throws
    func eraseAll() async throws
}

@ModelActor
actor RecordStore: RecordStoring {
    /// `url == nil` keeps everything in memory, which is how sample data stays isolated.
    static func open(at url: URL?) throws -> RecordStore {
        let schema = Schema(versionedSchema: AfterlifeSchemaV3.self)
        let configuration = if let url {
            ModelConfiguration("Afterlife", schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            ModelConfiguration("AfterlifeSample-\(UUID().uuidString)", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        }
        let container = try ModelContainer(for: schema, migrationPlan: AfterlifeMigrationPlan.self, configurations: configuration)
        return RecordStore(modelContainer: container)
    }

    /// Empties the database file itself, including space left by deleted rows. Core Data does this
    /// through SQLite's locks, which is safe even if a connection is still closing.
    static func destroyFile(at url: URL) throws {
        try NSPersistentStoreCoordinator(managedObjectModel: NSManagedObjectModel()).destroyPersistentStore(at: url, type: .sqlite)
    }

    func load() throws -> LoadedWorkspace {
        var damaged = 0
        let profiles: [Profile] = try read(ProfileRow.self, &damaged)
        // Several profiles can only mean an interrupted restore. The oldest is the real one.
        guard let profile = profiles.min(by: { $0.createdAt < $1.createdAt }) else {
            return LoadedWorkspace(workspace: nil, damaged: damaged)
        }
        var workspace = Workspace(profile: profile)
        workspace.goals = try read(GoalRow.self, &damaged)
        workspace.activities = try read(ActivityRow.self, &damaged)
        workspace.plan = try read(PlanItemRow.self, &damaged)
        workspace.series = try read(PlanSeriesRow.self, &damaged)
        workspace.sessions = try read(SessionRow.self, &damaged)
        workspace.reflections = try read(ReflectionRow.self, &damaged)
        workspace.suggestions = try read(SuggestionRow.self, &damaged)
        workspace.experiments = try read(ExperimentRow.self, &damaged)
        workspace.assignments = try read(AssignmentRow.self, &damaged)
        workspace.observations = try read(ObservationRow.self, &damaged)
        workspace.memories = try read(MemoryRow.self, &damaged)
        workspace.assets = try read(AssetRow.self, &damaged)
        workspace.capsules = try read(CapsuleRow.self, &damaged)
        workspace.weekNotes = try read(WeekNoteRow.self, &damaged)
        workspace.milestones = try read(MilestoneRow.self, &damaged)
        workspace.scenarios = try read(ScenarioRow.self, &damaged)
        workspace.challenges = try read(ChallengeRow.self, &damaged)
        workspace.aliases = try read(AliasRow.self, &damaged)
        workspace.intents = try read(IntentPlanRow.self, &damaged)
        workspace.events = try read(EventRow.self, &damaged)
        workspace.tasks = try read(SchoolTaskRow.self, &damaged)
        workspace.workBlocks = try read(WorkBlockRow.self, &damaged)
        workspace.routines = try read(RoutineRow.self, &damaged)
        return LoadedWorkspace(workspace: workspace, damaged: damaged)
    }

    /// Writes one change as a single transaction. On failure nothing is kept.
    func apply(_ changes: ChangeSet) throws {
        do {
            try write(changes.profile, ProfileRow.self)
            try write(changes.goals, GoalRow.self)
            try write(changes.activities, ActivityRow.self)
            try write(changes.plan, PlanItemRow.self)
            try write(changes.series, PlanSeriesRow.self)
            try write(changes.sessions, SessionRow.self)
            try write(changes.reflections, ReflectionRow.self)
            try write(changes.suggestions, SuggestionRow.self)
            try write(changes.experiments, ExperimentRow.self)
            try write(changes.assignments, AssignmentRow.self)
            try write(changes.observations, ObservationRow.self)
            try write(changes.memories, MemoryRow.self)
            try write(changes.assets, AssetRow.self)
            try write(changes.capsules, CapsuleRow.self)
            try write(changes.weekNotes, WeekNoteRow.self)
            try write(changes.milestones, MilestoneRow.self)
            try write(changes.scenarios, ScenarioRow.self)
            try write(changes.challenges, ChallengeRow.self)
            try write(changes.aliases, AliasRow.self)
            try write(changes.intents, IntentPlanRow.self)
            try write(changes.events, EventRow.self)
            try write(changes.tasks, SchoolTaskRow.self)
            try write(changes.workBlocks, WorkBlockRow.self)
            try write(changes.routines, RoutineRow.self)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    /// Swaps every record for the given workspace, or leaves everything as it was.
    func replaceAll(with workspace: Workspace) throws {
        let current = try load().workspace
        var target = workspace
        let difference = target.reconcile(against: current ?? Workspace(now: workspace.profile.createdAt), now: Date())
        // One transaction: every incoming record as written, plus removal of everything else.
        var changes = Self.verbatim(workspace)
        if let current, current.profile.id != workspace.profile.id { changes.profile.deletes = [current.profile.recordKey] }
        changes.goals.deletes = difference.goals.deletes
        changes.activities.deletes = difference.activities.deletes
        changes.plan.deletes = difference.plan.deletes
        changes.series.deletes = difference.series.deletes
        changes.sessions.deletes = difference.sessions.deletes
        changes.reflections.deletes = difference.reflections.deletes
        changes.suggestions.deletes = difference.suggestions.deletes
        changes.experiments.deletes = difference.experiments.deletes
        changes.assignments.deletes = difference.assignments.deletes
        changes.observations.deletes = difference.observations.deletes
        changes.memories.deletes = difference.memories.deletes
        changes.assets.deletes = difference.assets.deletes
        changes.capsules.deletes = difference.capsules.deletes
        changes.weekNotes.deletes = difference.weekNotes.deletes
        changes.milestones.deletes = difference.milestones.deletes
        changes.scenarios.deletes = difference.scenarios.deletes
        changes.challenges.deletes = difference.challenges.deletes
        changes.aliases.deletes = difference.aliases.deletes
        changes.intents.deletes = difference.intents.deletes
        changes.events.deletes = difference.events.deletes
        changes.tasks.deletes = difference.tasks.deletes
        changes.workBlocks.deletes = difference.workBlocks.deletes
        changes.routines.deletes = difference.routines.deletes
        try apply(changes)
    }

    func eraseAll() throws {
        do {
            try clear(ProfileRow.self); try clear(GoalRow.self); try clear(ActivityRow.self)
            try clear(PlanItemRow.self); try clear(PlanSeriesRow.self); try clear(SessionRow.self)
            try clear(ReflectionRow.self); try clear(SuggestionRow.self); try clear(ExperimentRow.self)
            try clear(AssignmentRow.self); try clear(ObservationRow.self); try clear(MemoryRow.self)
            try clear(AssetRow.self); try clear(CapsuleRow.self); try clear(WeekNoteRow.self)
            try clear(MilestoneRow.self); try clear(ScenarioRow.self); try clear(ChallengeRow.self)
            try clear(AliasRow.self); try clear(IntentPlanRow.self); try clear(EventRow.self)
            try clear(SchoolTaskRow.self); try clear(WorkBlockRow.self); try clear(RoutineRow.self)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    // MARK: Generic helpers

    private func read<Row: StoredRow>(_ type: Row.Type, _ damaged: inout Int) throws -> [Row.Value] {
        let decoder = JSONDecoder()
        var values: [Row.Value] = []
        // Sorted here, not by the database. In an optimized build SwiftData can't match `\Row.createdAt`,
        // a key path made through the protocol, to a column, and it stops the app at launch.
        let rows = try modelContext.fetch(FetchDescriptor<Row>()).map { (createdAt: $0.createdAt, payload: $0.payload) }
        for row in rows.sorted(by: { $0.createdAt < $1.createdAt }) {
            if let value = try? decoder.decode(Row.Value.self, from: row.payload) { values.append(value) } else { damaged += 1 }
        }
        return values
    }

    private func write<Row: StoredRow>(_ changes: RecordChanges<Row.Value>, _ type: Row.Type) throws {
        guard !changes.isEmpty else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // Small batches keep the generated SQL within SQLite's variable limit.
        for batch in changes.upserts.chunked(500) {
            let existing = try modelContext.fetch(FetchDescriptor<Row>(predicate: Row.matching(batch.map(\.recordKey))))
            let byKey = Dictionary(existing.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            for value in batch {
                let payload = try encoder.encode(value)
                let row = byKey[value.recordKey] ?? {
                    let new = Row(key: value.recordKey, createdAt: value.createdAt, payload: payload)
                    modelContext.insert(new)
                    return new
                }()
                row.payload = payload
                row.createdAt = value.createdAt
                row.modifiedAt = value.modifiedAt
                row.index(value)
            }
        }
        for batch in changes.deletes.chunked(500) {
            for row in try modelContext.fetch(FetchDescriptor<Row>(predicate: Row.matching(Array(batch)))) { modelContext.delete(row) }
        }
    }

    private func clear<Row: StoredRow>(_ type: Row.Type) throws {
        for row in try modelContext.fetch(FetchDescriptor<Row>()) { modelContext.delete(row) }
    }

    private static func verbatim(_ workspace: Workspace) -> ChangeSet {
        var set = ChangeSet()
        set.profile.upserts = [workspace.profile]
        set.goals.upserts = workspace.goals
        set.activities.upserts = workspace.activities
        set.plan.upserts = workspace.plan
        set.series.upserts = workspace.series
        set.sessions.upserts = workspace.sessions
        set.reflections.upserts = workspace.reflections
        set.suggestions.upserts = workspace.suggestions
        set.experiments.upserts = workspace.experiments
        set.assignments.upserts = workspace.assignments
        set.observations.upserts = workspace.observations
        set.memories.upserts = workspace.memories
        set.assets.upserts = workspace.assets
        set.capsules.upserts = workspace.capsules
        set.weekNotes.upserts = workspace.weekNotes
        set.milestones.upserts = workspace.milestones
        set.scenarios.upserts = workspace.scenarios
        set.challenges.upserts = workspace.challenges
        set.aliases.upserts = workspace.aliases
        set.intents.upserts = workspace.intents
        set.events.upserts = workspace.events
        set.tasks.upserts = workspace.tasks
        set.workBlocks.upserts = workspace.workBlocks
        set.routines.upserts = workspace.routines
        return set
    }
}

extension Array {
    func chunked(_ size: Int) -> [ArraySlice<Element>] {
        stride(from: 0, to: count, by: size).map { self[$0..<Swift.min($0 + size, count)] }
    }
}
