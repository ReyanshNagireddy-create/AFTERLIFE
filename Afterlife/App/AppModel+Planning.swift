import Foundation

extension AppModel {
    // MARK: Suggestions

    func changeChoices(_ change: (inout TodayChoices) -> Void) {
        var next = choices
        change(&next)
        guard next != choices else { return }
        choices = next
        shownThisRound = []
        forgetEarlierSuggestions()
        refreshSuggestion()
    }

    func anotherIdea(because feedback: SuggestionFeedback = .another) {
        guard let shown = suggestion else { return }
        answerSuggestion(feedback)
        if feedback == .another { leaveSuggestion() }
        shownThisRound.insert(shown.id)
        refreshSuggestion()
    }

    func hideSuggestion() {
        guard let shown = suggestion else { return }
        answerSuggestion(.hidden)
        setHidden(shown.activity, true, undo: String(localized: "Hidden. You can bring it back in Activities."))
        refreshSuggestion()
    }

    func planSuggestion(day: LocalDay) {
        guard let pick = suggestion else { return }
        answerSuggestion(.planned)
        addPlan(snapshot(pick.activity, minutes: pick.minutes, goal: pick.goal), day: day, minuteOfDay: nil, reminder: false, repeats: [])
        shownThisRound.insert(pick.id)
        refreshSuggestion()
    }

    // MARK: Activities

    func setHidden(_ activity: ActivityItem, _ hidden: Bool, undo label: String? = nil) {
        commit(undo: label) { ws in
            var copy = activity
            copy.isHidden = hidden
            if !hidden, let original = Catalog.byID[activity.id], original.title == copy.title, original.suggestedMinutes == copy.suggestedMinutes,
               original.energy == copy.energy, original.places == copy.places, original.goalIDs == copy.goalIDs {
                ws.activities.removeAll { $0.id == activity.id }
            } else {
                ws.activities.upsert(copy)
            }
        }
    }

    func saveActivity(_ activity: ActivityItem) {
        var copy = activity
        if copy.createdAt.timeIntervalSinceReferenceDate == 0 { copy.createdAt = clock.now; copy.modifiedAt = clock.now }
        commit { $0.activities.upsert(copy) }
        refreshSuggestion()
    }

    /// Custom activities are deleted. Catalog ones go back to the original.
    func removeActivity(_ activity: ActivityItem) {
        commit(undo: activity.isCustom ? String(localized: "Activity deleted.") : String(localized: "Original restored.")) { ws in
            ws.activities.removeAll { $0.id == activity.id }
        }
        refreshSuggestion()
    }

    // MARK: Plan

    func addPlan(_ activity: ActivitySnapshot, day: LocalDay, minuteOfDay: Int?, reminder: Bool, repeats: Set<Weekday>, until last: LocalDay? = nil) {
        let now = clock.now, today = today
        commit(undo: String(localized: "Planned for \(Phrase.relative(day, today: today)).")) { ws in
            if repeats.isEmpty {
                var item = PlanItem(day: day, minuteOfDay: minuteOfDay, activity: activity, order: (ws.plan(on: day).map(\.order).max() ?? -1) + 1, now: now)
                item.reminder = reminder
                ws.plan.append(item)
            } else {
                var series = PlanSeries(activity: activity, weekdays: repeats, minuteOfDay: minuteOfDay, firstDay: day, lastDay: last, now: now)
                series.reminder = reminder
                ws.series.append(series)
                PlanRoller.roll(&ws, today: today, now: now)
            }
        }
    }

    func updatePlan(_ id: UUID, _ change: (inout PlanItem) -> Void) { commit { $0.plan.update(id, change) } }

    /// One tap logs the planned time. Undo and edit are both one tap away.
    func completePlan(_ item: PlanItem) {
        guard item.status == .planned else { return }
        var session = SessionEngine.manual(item.activity, day: min(item.day, today), minuteOfDay: nil, seconds: item.activity.minutes * 60,
                                           outcome: .done, rating: nil, note: "", clock: clock)
        session.planItemID = item.id
        commit(undo: item.activity.area == .rest ? String(localized: "Rest was the plan. Logged.") : String(localized: "Logged \(Phrase.duration(session.credit)).")) { ws in
            ws.sessions.append(session)
            ws.plan.update(item.id) { $0.status = .done }
        }
        refreshSuggestion()
    }

    func skipPlan(_ item: PlanItem) {
        commit(undo: String(localized: "Skipped.")) { $0.plan.update(item.id) { $0.status = .skipped } }
    }

    func movePlan(_ item: PlanItem, to day: LocalDay) {
        let now = clock.now
        commit(undo: String(localized: "Moved to \(Phrase.relative(day, today: today)).")) { ws in
            let order = (ws.plan(on: day).map(\.order).max() ?? -1) + 1
            if item.seriesID != nil {
                // Leave a marker so the repeating plan doesn't fill the old day again.
                ws.plan.update(item.id) { $0.status = .removed }
                var moved = PlanItem(day: day, minuteOfDay: item.minuteOfDay, activity: item.activity, order: order, now: now)
                moved.reminder = item.reminder
                ws.plan.append(moved)
            } else {
                ws.plan.update(item.id) { $0.day = day; $0.order = order; $0.status = .planned }
            }
        }
    }

    func removePlan(_ item: PlanItem) {
        commit(undo: String(localized: "Removed from your plan.")) { ws in
            if item.seriesID != nil { ws.plan.update(item.id) { $0.status = .removed } } else { ws.plan.removeAll { $0.id == item.id } }
        }
    }

    func endSeries(_ id: UUID) {
        let today = today
        commit(undo: String(localized: "This won’t repeat anymore.")) { ws in
            ws.series.removeAll { $0.id == id }
            ws.plan.removeAll { $0.seriesID == id && $0.day > today && $0.status == .planned }
        }
    }

    func reorderPlan(on day: LocalDay, _ ids: [UUID]) {
        commit { ws in for (order, id) in ids.enumerated() { ws.plan.update(id) { $0.order = order } } }
    }

    /// Unfinished items from the last two days. Offered once, never moved automatically.
    var leftovers: [PlanItem] {
        workspace.plan.filter { $0.status == .planned && $0.seriesID == nil && $0.day < today && today - $0.day <= 2 }.sorted { $0.day < $1.day }
    }

    func resolveLeftovers(moveToToday: Bool) {
        let items = leftovers, today = today
        commit(undo: moveToToday ? String(localized: "Moved to today.") : String(localized: "Let go.")) { ws in
            for item in items {
                let order = (ws.plan(on: today).map(\.order).max() ?? -1) + 1
                ws.plan.update(item.id) { if moveToToday { $0.day = today; $0.order = order } else { $0.status = .skipped } }
            }
        }
    }

    // MARK: Goals

    func saveGoal(_ goal: Goal, addStarterPath: Bool = false) {
        let now = clock.now
        commit { ws in
            let isNew = ws.goals[id: goal.id] == nil
            ws.goals.upsert(goal)
            Self.syncFirstAction(&ws, goal: goal, now: now)
            if isNew && addStarterPath { ws.milestones += SkillEngine.starterPath(for: goal, now: now) }
        }
        refreshSuggestion()
    }

    /// A goal's own first action is always one of the suggestions.
    nonisolated static func syncFirstAction(_ ws: inout Workspace, goal: Goal, now: Date) {
        let title = goal.firstAction.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = "goal." + goal.id.uuidString
        guard !title.isEmpty else { ws.activities.removeAll { $0.id == id }; return }
        // Choosing something that already exists links the original instead of adding a twin.
        if let twin = Catalog.resolved(with: ws.activities).first(where: { $0.id != id && $0.title.compare(title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            var linked = twin
            linked.goalIDs.insert(goal.id)
            linked.isHidden = false
            ws.activities.removeAll { $0.id == id }
            ws.activities.upsert(linked)
            return
        }
        var activity = ws.activities[key: id] ?? ActivityItem(id: id, createdAt: now, modifiedAt: now, title: title, minMinutes: min(5, goal.minutes),
                                                              suggestedMinutes: goal.minutes, area: goal.area, goalIDs: [goal.id], energy: .low)
        activity.title = title
        activity.area = goal.area
        ws.activities.upsert(activity)
    }

    func archiveGoal(_ id: UUID, _ archived: Bool) {
        let now = clock.now
        commit(undo: archived ? String(localized: "Goal archived. Its history stays.") : String(localized: "Goal restored.")) { $0.goals.update(id) { $0.archivedAt = archived ? now : nil } }
        refreshSuggestion()
    }

    struct DeletionScope: Equatable {
        var planned: Int
        var milestones: Int
        var scenarios: Int
        var sessions: Int
        var memories: Int
    }

    func scope(ofGoal id: UUID) -> DeletionScope {
        DeletionScope(planned: workspace.plan.filter { $0.activity.goalID == id && $0.status == .planned }.count,
                      milestones: workspace.milestones.filter { $0.goalID == id }.count,
                      scenarios: workspace.scenarios.filter { $0.goalID == id }.count,
                      sessions: workspace.confirmedSessions.filter { $0.activity.goalID == id }.count,
                      memories: workspace.memories.filter { $0.goalID == id }.count)
    }

    func deleteGoal(_ id: UUID, includingHistory: Bool) {
        commit { ws in
            ws.goals.removeAll { $0.id == id }
            ws.plan.removeAll { $0.activity.goalID == id && $0.status == .planned }
            ws.series.removeAll { $0.activity.goalID == id }
            ws.milestones.removeAll { $0.goalID == id }
            ws.scenarios.removeAll { $0.goalID == id }
            ws.activities.removeAll { $0.id == "goal." + id.uuidString }
            for index in ws.activities.indices { ws.activities[index].goalIDs.remove(id) }
            if let chosen = ws.profile.chosenMilestoneID, ws.milestones[id: chosen] == nil { ws.profile.chosenMilestoneID = nil }
            if includingHistory {
                let gone = Set(ws.sessions.filter { $0.activity.goalID == id && !$0.status.isOpen }.map(\.id))
                ws.sessions.removeAll { gone.contains($0.id) }
                for index in ws.memories.indices where ws.memories[index].sessionID.map(gone.contains) == true { ws.memories[index].sessionID = nil }
                for index in ws.reflections.indices where ws.reflections[index].linkedSessionID.map(gone.contains) == true { ws.reflections[index].linkedSessionID = nil }
                for index in ws.observations.indices where ws.observations[index].sessionID.map(gone.contains) == true {
                    ws.observations[index].sessionID = nil
                    ws.observations[index].value = nil
                    ws.observations[index].missingReason = String(localized: "The session behind this answer was deleted.")
                }
            }
            for index in ws.sessions.indices where ws.sessions[index].activity.goalID == id { ws.sessions[index].activity.goalID = nil }
            for index in ws.plan.indices where ws.plan[index].activity.goalID == id { ws.plan[index].activity.goalID = nil }
            for index in ws.memories.indices where ws.memories[index].goalID == id { ws.memories[index].goalID = nil }
        }
        refreshSuggestion()
    }

    // MARK: Milestones and scenarios

    func toggleMilestone(_ id: UUID) {
        let now = clock.now
        let day = today
        commit { $0.milestones.update(id) { $0.confirmedDay = $0.confirmedAt == nil ? day : nil; $0.confirmedAt = $0.confirmedAt == nil ? now : nil } }
    }

    func saveMilestones(_ list: [Milestone], goalID: UUID) {
        commit { ws in
            ws.milestones.removeAll { $0.goalID == goalID }
            ws.milestones += list.enumerated().map { index, milestone in var copy = milestone; copy.order = index; return copy }
            if let chosen = ws.profile.chosenMilestoneID, ws.milestones[id: chosen] == nil { ws.profile.chosenMilestoneID = nil }
        }
    }

    func saveScenario(goalID: UUID, name: String, plan: ScenarioPlan) {
        let scenario = SavedScenario(createdAt: clock.now, modifiedAt: clock.now, goalID: goalID, name: name, plan: plan)
        commit(undo: String(localized: "Plan saved.")) { $0.scenarios.append(scenario) }
    }

    func deleteScenario(_ id: UUID) { commit(undo: String(localized: "Saved plan deleted.")) { $0.scenarios.removeAll { $0.id == id } } }

    /// Changes the goal's plan from now on. Nothing already logged is touched.
    func applyScenario(_ plan: ScenarioPlan, goalID: UUID) {
        commit(undo: String(localized: "Your plan is now \(Phrase.minutes(plan.minutes)), \(Phrase.times(plan.sessionsPerWeek)) a week.")) { ws in
            ws.goals.update(goalID) { $0.minutes = plan.minutes; $0.sessionsPerWeek = plan.sessionsPerWeek; $0.preferredDays = plan.weekdays }
        }
        refreshSuggestion()
    }

    // MARK: Reflections

    func saveReflection(_ reflection: UsageReflection) {
        commit { $0.reflections.upsert(reflection) }
        say(String(localized: "Reflection saved."))
    }

    func deleteReflection(_ id: UUID) { commit(undo: String(localized: "Reflection deleted.")) { $0.reflections.removeAll { $0.id == id } } }

    // MARK: Profile

    func updateProfile(_ change: (inout Profile) -> Void) { commit { change(&$0.profile) } }

    func forgetPreferences() {
        let now = clock.now
        commit(undo: String(localized: "Learned preferences cleared.")) { $0.profile.learningCutoff = now }
        shownThisRound = []
        refreshSuggestion()
    }

    func finishOnboarding() {
        updateProfile { $0.onboarding = .finished; $0.draft = OnboardingDraft() }
        choices = TodayChoices(workspace.profile)
        shownThisRound = []
        refreshSuggestion()
    }
}
