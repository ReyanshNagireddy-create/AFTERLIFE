import Foundation

struct SuggestionRequest: Equatable, Sendable {
    var minutes: Int
    var energy: EnergyLevel?
    var place: PlaceContext = .anywhere
    var now: Date
    var day: LocalDay
    var dayPart: DayPart
}

/// Counts and decayed weights behind one "worth my time" estimate.
struct PreferenceEvidence: Equatable, Sendable {
    var yes = 0
    var no = 0
    var positiveWeight = 0.0
    var negativeWeight = 0.0
    var firstDay: LocalDay?

    var count: Int { yes + no }
    /// Posterior mean of a Beta(2, 2) prior.
    var mean: Double { (2 + positiveWeight) / (4 + positiveWeight + negativeWeight) }
}

struct RankedActivity: Identifiable, Equatable, Sendable {
    var activity: ActivityItem
    /// How long the session would run in the time available.
    var minutes: Int
    var goal: Goal?
    var factors: [RankFactor: Double]
    var penalty: Double
    var score: Double
    var activityEvidence: PreferenceEvidence
    var contextEvidence: PreferenceEvidence

    var id: String { activity.id }

    /// Factors that pushed this choice up, strongest first. 0.5 is neutral for every factor.
    var strongestFactors: [RankFactor] {
        var pushes: [(factor: RankFactor, amount: Double)] = []
        for factor in RankFactor.allCases {
            let weight = Recommender.weights[factor] ?? 0
            let amount = weight * ((factors[factor] ?? 0.5) - 0.5)
            if amount > 0.0001 { pushes.append((factor, amount)) }
        }
        pushes.sort { a, b in
            a.amount == b.amount ? a.factor.rawValue < b.factor.rawValue : a.amount > b.amount
        }
        return pushes.map(\.factor)
    }
}

/// Transparent on-device ranking. No model file, no network, no randomness: the same history and
/// the same choices always give the same order.
enum Recommender {
    static let version = "rank-1"
    static let weights: [RankFactor: Double] = [.preference: 0.45, .goal: 0.25, .energy: 0.15, .time: 0.10, .novelty: 0.05]
    static let halfLifeDays = 28.0
    static let activityShare = 0.65
    static let repetitionPenalty = 0.08
    static let evidenceForClaims = 5
    static let tooHardDays = 14
    static let noveltyDays = 14.0

    struct Evidence: Sendable {
        var byActivity: [String: PreferenceEvidence] = [:]
        var byContext: [ContextKey: PreferenceEvidence] = [:]
        var lastDone: [String: LocalDay] = [:]
    }

    struct ContextKey: Hashable, Sendable {
        var area: Area
        var part: DayPart
    }

    static func decay(ageInDays: Double) -> Double { pow(0.5, max(0, ageInDays) / halfLifeDays) }

    /// Rebuilt from confirmed sessions every time, so an edit or deletion is reflected at once.
    static func evidence(from sessions: [SessionRecord], cutoff: Date?, now: Date) -> Evidence {
        var result = Evidence()
        for session in sessions where session.isConfirmed {
            let moment = session.endedAt ?? session.startedAt
            if let cutoff, moment < cutoff { continue }
            if let id = session.activity.activityID, session.isMoment {
                result.lastDone[id] = max(result.lastDone[id] ?? session.day, session.day)
            }
            guard let rating = session.rating, rating != .unsure else { continue }
            let weight = decay(ageInDays: now.timeIntervalSince(moment) / 86_400)
            func add(_ evidence: inout PreferenceEvidence) {
                if rating == .yes { evidence.yes += 1; evidence.positiveWeight += weight }
                else { evidence.no += 1; evidence.negativeWeight += weight }
                evidence.firstDay = min(evidence.firstDay ?? session.day, session.day)
            }
            if let id = session.activity.activityID { add(&result.byActivity[id, default: PreferenceEvidence()]) }
            add(&result.byContext[ContextKey(area: session.activity.area, part: session.dayPart), default: PreferenceEvidence()])
        }
        return result
    }

    static func rank(_ workspace: Workspace, for request: SuggestionRequest,
                     excluding shown: Set<String> = [], previous: String? = nil) -> [RankedActivity] {
        let personalize = workspace.profile.personalize
        let evidence = personalize
            ? evidence(from: workspace.sessions, cutoff: workspace.profile.learningCutoff, now: request.now)
            : Evidence()
        let declined = personalize ? recentlyDeclined(workspace.suggestions, request: request) : []
        let previous = personalize ? previous : nil
        let goals = workspace.activeGoals

        return Catalog.resolved(with: workspace.activities)
            .filter { isEligible($0, for: request) && !shown.contains($0.id) && !declined.contains($0.id) }
            .map { activity in
                let own = evidence.byActivity[activity.id] ?? PreferenceEvidence()
                let context = evidence.byContext[ContextKey(area: activity.area, part: request.dayPart)] ?? PreferenceEvidence()
                let match = goalMatch(activity, goals: goals)
                let factors: [RankFactor: Double] = [
                    .preference: activityShare * own.mean + (1 - activityShare) * context.mean,
                    .goal: match.value,
                    .energy: energyFit(needs: activity.energy, has: request.energy),
                    .time: timeFit(suggested: activity.suggestedMinutes, available: request.minutes),
                    .novelty: personalize ? novelty(evidence.lastDone[activity.id], on: request.day) : 0.5
                ]
                let penalty = previous == activity.id ? repetitionPenalty : 0
                var score = -penalty
                for factor in RankFactor.allCases { score += (weights[factor] ?? 0) * (factors[factor] ?? 0.5) }
                return RankedActivity(
                    activity: activity,
                    minutes: max(activity.minMinutes, min(request.minutes, activity.suggestedMinutes)),
                    goal: match.goal, factors: factors, penalty: penalty, score: score,
                    activityEvidence: own, contextEvidence: context)
            }
            .sorted { a, b in
                abs(a.score - b.score) < 1e-9 ? a.id < b.id : a.score > b.score
            }
    }

    static func isEligible(_ activity: ActivityItem, for request: SuggestionRequest) -> Bool {
        guard !activity.isHidden, activity.minMinutes <= request.minutes else { return false }
        return request.place == .anywhere || activity.places.isEmpty
            || activity.places.contains(.anywhere) || activity.places.contains(request.place)
    }

    /// "Too hard" rests an idea for two weeks. "Wrong time" rests it for this part of today.
    static func recentlyDeclined(_ events: [SuggestionEvent], request: SuggestionRequest) -> Set<String> {
        Set(events.compactMap { event in
            switch event.feedback {
            case .tooHard where request.day - event.day < tooHardDays && request.day >= event.day: event.shownID
            case .wrongTime where event.day == request.day && event.dayPart == request.dayPart: event.shownID
            default: nil
            }
        })
    }

    /// A direct link beats a shared area. An idea that only shares the area moves up a little but is
    /// never described as part of the goal or logged to it. No goals at all is neutral.
    static func goalMatch(_ activity: ActivityItem, goals: [Goal]) -> (value: Double, goal: Goal?) {
        guard !goals.isEmpty else { return (0.5, nil) }
        func strength(_ goal: Goal) -> Double { 0.4 + 0.2 * Double(goal.priority.rawValue) }
        func best(_ list: [Goal]) -> Goal? {
            list.max { a, b in
                a.priority == b.priority ? a.createdAt > b.createdAt : a.priority.rawValue < b.priority.rawValue
            }
        }
        if let goal = best(goals.filter { activity.goalIDs.contains($0.id) }) { return (strength(goal), goal) }
        let related = goals.filter { $0.area == activity.area && $0.area != .custom }
        if let goal = best(related.filter { suits(activity, $0) }) { return (strength(goal) - 0.1, goal) }
        if let goal = best(related) { return (strength(goal) - 0.3, nil) }
        return (0.2, nil)
    }

    private static func suits(_ activity: ActivityItem, _ goal: Goal) -> Bool {
        guard !activity.isCustom, let stems = Catalog.topics[activity.id] else { return !activity.isCustom }
        let words = (goal.title + " " + goal.firstAction).lowercased().split { !$0.isLetter }
        return stems.contains { stem in words.contains { $0.hasPrefix(stem) } }
    }

    static func energyFit(needs: EnergyLevel, has: EnergyLevel?) -> Double {
        guard let has else { return 0.5 }
        switch has.rawValue - needs.rawValue {
        case 0: return 1
        case 1...: return 0.7
        case -1: return 0.25
        default: return 0
        }
    }

    static func timeFit(suggested: Int, available: Int) -> Double {
        Double(min(suggested, available)) / Double(max(suggested, available, 1))
    }

    static func novelty(_ last: LocalDay?, on day: LocalDay) -> Double {
        guard let last else { return 1 }
        return min(1, max(0, Double(day - last) / noveltyDays))
    }
}

// MARK: - Explanations

extension RankedActivity {
    /// One sentence built from the factors that really decided the ranking.
    func reason(minutes available: Int) -> String {
        if strongestFactors.prefix(2).contains(.preference) {
            if activityEvidence.count >= Recommender.evidenceForClaims, let since = activityEvidence.firstDay {
                return String(localized: "You marked this worth your time \(activityEvidence.yes) of \(activityEvidence.count) times since \(Phrase.shortDate(since)).")
            }
            if contextEvidence.count >= Recommender.evidenceForClaims, let since = contextEvidence.firstDay {
                return String(localized: "Similar activities at this time of day were worth it \(contextEvidence.yes) of \(contextEvidence.count) times since \(Phrase.shortDate(since)).")
            }
        }
        if let goal { return String(localized: "Fits your \(Phrase.minutes(available)) and your goal, “\(goal.title)”.") }
        if activity.area == .rest { return String(localized: "Fits your \(Phrase.minutes(available)). Rest counts too.") }
        return String(localized: "Fits your \(Phrase.minutes(available)).")
    }

    /// Plain statements for the "Why this?" sheet, in ranking order.
    func details(request: SuggestionRequest, personalized: Bool) -> [ReasonDetail] {
        var list: [ReasonDetail] = []
        if let goal {
            list.append(.init(factor: .goal, text: String(localized: "It belongs to your goal, “\(goal.title)”, which you set to \(goal.priority.title.lowercased()) priority.")))
        } else {
            list.append(.init(factor: .goal, text: String(localized: "It isn’t linked to one of your goals.")))
        }
        if let energy = request.energy {
            list.append(.init(factor: .energy, text: String(localized: "You chose \(energy.title.lowercased()) energy. This needs \(activity.energy.title.lowercased()).")))
        } else {
            list.append(.init(factor: .energy, text: String(localized: "You didn’t choose an energy level, so energy didn’t affect the order.")))
        }
        list.append(.init(factor: .time, text: String(localized: "It usually takes \(Phrase.minutes(activity.suggestedMinutes)). You have \(Phrase.minutes(request.minutes)).")))
        if personalized {
            if activityEvidence.count > 0, let since = activityEvidence.firstDay {
                list.append(.init(factor: .preference, text: String(localized: "You rated it \(activityEvidence.count) times since \(Phrase.shortDate(since)): \(activityEvidence.yes) worth it, \(activityEvidence.no) not.")))
            } else {
                list.append(.init(factor: .preference, text: String(localized: "You haven’t rated this one yet, so your ratings didn’t move it.")))
            }
            if contextEvidence.count > 0 {
                list.append(.init(factor: .preference, text: String(localized: "Similar activities at this time of day: \(contextEvidence.yes) worth it, \(contextEvidence.no) not.")))
            }
            if penalty > 0 {
                list.append(.init(factor: .novelty, text: String(localized: "You saw it last time too, so it moved down slightly.")))
            }
        } else {
            list.append(.init(factor: .preference, text: String(localized: "Personalized suggestions are off. Only your current choices count.")))
        }
        let order = strongestFactors
        return list.enumerated().sorted { a, b in
            let x = order.firstIndex(of: a.element.factor) ?? 99, y = order.firstIndex(of: b.element.factor) ?? 99
            return x == y ? a.offset < b.offset : x < y
        }.map(\.element)
    }
}

struct ReasonDetail: Identifiable, Equatable, Sendable {
    var factor: RankFactor
    var text: String
    var id: String { text }
}

/// How suggestions have worked out in practice. Describes only what was shown and chosen.
struct SuggestionHealth: Equatable, Sendable {
    var shown = 0
    var accepted = 0
    var declined = 0
    var unanswered = 0
    var rated = 0
    var worthwhile = 0
    var unrated = 0

    init(_ workspace: Workspace) {
        for event in workspace.suggestions {
            shown += 1
            switch event.feedback {
            case .none: unanswered += 1
            case .some(let feedback) where feedback.isDecline: declined += 1
            case .some: accepted += 1
            }
        }
        for session in workspace.sessions where session.isMoment {
            switch session.rating {
            case .yes: rated += 1; worthwhile += 1
            case .no: rated += 1
            case .unsure, .none: unrated += 1
            }
        }
    }
}
