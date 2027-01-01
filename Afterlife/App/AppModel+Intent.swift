import Foundation

extension AppModel {
    var attention: AttentionSettings { workspace.profile.attention }

    func changeAttention(undo label: String? = nil, _ change: (inout AttentionSettings) -> Void) {
        commit(undo: label) { ws in change(&ws.profile.attention) }
    }

    // MARK: Starting a plan

    struct IntentRequest: Sendable {
        var purposeID: String
        var note = ""
        var minutes: Int
        var aliasID: UUID?
        var entry: IntentEntry
        /// A reminder picked for this one plan. `nil` follows the saved setting.
        var cue: CueKind?
    }

    /// Starts one plan and schedules its reminder. Any plan still running is closed first, so the
    /// caller must already have asked. Returns the saved plan.
    @discardableResult
    func startIntent(_ request: IntentRequest) async -> IntentPlan {
        let now = clock.read(), zone = clock.timeZone(), minutes = IntentEngine.clamp(minutes: request.minutes)
        let cue = decideCue(request, minutes: minutes, now: now, zone: zone)
        var step = IntentEngine.start(purposeID: request.purposeID, note: request.note, seconds: minutes * 60, aliasID: request.aliasID, entry: request.entry, cue: cue, at: now, zone: zone)
        step.plan.cue.isSilenced = isSilenced(step.plan)
        var replaced: [String] = []
        commit { ws in
            for plan in ws.intents where plan.isActive {
                replaced.append(ReminderPlanner.intentID(plan))
                if let closed = IntentEngine.settle(plan, at: now, zone: zone, wait: 0) ?? IntentEngine.finish(plan, as: .replaced, at: now, zone: zone, source: request.entry == .app ? .app : .shortcut) {
                    ws.intents.upsert(closed.plan); ws.events += closed.events
                }
            }
            ws.intents.append(step.plan)
            ws.events += step.events
            if cue.reason == .experiment {
                ws.events.append(IntentEngine.event(.experimentAssigned, step.plan, at: now.wall, zone: zone, source: .system))
            }
            if request.entry != .favorite {
                ws.profile.attention.lastPurposeID = request.purposeID
                ws.profile.attention.lastMinutes = minutes
            }
        }
        await scheduleIntentReminder(clearing: replaced)
        return workspace.intents[id: step.plan.id] ?? step.plan
    }

    /// The cue for a new plan: an experiment's, the one just picked, or the learned one.
    private func decideCue(_ request: IntentRequest, minutes: Int, now: ClockReading, zone: TimeZone) -> CueDecision {
        var settings = attention
        let context = CueLearner.context(purposeID: request.purposeID, minutes: minutes, workspace: workspace, now: now.wall, zone: zone)
        if let picked = request.cue, picked != settings.cue {
            settings.cue = picked
            settings.explores = false
        }
        var generator = SeededGenerator(seed: services.seed() ^ UInt64(bitPattern: Int64(now.wall.timeIntervalSince1970 * 1000)))
        var decision = CueLearner.decide(settings: settings, plans: workspace.intents, context: context, now: now.wall, day: today, zone: zone, random: &generator)
        if request.cue == nil, let trial = cueTrial() {
            decision.kind = trial.condition == .a ? .silentBanner : .bell
            decision.reason = .experiment
            decision.eligible = [.silentBanner, .bell]
            decision.probability = 0.5
            decision.assignmentID = trial.id
        }
        if let limit = settings.dailyCueLimit, workspace.intents(on: today).filter({ $0.reminder.requestedAt != nil }).count >= limit {
            decision.kind = .off
            decision.reason = .dailyLimit
        }
        return decision
    }

    /// Today's place in a running experiment about reminders.
    private func cueTrial() -> TrialAssignment? {
        guard let experiment = workspace.currentExperiment, experiment.templateID == ExperimentTemplate.cueTrial else { return nil }
        return todaysSlot(experiment)
    }

    private func isSilenced(_ plan: IntentPlan) -> Bool {
        guard plan.cue.kind.makesSound, attention.silentInQuietHours else { return false }
        return ReminderPlanner.isQuiet(CueLearner.minuteOfDay(plan.deadline, clock.timeZone()), settings: workspace.profile.reminders)
    }

    /// True when a sound picked now would be left out. The start sheet says so before Start.
    func wouldBeSilent(minutes: Int, cue: CueKind) -> Bool {
        guard cue.makesSound, attention.silentInQuietHours else { return false }
        return ReminderPlanner.isQuiet(CueLearner.minuteOfDay(clock.now.addingTimeInterval(Double(minutes * 60)), clock.timeZone()), settings: workspace.profile.reminders)
    }

    /// Schedules the active plan's reminder and writes down that iOS was asked.
    private func scheduleIntentReminder(clearing old: [String] = []) async {
        guard !isSample else { return }
        await syncReminders()
        if !old.isEmpty { await services.notifications.clearDelivered(old) }
        guard let plan = workspace.activeIntent, plan.cue.kind != .off else { await flush(); return }
        let allowed = reminderPermission == .allowed, now = clock.read(), zone = clock.timeZone()
        guard let reminder = ReminderPlanner.intentReminder(plan, settings: attention, now: now) else { await flush(); return }
        commit { ws in
            ws.intents.update(plan.id) {
                $0.reminder.wasDenied = !allowed
                $0.reminder.requestedAt = allowed ? now.wall : nil
                $0.reminder.intendedFire = allowed ? reminder.fire : nil
                $0.reminder.seenDeliveredAt = nil
            }
            if allowed { ws.events.append(IntentEngine.event(.cueRequested, plan, at: now.wall, zone: zone, source: .system)) }
        }
        await flush()
    }

    /// Asks iOS for permission, then gives the running plan the reminder it couldn't have before.
    /// A shortcut can't show that question, so a plan started from one may be waiting for this.
    func allowPlanReminder() async {
        guard await allowReminders() else { return }
        await scheduleIntentReminder()
    }

    // MARK: While it runs

    func extendIntent(_ id: UUID? = nil, revision: Int? = nil, source: EventSource = .app) async {
        await change(id, revision: revision) { IntentEngine.extend($0, at: $1, zone: $2, source: source) }
    }

    func finishIntent(_ id: UUID? = nil, revision: Int? = nil, as ending: IntentEnding, source: EventSource = .app) async {
        await change(id, revision: revision) { IntentEngine.finish($0, as: ending, at: $1, zone: $2, source: source) }
    }

    /// An answer from a reminder's buttons. Old, repeated and unknown answers change nothing.
    func answerReminder(_ planID: UUID, revision: Int, action: IntentReminder.Action) async {
        guard phase == .ready, !isSample || workspace.intents[id: planID] != nil else {
            if isSample { await exitSample(); await answerReminder(planID, revision: revision, action: action) }
            return
        }
        switch action {
        case .done: await finishIntent(planID, revision: revision, as: .done, source: .reminder)
        case .extend: await extendIntent(planID, revision: revision, source: .reminder)
        case .end: await finishIntent(planID, revision: revision, as: .ended, source: .reminder)
        }
    }

    private func change(_ id: UUID?, revision: Int?, _ step: (IntentPlan, ClockReading, TimeZone) -> IntentEngine.Step?) async {
        guard let plan = id.map({ workspace.intents[id: $0] }) ?? workspace.activeIntent, revision == nil || revision == plan.revision else { return }
        let now = clock.read(), zone = clock.timeZone()
        guard var result = step(plan, now, zone) else { return }
        // Moving the deadline can move it into quiet hours, or out of them.
        if result.plan.isActive { result.plan.cue.isSilenced = isSilenced(result.plan) }
        commit { ws in
            ws.intents.upsert(result.plan)
            ws.events += result.events
        }
        await scheduleIntentReminder(clearing: [ReminderPlanner.intentID(plan)])
    }

    /// Closes a plan whose deadline passed long ago without an answer.
    func settleIntent() {
        let now = clock.read(), zone = clock.timeZone()
        for plan in workspace.intents where plan.isActive {
            guard let step = IntentEngine.settle(plan, at: now, zone: zone) else { continue }
            commit { ws in ws.intents.upsert(step.plan); ws.events += step.events }
            let client = services.notifications, id = ReminderPlanner.intentID(plan)
            if !isSample { Task { await client.clearDelivered([id]) } }
        }
    }

    /// Notes which reminders are sitting in Notification Center.
    func noteDeliveredReminders() async {
        guard !isSample else { return }
        let seen = await services.notifications.delivered().filter { $0.id.hasPrefix(ReminderPlanner.prefix + "intent.") }
        guard !seen.isEmpty else { return }
        let zone = clock.timeZone()
        commit { ws in
            for item in seen {
                guard let index = ws.intents.firstIndex(where: { ReminderPlanner.intentID($0) == item.id }), ws.intents[index].reminder.seenDeliveredAt == nil else { continue }
                ws.intents[index].reminder.seenDeliveredAt = item.at
                ws.events.append(IntentEngine.event(.cueDelivered, ws.intents[index], at: item.at, zone: zone, source: .system))
            }
        }
    }

    // MARK: Signals from automations

    /// Records that an automation ran. Silent, and ignored unless the person turned this on.
    @discardableResult
    func recordSignal(_ kind: EventKind, aliasID: UUID) async -> Bool {
        guard attention.automationOn, kind.family == .signal, workspace.aliases[id: aliasID] != nil else { return false }
        let now = clock.now, zone = clock.timeZone()
        guard !SignalEngine.isDuplicate(kind, aliasID: aliasID, at: now, in: workspace.events) else { return false }
        commit { ws in
            ws.events.append(TimelineEvent(kind, at: now, recordedAt: now, zone: zone, source: .automation, scope: .automation, uncertainty: SignalEngine.edgeUncertainty, aliasID: aliasID))
            ws.aliases.update(aliasID) { $0.sendsSignals = true }
        }
        await flush()
        return true
    }

    // MARK: Names and choices

    @discardableResult
    func saveAlias(_ id: UUID?, name: String, isSchool: Bool) -> UUID? {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !name.isEmpty else { return nil }
        if let id {
            commit { $0.aliases.update(id) { $0.name = name; $0.isSchool = isSchool } }
            return id
        }
        let alias = AppAlias(name: name, isSchool: isSchool, now: clock.now)
        commit { $0.aliases.append(alias) }
        return alias.id
    }

    /// Removes the name and its signals. Plans that mentioned it stay, without a name.
    func deleteAlias(_ id: UUID) {
        commit(undo: String(localized: "App name deleted.")) { ws in
            ws.aliases.removeAll { $0.id == id }
            ws.events.removeAll { $0.aliasID == id && $0.kind.family == .signal }
            for index in ws.events.indices where ws.events[index].aliasID == id { ws.events[index].aliasID = nil }
            for index in ws.intents.indices where ws.intents[index].aliasID == id { ws.intents[index].aliasID = nil }
            if ws.profile.attention.favorite?.aliasID == id { ws.profile.attention.favorite?.aliasID = nil }
        }
    }

    func confirmDay(_ day: LocalDay, _ isComplete: Bool) {
        let now = clock.now, zone = clock.timeZone()
        commit { ws in
            ws.events.removeAll { $0.kind == .coverageConfirmed && $0.day == day }
            if isComplete {
                var event = TimelineEvent(.coverageConfirmed, at: day.date(minuteOfDay: 720, in: zone), recordedAt: now, zone: zone, source: .person, scope: .intent, precision: .day)
                event.day = day
                ws.events.append(event)
            }
        }
    }

    // MARK: Teaching it

    func rateCue(_ planID: UUID, helpful: Bool?) {
        let now = clock.now, zone = clock.timeZone()
        guard let plan = workspace.intents[id: planID], plan.helpful != helpful else { return }
        commit { ws in
            ws.intents.update(planID) { $0.helpful = helpful; $0.ratedAt = helpful == nil ? nil : now; $0.isForgotten = false }
            ws.events.removeAll { $0.planID == planID && $0.kind == .cueRated }
            if let helpful { ws.events.append(IntentEngine.event(.cueRated, plan, at: now, zone: zone, source: .person, scope: .learning, value: helpful ? 1 : 0)) }
            // An experiment about reminders asks the same question, so one tap answers both.
            guard let slot = ws.assignments[id: plan.cue.assignmentID], plan.cue.reason == .experiment else { return }
            if let index = ws.observations.firstIndex(where: { $0.assignmentID == slot.id }) {
                let old = ws.observations[index]
                ws.observations[index].revisions.append(TrialRevision(at: now, value: old.value, adherence: old.adherence))
                ws.observations[index].value = helpful.map { $0 ? 1 : 0 }
            } else if let helpful {
                ws.observations.append(TrialObservation(createdAt: now, modifiedAt: now, experimentID: slot.experimentID, assignmentID: slot.id, day: slot.day, value: helpful ? 1 : 0, adherence: .followed))
            }
        }
    }

    /// Stops trying other reminders at once. Only the person can start it again.
    func markTooOften(_ planID: UUID) {
        let now = clock.now, zone = clock.timeZone()
        guard let plan = workspace.intents[id: planID] else { return }
        commit { ws in
            ws.intents.update(planID) { $0.saidTooOften = true }
            ws.profile.attention.explorationPaused = true
            ws.events.append(IntentEngine.event(.cueTooOften, plan, at: now, zone: zone, source: .person, scope: .learning))
        }
    }

    /// Starts again from nothing. Older ratings stay in the ledger and never teach again.
    func resetLearning() {
        let now = clock.now, zone = clock.timeZone()
        commit(undo: String(localized: "Learning reset.")) { ws in
            ws.profile.attention.learningGeneration += 1
            ws.profile.attention.explorationPaused = false
            ws.events.append(TimelineEvent(.learningReset, at: now, recordedAt: now, zone: zone, source: .person, scope: .learning))
        }
    }

    func forgetPattern(_ finding: CueLearner.Finding) {
        let now = clock.now, zone = clock.timeZone()
        commit(undo: String(localized: "Pattern forgotten.")) { ws in
            for id in finding.planIDs { ws.intents.update(id) { $0.isForgotten = true } }
            ws.events.append(TimelineEvent(.learningForgot, at: now, recordedAt: now, zone: zone, source: .person, scope: .learning))
        }
    }

    func setLearning(on: Bool) {
        let now = clock.now, zone = clock.timeZone()
        commit { ws in
            ws.profile.attention.learns = on
            if !on { ws.profile.attention.explores = false }
            ws.events.append(TimelineEvent(.learningSwitched, at: now, recordedAt: now, zone: zone, source: .person, scope: .learning, value: on ? 1 : 0))
        }
    }

    func deleteAttention(_ scope: ConsentScope) {
        commit(undo: String(localized: "Deleted.")) { ws in
            ws.forget(scope)
            switch scope {
            case .automation: ws.profile.attention.automationOn = false
            case .school: ws.profile.attention.schoolOn = false; ws.profile.attention.usesSchoolContext = false
            case .learning: ws.profile.attention.learningGeneration += 1
            case .intent: break
            }
        }
    }
}
