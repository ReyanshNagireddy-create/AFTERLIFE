import Foundation

/// A small, readable model of which reminders someone finds helpful. It learns only from their own
/// "Helpful?" answers. Silence, early finishes and shorter phone use teach it nothing.
enum CueLearner {
    static let policy = "cue-1"
    static let prior = 2.0
    static let halfLife = 28.0
    static let blend = 8.0
    static let explorationShare = 0.1
    /// Ratings needed before a sentence about them is shown.
    static let minimumForClaim = 5

    struct Rating: Equatable, Sendable {
        var planID: UUID
        var cue: CueKind
        var context: CueContext
        var helpful: Bool
        var at: Date
    }

    struct Estimate: Equatable, Sendable, Identifiable {
        var cue: CueKind
        var mean: Double
        var pooledMean: Double
        var contextMean: Double
        var contextWeight: Double
        var effective: Double
        var yes: Int
        var total: Int
        /// Roughly the middle 80% of what the true share could be.
        var low: Double
        var high: Double
        var id: String { cue.rawValue }
    }

    // MARK: Evidence

    /// Ratings allowed to teach: this generation, not forgotten, answered, and seen before `now`.
    static func ratings(_ plans: [IntentPlan], generation: Int, before now: Date) -> [Rating] {
        plans.compactMap { plan in
            guard let helpful = plan.helpful, let at = plan.ratedAt, at <= now, plan.cue.generation == generation, !plan.isForgotten else { return nil }
            return Rating(planID: plan.id, cue: plan.cue.kind, context: plan.cue.context, helpful: helpful, at: at)
        }
    }

    static func estimate(_ cue: CueKind, in context: CueContext, from ratings: [Rating], now: Date) -> Estimate {
        func tally(_ list: [Rating]) -> (yes: Double, no: Double) {
            list.reduce(into: (0, 0)) { sum, rating in
                let weight = pow(0.5, max(0, now.timeIntervalSince(rating.at)) / 86_400 / halfLife)
                if rating.helpful { sum.0 += weight } else { sum.1 += weight }
            }
        }
        let mine = ratings.filter { $0.cue == cue }
        let all = tally(mine), near = tally(mine.filter { $0.context.matches(context) })
        let pooled = (prior + all.yes) / (2 * prior + all.yes + all.no)
        let local = (prior + near.yes) / (2 * prior + near.yes + near.no)
        let effective = near.yes + near.no
        let weight = effective / (effective + blend)
        let mean = weight * local + (1 - weight) * pooled
        let strength = 2 * prior + all.yes + all.no
        let spread = 1.28 * (mean * (1 - mean) / (strength + 1)).squareRoot()
        return Estimate(cue: cue, mean: mean, pooledMean: pooled, contextMean: local, contextWeight: weight, effective: all.yes + all.no,
                        yes: mine.filter(\.helpful).count, total: mine.count, low: max(0, mean - spread), high: min(1, mean + spread))
    }

    // MARK: Choosing

    static func eligible(_ settings: AttentionSettings) -> [CueKind] {
        var list = CueKind.rotating.filter { settings.approvedCues.contains($0) }
        if settings.nextActivity.trimmingCharacters(in: .whitespaces).isEmpty { list.removeAll { $0 == .nextActivity } }
        // Naming the reason on a locked screen needs its own yes.
        if !settings.showsPurposeOnLockScreen { list.removeAll { $0 == .purposeReminder } }
        if settings.includesNoReminder { list.append(.off) }
        if !list.contains(settings.cue) { list.insert(settings.cue, at: 0) }
        return list
    }

    /// The best-rated allowed cue. Ties go to the person's own setting.
    static func best(_ estimates: [Estimate], default own: CueKind) -> CueKind {
        guard let top = estimates.map(\.mean).max() else { return own }
        let leaders = estimates.filter { top - $0.mean < 1e-9 }.map(\.cue)
        return leaders.contains(own) ? own : leaders.first ?? own
    }

    /// Picks the cue for one plan. With rotation off it is always exactly what the person chose.
    static func decide(settings: AttentionSettings, plans: [IntentPlan], context: CueContext, now: Date, day: LocalDay, zone: TimeZone,
                       random: inout some RandomNumberGenerator) -> CueDecision {
        let generation = settings.learningGeneration
        func decision(_ kind: CueKind, _ reason: CueReason, _ list: [CueKind], _ probability: Double) -> CueDecision {
            CueDecision(kind: kind, baseline: settings.cue, reason: reason, policy: policy, eligible: list, probability: probability, context: context, generation: generation)
        }
        // A requested "off" is a choice too, so rotation never brings a reminder back.
        guard settings.explores, !settings.explorationPaused, settings.cue != .off else { return decision(settings.cue, .yourChoice, [settings.cue], 1) }
        let list = eligible(settings)
        let known = settings.learns ? ratings(plans, generation: generation, before: now) : []
        let leader = best(list.map { estimate($0, in: context, from: known, now: now) }, default: settings.cue)
        let others = list.filter { $0 != leader }
        let triedToday = plans.contains { $0.cue.reason == .trying && $0.day == day }
        guard !others.isEmpty, !triedToday else { return decision(leader, leader == settings.cue ? .yourChoice : .learned, list, 1) }
        if Double.random(in: 0..<1, using: &random) < explorationShare {
            let pick = others[Int.random(in: 0..<others.count, using: &random)]
            return decision(pick, .trying, list, explorationShare / Double(others.count))
        }
        return decision(leader, leader == settings.cue ? .yourChoice : .learned, list, 1 - explorationShare)
    }

    // MARK: What it can honestly say

    struct Finding: Equatable, Sendable, Identifiable {
        var cue: CueKind
        var dayPart: DayPart
        var helpful: Int
        var total: Int
        var planIDs: [UUID]
        var firstDay: LocalDay
        var lastDay: LocalDay
        var id: String { cue.rawValue + "." + dayPart.rawValue }
    }

    /// Plain counts by cue and time of day, one answer per day. Hidden until there are enough.
    static func findings(_ plans: [IntentPlan], generation: Int, now: Date) -> [Finding] {
        let ids = Set(ratings(plans, generation: generation, before: now).map(\.planID))
        let rated = plans.filter { ids.contains($0.id) }.sorted { $0.startedAt < $1.startedAt }
        return Dictionary(grouping: rated) { Pair(cue: $0.cue.kind, part: $0.cue.context.dayPart) }.compactMap { key, list in
            var lastOfDay: [LocalDay: IntentPlan] = [:]
            for plan in list { lastOfDay[plan.day] = plan }
            let days = lastOfDay.keys.sorted()
            guard days.count >= minimumForClaim, let first = days.first, let last = days.last else { return nil }
            return Finding(cue: key.cue, dayPart: key.part, helpful: lastOfDay.values.filter { $0.helpful == true }.count, total: days.count,
                           planIDs: list.map(\.id), firstDay: first, lastDay: last)
        }
        .sorted { ($0.total, $0.id) > ($1.total, $1.id) }
    }

    private struct Pair: Hashable { var cue: CueKind; var part: DayPart }

    // MARK: Context

    /// Only what is known at this moment. Later answers can't reach back into it.
    static func context(purposeID: String, minutes: Int, workspace: Workspace, now: Date, zone: TimeZone) -> CueContext {
        let settings = workspace.profile.attention, day = LocalDay(now, in: zone)
        let recent = workspace.intents.filter { $0.startedAt < now && $0.ending != nil }.suffix(20)
        let extended = recent.filter { !$0.extensions.isEmpty }.count
        let share = recent.isEmpty ? 0 : Double(extended) / Double(recent.count)
        let known = ratings(workspace.intents, generation: settings.learningGeneration, before: now)
        let minute = minuteOfDay(now, zone)
        let routine = workspace.routines.first { block in
            (block.happens(on: day) && (block.startMinute..<block.endMinute).contains(minute))
                || (block.endMinute > 1440 && block.happens(on: day - 1) && minute + 1440 < block.endMinute)
        }?.kind
        var deadline: DeadlineBand?
        if settings.usesSchoolContext {
            let next = workspace.tasks.filter { $0.archivedAt == nil && $0.currentSubmission == nil }.compactMap { $0.due?.day }.filter { $0 >= day }.min()
            deadline = next.map { $0 == day ? .today : $0 - day <= 2 ? .soon : .later }
        }
        return CueContext(purposeID: purposeID, duration: DurationBand(minutes: minutes), dayPart: DayPart(now, in: zone),
                          isWeekend: day.weekday == .saturday || day.weekday == .sunday, routine: routine, deadline: deadline,
                          extends: share < 0.2 ? .rarely : share < 0.5 ? .sometimes : .often,
                          ratedBefore: known.count, helpfulBefore: known.filter(\.helpful).count)
    }

    static func minuteOfDay(_ date: Date, _ zone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
