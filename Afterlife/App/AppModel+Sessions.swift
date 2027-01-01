import Foundation

extension AppModel {
    // MARK: Starting

    func snapshot(_ activity: ActivityItem, minutes: Int, goal: Goal?) -> ActivitySnapshot {
        let linked = goal ?? Recommender.goalMatch(activity, goals: workspace.activeGoals).goal
        return ActivitySnapshot(activityID: activity.id, title: activity.title, minutes: minutes, area: activity.area,
                                goalID: linked?.id, steps: activity.steps, doneWhen: activity.doneWhen)
    }

    func startSuggestion() {
        guard let pick = suggestion else { return }
        guard begin(snapshot(pick.activity, minutes: pick.minutes, goal: pick.goal), minutes: pick.minutes) else { return }
        answerSuggestion(.accepted)
        forgetEarlierSuggestions()
    }

    /// Starts one session. If another is open, that one is shown instead of being replaced.
    @discardableResult
    func begin(_ activity: ActivitySnapshot, minutes: Int, planItemID: UUID? = nil, assignmentID: UUID? = nil) -> Bool {
        if workspace.openSession != nil {
            showsSession = true
            say(String(localized: "You already have a session open. Finish it first."))
            return false
        }
        let session = SessionEngine.start(activity, minutes: minutes, clock: clock, planItemID: planItemID, assignmentID: assignmentID)
        commit { $0.sessions.append(session) }
        showsSession = true
        return true
    }

    func start(_ item: PlanItem) { begin(item.activity, minutes: item.activity.minutes, planItemID: item.id) }

    // MARK: Running

    /// Moves a session whose time ran out into review. Safe to call as often as needed.
    func settleSession() {
        guard let session = workspace.openSession, let settled = SessionEngine.settle(session, at: clock.read()) else { return }
        commit { $0.sessions.upsert(settled) }
    }

    func pauseSession() { change { SessionEngine.pause($0, at: $1) } }
    func resumeSession() { change { SessionEngine.resume($0, at: $1) } }
    func finishSession() { change { SessionEngine.finish($0, at: $1) } }
    func extendSession(minutes: Int = 5) { change { SessionEngine.extend($0, minutes: minutes, at: $1) } }

    func cancelSession() {
        change { SessionEngine.cancel($0, at: $1) }
        reviewDraft = nil
        showsSession = false
        shownThisRound = []
        refreshSuggestion()
    }

    private func change(_ step: (SessionRecord, ClockReading) -> SessionRecord) {
        guard let session = workspace.openSession else { return }
        let next = step(session, clock.read())
        commit { $0.sessions.upsert(next) }
    }

    // MARK: Confirming

    func confirmSession(_ id: UUID, outcome: Outcome, seconds: Int, rating: WorthRating?, note: String, photo: Data?, celebrates: Bool = false) async {
        guard let session = workspace.sessions[id: id], session.status == .awaitingReview else { return }
        let confirmed = SessionEngine.confirm(session, outcome: outcome, seconds: seconds, rating: rating, note: note)
        commit { ws in
            ws.sessions.upsert(confirmed)
            ws.plan.update(confirmed.planItemID) { $0.status = outcome == .skipped ? .skipped : .done }
            Self.updateTrial(&ws, for: confirmed)
        }
        // The star exists as soon as the record does. Everything after this is only for looking at.
        if confirmed.isMoment { newestStar = confirmed.id }
        if let photo { await saveMemory(nil, day: confirmed.day, title: confirmed.activity.title, note: "", photo: .replace(photo), goalID: confirmed.activity.goalID, sessionID: confirmed.id) }
        reviewDraft = nil
        if celebrates && confirmed.isMoment { arrivingStar = confirmed.id } else { showsSession = false }
        shownThisRound = []
        refreshSuggestion()
    }

    func logManually(_ activity: ActivitySnapshot, day: LocalDay, minuteOfDay: Int?, seconds: Int, outcome: Outcome, rating: WorthRating?, note: String) {
        let session = SessionEngine.manual(activity, day: min(day, today), minuteOfDay: minuteOfDay, seconds: seconds,
                                           outcome: outcome, rating: rating, note: note, clock: clock)
        commit(undo: String(localized: "Logged \(Phrase.duration(session.credit)).")) { $0.sessions.append(session) }
        refreshSuggestion()
    }

    func editSession(_ id: UUID, seconds: Int, outcome: Outcome, rating: WorthRating?, note: String) {
        guard let session = workspace.sessions[id: id] else { return }
        let edited = SessionEngine.confirm(session, outcome: outcome, seconds: seconds, rating: rating, note: note)
        commit(undo: String(localized: "Entry updated.")) { ws in
            ws.sessions.upsert(edited)
            Self.updateTrial(&ws, for: edited)
        }
        refreshSuggestion()
    }

    func deleteSession(_ id: UUID) {
        let now = clock.now
        commit(undo: String(localized: "Entry deleted.")) { ws in
            ws.sessions.removeAll { $0.id == id }
            for index in ws.memories.indices where ws.memories[index].sessionID == id { ws.memories[index].sessionID = nil }
            for index in ws.reflections.indices where ws.reflections[index].linkedSessionID == id { ws.reflections[index].linkedSessionID = nil }
            for index in ws.observations.indices where ws.observations[index].sessionID == id {
                let old = ws.observations[index]
                ws.observations[index].revisions.append(TrialRevision(at: now, value: old.value, adherence: old.adherence))
                ws.observations[index].value = nil
                ws.observations[index].sessionID = nil
                ws.observations[index].missingReason = String(localized: "The session behind this answer was deleted.")
            }
        }
        refreshSuggestion()
    }

    /// Keeps an experiment answer in step with the session it came from.
    nonisolated static func updateTrial(_ ws: inout Workspace, for session: SessionRecord) {
        guard let slot = ws.assignments[id: session.assignmentID], let experiment = ws.experiments[id: slot.experimentID] else { return }
        let value: Double? = switch experiment.metric {
        case .startedWithin15, .startedWithin10:
            session.outcome == .skipped ? nil : ExperimentEngine.startedInWindow(session, assignment: slot, within: experiment.metric.startWindowMinutes ?? 15).map { $0 ? 1 : 0 }
        case .feltWorthwhile: session.rating == .yes ? 1 : session.rating == .no ? 0 : nil
        case .minutes: Double(session.credit) / 60
        case .yesNo: nil
        }
        let moment = session.endedAt ?? session.startedAt
        if let index = ws.observations.firstIndex(where: { $0.assignmentID == slot.id }) {
            guard ws.observations[index].sessionID == session.id || ws.observations[index].value == nil else { return }
            guard ws.observations[index].value != value else { return }
            ws.observations[index].revisions.append(TrialRevision(at: moment, value: ws.observations[index].value, adherence: ws.observations[index].adherence))
            ws.observations[index].value = value
            ws.observations[index].sessionID = session.id
            ws.observations[index].missingReason = nil
        } else if let value {
            ws.observations.append(TrialObservation(createdAt: moment, modifiedAt: moment, experimentID: experiment.id, assignmentID: slot.id,
                                                    day: slot.day, value: value, sessionID: session.id))
        }
    }
}
