import Foundation

extension AppModel {
    struct TrialDraft: Equatable {
        var templateID: String?
        var question = ""
        var routineA = ""
        var routineB = ""
        var metric = TrialMetric.startedWithin15
        var outcomeQuestion = ""
        var weekdays: Set<Weekday> = Weekday.weekdays
        var startDay: LocalDay
        var plannedCount = 14
        var usefulDifference = 20.0
        var design = TrialDesign.randomizedPairs
        var activity: ActivitySnapshot?
        var reminder = false
        var minutesA: Int?
        var minutesB: Int?

        var isValid: Bool {
            [question, routineA, routineB].allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                && !weekdays.isEmpty && plannedCount >= 4
        }
    }

    func startExperiment(_ draft: TrialDraft, replacing previous: Experiment? = nil) {
        guard draft.isValid, workspace.currentExperiment == nil || previous?.id == workspace.currentExperiment?.id else { return }
        let now = clock.now, seed = services.seed(), today = today
        var experiment = Experiment(
            createdAt: now, modifiedAt: now, templateID: draft.templateID, question: draft.question, routineA: draft.routineA, routineB: draft.routineB,
            metric: draft.metric, outcomeQuestion: draft.outcomeQuestion.isEmpty ? draft.metric.title : draft.outcomeQuestion, weekdays: draft.weekdays,
            startDay: max(draft.startDay, today), plannedCount: draft.plannedCount, usefulDifference: draft.usefulDifference, seed: seed, design: draft.design)
        experiment.activity = draft.activity
        experiment.reminder = draft.reminder
        experiment.minutesA = draft.minutesA
        experiment.minutesB = draft.minutesB
        if let previous { experiment.version = previous.version + 1; experiment.previousVersionID = previous.id }
        let days = ExperimentEngine.eligibleDays(from: experiment.startDay, weekdays: experiment.weekdays, count: experiment.plannedCount)
        let slots = ExperimentEngine.schedule(experimentID: experiment.id, days: days, design: experiment.design, seed: seed, now: now)
        commit { ws in
            if let previous { ws.experiments.update(previous.id) { $0.status = .archived; $0.endedDay = $0.endedDay ?? today } }
            ws.experiments.append(experiment)
            ws.assignments += slots
        }
        experimentPath = []
        say(String(localized: "Experiment started. The order is set and won’t change."))
    }

    func todaysSlot(_ experiment: Experiment) -> TrialAssignment? {
        guard experiment.status == .active else { return nil }
        return workspace.assignments(for: experiment.id).first { $0.day == today }
    }

    func observation(for slot: TrialAssignment) -> TrialObservation? { workspace.observations.first { $0.assignmentID == slot.id } }

    func setPlannedMinute(_ minute: Int, for slot: TrialAssignment) { commit { $0.assignments.update(slot.id) { $0.plannedMinute = minute } } }

    func startTrialSession(_ experiment: Experiment, slot: TrialAssignment) {
        let base = experiment.activity ?? ActivitySnapshot(activityID: nil, title: slot.condition == .a ? experiment.routineA : experiment.routineB, minutes: 15, area: .custom, goalID: nil)
        begin(base, minutes: experiment.minutes(for: slot.condition), assignmentID: slot.id)
    }

    /// Saves an answer. Every earlier answer is kept in the edit history.
    func record(_ value: Double?, adherence: Adherence?, for slot: TrialAssignment, missingReason: String? = nil) {
        let now = clock.now
        commit { ws in
            if let index = ws.observations.firstIndex(where: { $0.assignmentID == slot.id }) {
                let old = ws.observations[index]
                guard old.value != value || old.adherence != adherence || old.missingReason != missingReason else { return }
                ws.observations[index].revisions.append(TrialRevision(at: now, value: old.value, adherence: old.adherence))
                ws.observations[index].value = value
                ws.observations[index].adherence = adherence
                ws.observations[index].missingReason = missingReason
            } else {
                ws.observations.append(TrialObservation(createdAt: now, modifiedAt: now, experimentID: slot.experimentID, assignmentID: slot.id,
                                                        day: slot.day, value: value, adherence: adherence, missingReason: missingReason))
            }
        }
    }

    func pauseExperiment(_ id: UUID) {
        let today = today
        commit(undo: String(localized: "Experiment paused. Everything recorded is kept.")) { $0.experiments.update(id) { $0.status = .paused; $0.pausedDay = today } }
    }

    func resumeExperiment(_ id: UUID) {
        guard let experiment = workspace.experiments[id: id], let paused = experiment.pausedDay else { return }
        let observed = Set(workspace.observations(for: id).filter { $0.value != nil }.map(\.assignmentID))
        let moved = ExperimentEngine.resume(workspace.assignments(for: id), observed: observed, pausedOn: paused, resumeOn: today, weekdays: experiment.weekdays)
        commit(undo: String(localized: "Experiment resumed.")) { ws in
            ws.experiments.update(id) { $0.status = .active; $0.pausedDay = nil }
            for slot in moved { ws.assignments.upsert(slot) }
        }
    }

    func endExperiment(_ id: UUID) {
        let today = today
        commit { $0.experiments.update(id) { $0.status = .ended; $0.endedDay = today; $0.pausedDay = nil } }
    }

    func archiveExperiment(_ id: UUID) {
        commit(undo: String(localized: "Archived.")) { $0.experiments.update(id) { $0.status = .archived } }
        experimentPath = []
    }

    func deleteExperiment(_ id: UUID) {
        experimentPath = []
        commit(undo: String(localized: "Experiment deleted.")) { ws in
            ws.experiments.removeAll { $0.id == id }
            let slots = Set(ws.assignments.filter { $0.experimentID == id }.map(\.id))
            ws.assignments.removeAll { $0.experimentID == id }
            ws.observations.removeAll { $0.experimentID == id }
            for index in ws.sessions.indices where ws.sessions[index].assignmentID.map(slots.contains) == true { ws.sessions[index].assignmentID = nil }
        }
    }

    func draft(from template: ExperimentTemplate?) -> TrialDraft {
        var draft = TrialDraft(startDay: today)
        guard let template else { return draft }
        draft.templateID = template.id
        draft.question = template.question
        draft.routineA = template.routineA
        draft.routineB = template.routineB
        draft.metric = template.metric
        draft.outcomeQuestion = template.outcomeQuestion
        draft.usefulDifference = template.usefulDifference
        draft.minutesA = template.minutesA
        draft.minutesB = template.minutesB
        if let goal = workspace.activeGoals.first, !goal.firstAction.isEmpty {
            draft.activity = ActivitySnapshot(activityID: nil, title: goal.firstAction, minutes: goal.minutes, area: goal.area, goalID: goal.id)
        }
        return draft
    }

    func draft(from experiment: Experiment) -> TrialDraft {
        TrialDraft(templateID: experiment.templateID, question: experiment.question, routineA: experiment.routineA, routineB: experiment.routineB,
                   metric: experiment.metric, outcomeQuestion: experiment.outcomeQuestion, weekdays: experiment.weekdays, startDay: today,
                   plannedCount: experiment.plannedCount, usefulDifference: experiment.usefulDifference, design: experiment.design,
                   activity: experiment.activity, reminder: experiment.reminder, minutesA: experiment.minutesA, minutesB: experiment.minutesB)
    }
}

extension Experiment {
    /// How long the task runs under one routine.
    func minutes(for condition: TrialCondition) -> Int { (condition == .a ? minutesA : minutesB) ?? activity?.minutes ?? 15 }
}
