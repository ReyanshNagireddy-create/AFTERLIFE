import Foundation

/// Everything the app knows, as one immutable-by-copy value. Views read it, engines compute from
/// it, and a change is saved by comparing two of them.
struct Workspace: Codable, Equatable, Sendable {
    var profile: Profile
    var goals: [Goal] = []
    /// Custom activities plus edits and hidden flags for catalog entries.
    var activities: [ActivityItem] = []
    var plan: [PlanItem] = []
    var series: [PlanSeries] = []
    var sessions: [SessionRecord] = []
    var reflections: [UsageReflection] = []
    var suggestions: [SuggestionEvent] = []
    var experiments: [Experiment] = []
    var assignments: [TrialAssignment] = []
    var observations: [TrialObservation] = []
    var memories: [Memory] = []
    var assets: [MediaAsset] = []
    var capsules: [TimeCapsule] = []
    var weekNotes: [WeekNote] = []
    var milestones: [Milestone] = []
    var scenarios: [SavedScenario] = []
    var challenges: [Challenge] = []

    init(now: Date) { profile = Profile(now: now) }

    init(profile: Profile) { self.profile = profile }
}

struct RecordChanges<Value: Record>: Sendable {
    var upserts: [Value] = []
    var deletes: [String] = []
    var isEmpty: Bool { upserts.isEmpty && deletes.isEmpty }
}

/// The difference between two workspaces, written to storage in one transaction.
struct ChangeSet: Sendable {
    var profile = RecordChanges<Profile>()
    var goals = RecordChanges<Goal>()
    var activities = RecordChanges<ActivityItem>()
    var plan = RecordChanges<PlanItem>()
    var series = RecordChanges<PlanSeries>()
    var sessions = RecordChanges<SessionRecord>()
    var reflections = RecordChanges<UsageReflection>()
    var suggestions = RecordChanges<SuggestionEvent>()
    var experiments = RecordChanges<Experiment>()
    var assignments = RecordChanges<TrialAssignment>()
    var observations = RecordChanges<TrialObservation>()
    var memories = RecordChanges<Memory>()
    var assets = RecordChanges<MediaAsset>()
    var capsules = RecordChanges<TimeCapsule>()
    var weekNotes = RecordChanges<WeekNote>()
    var milestones = RecordChanges<Milestone>()
    var scenarios = RecordChanges<SavedScenario>()
    var challenges = RecordChanges<Challenge>()

    var isEmpty: Bool {
        profile.isEmpty && goals.isEmpty && activities.isEmpty && plan.isEmpty && series.isEmpty
            && sessions.isEmpty && reflections.isEmpty && suggestions.isEmpty && experiments.isEmpty
            && assignments.isEmpty && observations.isEmpty && memories.isEmpty && assets.isEmpty
            && capsules.isEmpty && weekNotes.isEmpty && milestones.isEmpty && scenarios.isEmpty
            && challenges.isEmpty
    }
}

extension Workspace {
    /// Stamps changed records with `now` and returns what storage needs to do to match.
    mutating func reconcile(against old: Workspace, now: Date) -> ChangeSet {
        var set = ChangeSet()
        var profiles = [profile]
        set.profile = Self.diff([old.profile], &profiles, now)
        profile = profiles[0]
        set.goals = Self.diff(old.goals, &goals, now)
        set.activities = Self.diff(old.activities, &activities, now)
        set.plan = Self.diff(old.plan, &plan, now)
        set.series = Self.diff(old.series, &series, now)
        set.sessions = Self.diff(old.sessions, &sessions, now)
        set.reflections = Self.diff(old.reflections, &reflections, now)
        set.suggestions = Self.diff(old.suggestions, &suggestions, now)
        set.experiments = Self.diff(old.experiments, &experiments, now)
        set.assignments = Self.diff(old.assignments, &assignments, now)
        set.observations = Self.diff(old.observations, &observations, now)
        set.memories = Self.diff(old.memories, &memories, now)
        set.assets = Self.diff(old.assets, &assets, now)
        set.capsules = Self.diff(old.capsules, &capsules, now)
        set.weekNotes = Self.diff(old.weekNotes, &weekNotes, now)
        set.milestones = Self.diff(old.milestones, &milestones, now)
        set.scenarios = Self.diff(old.scenarios, &scenarios, now)
        set.challenges = Self.diff(old.challenges, &challenges, now)
        return set
    }

    private static func diff<T: Record>(_ old: [T], _ new: inout [T], _ now: Date) -> RecordChanges<T> {
        // Untouched arrays share storage, so this comparison is constant time for them.
        guard old != new else { return RecordChanges() }
        var changes = RecordChanges<T>()
        var previous = Dictionary(old.map { ($0.recordKey, $0) }, uniquingKeysWith: { first, _ in first })
        for index in new.indices {
            let key = new[index].recordKey
            if let before = previous.removeValue(forKey: key) {
                guard before != new[index] else { continue }
                new[index].modifiedAt = now
            }
            changes.upserts.append(new[index])
        }
        changes.deletes = Array(previous.keys)
        return changes
    }
}

extension Array where Element: Record {
    subscript(key key: String) -> Element? { first { $0.recordKey == key } }

    mutating func upsert(_ value: Element) {
        if let index = firstIndex(where: { $0.recordKey == value.recordKey }) {
            self[index] = value
        } else {
            append(value)
        }
    }
}

extension Array where Element: Record & Identifiable, Element.ID == UUID {
    subscript(id id: UUID?) -> Element? {
        guard let id else { return nil }
        return first { $0.id == id }
    }

    mutating func update(_ id: UUID?, _ change: (inout Element) -> Void) {
        guard let id, let index = firstIndex(where: { $0.id == id }) else { return }
        change(&self[index])
    }
}

extension Workspace {
    var activeGoals: [Goal] { goals.filter(\.isActive) }
    var openSession: SessionRecord? { sessions.first { $0.status.isOpen } }
    var confirmedSessions: [SessionRecord] { sessions.filter(\.isConfirmed) }

    /// At most one experiment is active or paused at a time.
    var currentExperiment: Experiment? {
        experiments.first { $0.status == .active || $0.status == .paused }
    }

    func moments(in range: DayRange) -> [SessionRecord] {
        sessions.filter { $0.isMoment && range.contains($0.day) }.sorted { $0.startedAt < $1.startedAt }
    }

    func assignments(for experimentID: UUID) -> [TrialAssignment] {
        assignments.filter { $0.experimentID == experimentID }.sorted { $0.day < $1.day }
    }

    func observations(for experimentID: UUID) -> [TrialObservation] {
        observations.filter { $0.experimentID == experimentID }
    }

    func plan(on day: LocalDay) -> [PlanItem] {
        plan.filter { $0.day == day && $0.status != .removed }
            .sorted { ($0.order, $0.createdAt) < ($1.order, $1.createdAt) }
    }

    /// The first day anything was recorded. Days before it are "before you started", not zero.
    var firstRecordedDay: LocalDay? {
        [sessions.lazy.filter(\.isConfirmed).map(\.day).min(), reflections.lazy.map(\.day).min()]
            .compactMap { $0 }.min()
    }
}
