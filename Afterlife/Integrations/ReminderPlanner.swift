import Foundation

struct PlannedReminder: Equatable, Sendable, Identifiable {
    enum Kind: Int, Sendable, Comparable {
        case intent, session, plan, capsule, experiment, planning, recap
        static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
        /// Ones the app offers on its own. Timers and planned times were asked for directly.
        var isProactive: Bool { self != .session && self != .plan && self != .intent }
    }
    enum Sound: Sendable { case none, system, bell }
    var id: String
    var kind: Kind
    var fire: Date
    var title: String
    var body: String
    var link: URL
    var sound = Sound.none
    /// Set for screen-use plans. A button on an older revision does nothing.
    var planID: UUID?
    var revision = 0
}

/// Decides what should be scheduled for the next week. Pure, so the whole schedule can be
/// rebuilt and compared at any time instead of being patched.
enum ReminderPlanner {
    static let prefix = "afterlife."
    static let horizonDays = 7

    static func plan(_ workspace: Workspace, now: ClockReading, timeZone: TimeZone) -> [PlannedReminder] {
        let settings = workspace.profile.reminders
        let today = LocalDay(now.wall, in: timeZone)
        let days = (0..<horizonDays).map { today + $0 }
        var direct: [PlannedReminder] = []
        var proactive: [(day: LocalDay, reminder: PlannedReminder)] = []

        if settings.sessionFinish, let session = workspace.openSession, session.status == .running {
            let left = SessionEngine.remaining(session, at: now)
            if left > 0 {
                direct.append(.init(id: prefix + "session", kind: .session, fire: now.wall.addingTimeInterval(Double(left)),
                                    title: String(localized: "Time’s up"), body: String(localized: "How did it go?"),
                                    link: DeepLink.session(session.id).url, sound: .system))
            }
        }
        if let plan = workspace.activeIntent, let reminder = intentReminder(plan, settings: workspace.profile.attention, now: now) { direct.append(reminder) }
        for item in workspace.plan where item.reminder && item.status == .planned && days.contains(item.day) {
            guard let minute = item.minuteOfDay else { continue }
            direct.append(.init(id: prefix + "plan." + item.id.uuidString, kind: .plan, fire: item.day.date(minuteOfDay: minute, in: timeZone),
                                title: String(localized: "You planned something for now"), body: String(localized: "Open Afterlife to start."),
                                link: DeepLink.plan.url))
        }

        func offer(_ day: LocalDay, _ minute: Int, _ kind: PlannedReminder.Kind, _ id: String, _ title: String, _ body: String, _ link: DeepLink) {
            let allowed = allowedMinute(minute, settings: settings)
            proactive.append((day, .init(id: prefix + id, kind: kind, fire: day.date(minuteOfDay: allowed, in: timeZone), title: title, body: body, link: link.url)))
        }
        if settings.dailyPlanning {
            for day in days {
                offer(day, settings.dailyPlanningMinute, .planning, "planning.\(day.number)", String(localized: "Got a little time today?"),
                      String(localized: "Pick one thing, or choose rest."), .today(minutes: nil))
            }
        }
        if settings.experimentCheckIn, let experiment = workspace.currentExperiment, experiment.status == .active {
            let observed = Set(workspace.observations(for: experiment.id).filter { $0.value != nil }.map(\.assignmentID))
            for slot in workspace.assignments(for: experiment.id) where days.contains(slot.day) && !observed.contains(slot.id) {
                offer(slot.day, min(23 * 60, (slot.plannedMinute ?? 18 * 60) + 60), .experiment, "experiment.\(slot.day.number)",
                      String(localized: "Your experiment has a check-in today"), String(localized: "It takes one tap."), .experiment(experiment.id))
            }
        }
        if settings.weeklyRecap {
            let week = DayRange.week(containing: today, startingOn: workspace.profile.weekStart)
            if !workspace.moments(in: week).isEmpty {
                offer(week.last + 1, 10 * 60, .recap, "recap.\(week.first.number)", String(localized: "Your weekly recap is ready"),
                      String(localized: "A short look back, whenever you like."), .recap(week.first))
            }
        }
        if settings.capsules {
            for capsule in workspace.capsules where capsule.openedAt == nil && days.contains(capsule.revealDay) {
                offer(capsule.revealDay, 10 * 60, .capsule, "capsule.\(capsule.id.uuidString)", String(localized: "A note from you is ready"),
                      String(localized: "You asked to see it today."), .capsule(capsule.id))
            }
        }

        // One of each kind per day, then the most time-sensitive ones up to the daily limit.
        let kept = Dictionary(grouping: proactive.filter { $0.reminder.fire > now.wall }, by: \.day).values.flatMap { list -> [PlannedReminder] in
            var seen: Set<PlannedReminder.Kind> = []
            return list.map(\.reminder).sorted { ($0.kind, $0.fire) < ($1.kind, $1.fire) }
                .filter { seen.insert($0.kind).inserted }.prefix(max(0, settings.dailyCap)).map { $0 }
        }
        return (direct.filter { $0.fire > now.wall } + kept).sorted { ($0.fire, $0.id) < ($1.fire, $1.id) }
    }

    static func intentID(_ plan: IntentPlan) -> String { prefix + "intent.\(plan.id.uuidString).r\(plan.revision)" }

    /// One reminder for the exact deadline. Names no app, class or reason unless that was allowed.
    static func intentReminder(_ plan: IntentPlan, settings: AttentionSettings, now: ClockReading) -> PlannedReminder? {
        guard plan.isActive, plan.cue.kind != .off else { return nil }
        let left = IntentEngine.remaining(plan, at: now)
        guard left > 0 else { return nil }
        // Whole seconds are the finest iOS schedules, so round up rather than ring early.
        let exact = abs(now.wall.addingTimeInterval(left).timeIntervalSince(plan.deadline)) < 1 ? plan.deadline : now.wall.addingTimeInterval(left)
        let fire = Date(timeIntervalSinceReferenceDate: exact.timeIntervalSinceReferenceDate.rounded(.up))
        let minutes = Phrase.minutes((plan.extensions.last.map(\.seconds) ?? plan.originalSeconds) / 60)
        let body: String = switch plan.cue.kind {
        case .purposeReminder: settings.showsPurposeOnLockScreen ? String(localized: "You came to: \(settings.purposeTitle(plan.purposeID))") : ""
        case .briefReflection: String(localized: "Did you get what you came for?")
        case .nextActivity: settings.nextActivity.isEmpty ? "" : String(localized: "Next: \(settings.nextActivity)")
        case .bell, .systemSound, .silentBanner, .off: ""
        }
        let sound: PlannedReminder.Sound = plan.cue.isSilenced ? .none : plan.cue.kind == .bell ? .bell : plan.cue.kind == .systemSound ? .system : .none
        return PlannedReminder(id: intentID(plan), kind: .intent, fire: fire,
                               title: plan.extensions.isEmpty ? String(localized: "Your \(minutes) are up. All done?") : String(localized: "Your extra \(minutes) are up. All done?"),
                               body: body, link: DeepLink.today(minutes: nil).url, sound: sound, planID: plan.id, revision: plan.revision)
    }

    static func isQuiet(_ minute: Int, settings: ReminderSettings) -> Bool {
        let start = settings.quietStart, end = settings.quietEnd
        if start == end { return false }
        return start > end ? (minute >= start || minute < end) : (minute >= start && minute < end)
    }

    /// Late reminders move to just before quiet hours, early ones to just after.
    static func allowedMinute(_ minute: Int, settings: ReminderSettings) -> Int {
        guard isQuiet(minute, settings: settings) else { return minute }
        if settings.quietStart > settings.quietEnd, minute >= settings.quietStart { return max(0, settings.quietStart - 1) }
        return settings.quietEnd
    }
}
