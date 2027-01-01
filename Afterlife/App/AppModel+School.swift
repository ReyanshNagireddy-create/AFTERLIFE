import Foundation

extension AppModel {
    // MARK: Assignments

    /// Saves a new or edited assignment. A changed deadline keeps the earlier one in its history.
    func saveTask(_ task: SchoolTask) {
        let now = clock.now, zone = clock.timeZone()
        var next = task
        next.title = String(task.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !next.title.isEmpty else { return }
        let old = workspace.tasks[id: task.id]
        if let old, old.due != next.due { next.dueHistory.append(DueRevision(observedAt: now, due: next.due, source: .person)) }
        commit { ws in
            ws.tasks.upsert(next)
            ws.events += Self.events(for: next, replacing: old, at: now, zone: zone)
            if next.plannedStart != old?.plannedStart {
                ws.events.removeAll { $0.kind == .workPlanned && $0.taskID == next.id }
                if let planned = next.plannedStart { ws.events.append(TimelineEvent(.workPlanned, at: planned, recordedAt: now, zone: zone, source: .person, scope: .school, taskID: next.id)) }
            }
            Self.updateHomeworkTrial(&ws, task: next, now: now, zone: zone)
        }
    }

    func deleteTask(_ id: UUID) {
        commit(undo: String(localized: "Assignment deleted.")) { ws in
            ws.tasks.removeAll { $0.id == id }
            ws.workBlocks.removeAll { $0.taskID == id }
            ws.events.removeAll { $0.taskID == id }
        }
    }

    // MARK: Working

    /// Starts work on one assignment. Only one can run, so any other is paused first.
    func startWork(_ taskID: UUID) {
        guard workspace.tasks[id: taskID] != nil else { return }
        let now = clock.read(), zone = clock.timeZone()
        commit { ws in
            for block in ws.workBlocks where block.isOpen && block.taskID != taskID {
                if block.isRunning { ws.events.append(Self.work(.workPaused, block.taskID, now.wall, zone)) }
                ws.workBlocks.upsert(SchoolEngine.close(block, at: now))
            }
            if let open = ws.workBlocks.last(where: { $0.isOpen && $0.taskID == taskID }) {
                guard !open.isRunning else { return }
                ws.workBlocks.upsert(SchoolEngine.resume(open, at: now))
                ws.events.append(Self.work(.workResumed, taskID, now.wall, zone))
            } else {
                ws.workBlocks.append(WorkBlock(taskID: taskID, start: now, zone: zone))
                ws.events.append(Self.work(.workStarted, taskID, now.wall, zone))
            }
            if let task = ws.tasks[id: taskID] { Self.updateHomeworkTrial(&ws, task: task, now: now.wall, zone: zone) }
        }
    }

    func pauseWork(_ taskID: UUID) {
        let now = clock.read(), zone = clock.timeZone()
        guard let block = workspace.workBlocks.last(where: { $0.taskID == taskID && $0.isRunning }) else { return }
        commit { ws in
            ws.workBlocks.upsert(SchoolEngine.pause(block, at: now))
            ws.events.append(Self.work(.workPaused, taskID, now.wall, zone))
        }
    }

    func finishWork(_ taskID: UUID) {
        let now = clock.read(), zone = clock.timeZone()
        guard let block = workspace.workBlocks.last(where: { $0.taskID == taskID && $0.isOpen }) else { return }
        commit(undo: String(localized: "Work saved.")) { ws in
            ws.workBlocks.upsert(SchoolEngine.close(block, at: now))
            ws.events.append(Self.work(.workFinished, taskID, now.wall, zone))
        }
    }

    /// Writes down that work was turned in. It never turns anything in.
    func markSubmitted(_ taskID: UUID, at date: Date? = nil) {
        let now = clock.read(), zone = clock.timeZone(), when = min(date ?? now.wall, now.wall)
        guard let task = workspace.tasks[id: taskID] else { return }
        // A time typed by hand is only good to the minute.
        let change = SubmissionChange(kind: .turnedIn, at: when, precision: date == nil ? .second : .minute, source: .person)
        commit(undo: String(localized: "Marked as turned in.")) { ws in
            for block in ws.workBlocks where block.taskID == taskID && block.isOpen { ws.workBlocks.upsert(SchoolEngine.close(block, at: now)) }
            var next = task
            next.changes.append(change)
            ws.tasks.upsert(next)
            ws.events += Self.events(for: next, replacing: task, at: now.wall, zone: zone)
        }
    }

    /// Answers "Did you start earlier somewhere else?"
    func answerElsewhere(_ taskID: UUID, start: Date?) {
        let now = clock.now, zone = clock.timeZone()
        commit { ws in
            ws.tasks.update(taskID) { $0.startedElsewhere = start != nil; $0.elsewhereStart = start }
            ws.events.removeAll { $0.kind == .workElsewhere && $0.taskID == taskID }
            if let start { ws.events.append(TimelineEvent(.workElsewhere, at: start, recordedAt: now, zone: zone, source: .person, scope: .school, precision: .minute, taskID: taskID)) }
            if let task = ws.tasks[id: taskID] { Self.updateHomeworkTrial(&ws, task: task, now: now, zone: zone) }
        }
    }

    func setReasons(_ taskID: UUID, _ reasons: Set<DelayReason>) { commit { $0.tasks.update(taskID) { $0.reasons = reasons } } }

    nonisolated private static func work(_ kind: EventKind, _ taskID: UUID, _ at: Date, _ zone: TimeZone) -> TimelineEvent {
        TimelineEvent(kind, at: at, recordedAt: at, zone: zone, source: .app, scope: .school, taskID: taskID)
    }

    /// Timeline entries for whatever is new in a task. Nothing new means nothing written.
    nonisolated static func events(for task: SchoolTask, replacing old: SchoolTask?, at now: Date, zone: TimeZone) -> [TimelineEvent] {
        let known = Set(old?.changes.map(\.id) ?? [])
        var list = task.changes.filter { !known.contains($0.id) }.compactMap { change -> TimelineEvent? in
            guard let at = change.at else { return nil }
            let kind: EventKind = switch change.kind {
            case .created: .submissionCreated
            case .turnedIn: .turnedIn
            case .reclaimed: .reclaimed
            case .returned: .returned
            case .editedAfterTurnIn: .editedAfterTurnIn
            }
            return TimelineEvent(kind, at: at, recordedAt: now, zone: zone, source: change.source, scope: .school, precision: change.precision, taskID: task.id)
        }
        for revision in task.dueHistory.dropFirst(old?.dueHistory.count ?? 0) where revision.due != nil {
            list.append(TimelineEvent(.dueObserved, at: revision.observedAt, recordedAt: now, zone: zone, source: revision.source, scope: .school, taskID: task.id))
        }
        return list
    }

    /// Fills in "started within 10 minutes" for a homework experiment from work that was recorded.
    nonisolated static func updateHomeworkTrial(_ ws: inout Workspace, task: SchoolTask, now: Date, zone: TimeZone) {
        guard let experiment = ws.currentExperiment, experiment.templateID == ExperimentTemplate.replyFirst, let window = experiment.metric.startWindowMinutes, let planned = task.plannedStart else { return }
        let day = LocalDay(planned, in: zone)
        guard let slot = ws.assignments(for: experiment.id).first(where: { $0.day == day }) else { return }
        // The first homework planned that day is the one that counts, chosen before seeing the result.
        let first = ws.tasks.filter { $0.plannedStart.map { LocalDay($0, in: zone) } == day }.min { ($0.plannedStart ?? .distantFuture, $0.id.uuidString) < ($1.plannedStart ?? .distantFuture, $1.id.uuidString) }
        guard first?.id == task.id, let slip = SchoolEngine.startSlip(task, blocks: ws.workBlocks) else { return }
        let value: Double = slip <= Double(window * 60) ? 1 : 0
        let replied = ws.intents.contains { $0.purposeID == PurposeOption.reply && $0.originalSeconds == 300 && $0.startedAt <= planned.addingTimeInterval(slip) && $0.startedAt >= planned.addingTimeInterval(-7_200) }
        let adherence: Adherence = (slot.condition == .b) == replied ? .followed : .notFollowed
        if let index = ws.observations.firstIndex(where: { $0.assignmentID == slot.id }) {
            let old = ws.observations[index]
            guard old.value != value || old.adherence != adherence else { return }
            ws.observations[index].revisions.append(TrialRevision(at: now, value: old.value, adherence: old.adherence))
            ws.observations[index].value = value
            ws.observations[index].adherence = adherence
        } else {
            ws.observations.append(TrialObservation(createdAt: now, modifiedAt: now, experimentID: experiment.id, assignmentID: slot.id, day: day, value: value, adherence: adherence))
        }
    }

    // MARK: Routine

    func saveRoutine(_ block: RoutineBlock) { commit { $0.routines.upsert(block) } }
    func deleteRoutine(_ id: UUID) { commit(undo: String(localized: "Routine deleted.")) { $0.routines.removeAll { $0.id == id } } }

    // MARK: Bringing work in

    func importTasks(_ tasks: [SchoolTask]) {
        guard !tasks.isEmpty else { return }
        let now = clock.now, zone = clock.timeZone()
        commit(undo: String(localized: "Added \(tasks.count) assignments.")) { ws in
            ws.profile.attention.schoolOn = true
            for task in tasks {
                ws.tasks.append(task)
                ws.events += Self.events(for: task, replacing: nil, at: now, zone: zone)
            }
        }
    }

    /// Turns chosen calendar events into deadlines. An event passing says nothing about whether the
    /// work was done.
    func importCalendar(_ entries: [CalendarEntry]) {
        let now = clock.now, known = Set(workspace.tasks.map { $0.title + "|" + String($0.due?.day.number ?? 0) })
        importTasks(entries.filter { !known.contains($0.title + "|" + String($0.due.day.number)) }.map { entry in
            var task = SchoolTask(title: entry.title, course: entry.calendar, due: entry.due, now: now)
            task.source = .calendar
            task.dueHistory = [DueRevision(observedAt: now, due: entry.due, source: .calendar)]
            return task
        })
        changeAttention { $0.calendarOn = true }
    }

    // MARK: Classroom

    func connectSchool(using authenticate: @escaping @MainActor @Sendable (URL, String) async throws -> URL) async {
        guard !isSample else { return }
        do {
            try await services.school.connect(using: authenticate)
            changeAttention { $0.schoolOn = true; $0.school.status = .connected; $0.school.lastProblem = nil }
            await syncSchool()
        } catch { noteSchool(error) }
    }

    /// Reads assignments again. Every step can be repeated without making copies.
    func syncSchool() async {
        guard !isSample, attention.schoolOn, await services.school.hasAccess() else { return }
        changeAttention { $0.school.lastAttempt = clock.now }
        let now = clock.now, zone = clock.timeZone()
        do {
            let snapshot = try await services.school.fetch(now: now, zone: zone)
            if let mine = attention.school.accountMark, let theirs = snapshot.accountMark, mine != theirs {
                await services.school.disconnect()
                changeAttention { $0.school.status = .failed; $0.school.lastProblem = String(localized: "That’s a different school account. Delete the school records here first, so two people’s work never mixes.") }
                return
            }
            commit { ws in Self.apply(snapshot, to: &ws, now: now, zone: zone) }
        } catch { noteSchool(error) }
    }

    nonisolated static func apply(_ snapshot: SchoolSnapshot, to ws: inout Workspace, now: Date, zone: TimeZone) {
        var places = Dictionary(ws.tasks.enumerated().compactMap { index, task in task.external.map { ($0, index) } }, uniquingKeysWith: { first, _ in first })
        for incoming in snapshot.tasks {
            guard let key = incoming.external else { continue }
            let old = places[key].map { ws.tasks[$0] }
            var next = SchoolEngine.merge(incoming, into: old, seenAt: now)
            next.archivedAt = nil
            if let index = places[key] { ws.tasks[index] = next } else { places[key] = ws.tasks.count; ws.tasks.append(next) }
            ws.events += events(for: next, replacing: old, at: now, zone: zone)
        }
        // A class that's gone from a complete list has ended. Its history stays.
        if snapshot.hasAllCourses {
            for index in ws.tasks.indices {
                if let course = ws.tasks[index].external?.courseID, !snapshot.courseIDs.contains(course), ws.tasks[index].archivedAt == nil { ws.tasks[index].archivedAt = now }
            }
        }
        ws.profile.attention.school.status = .connected
        ws.profile.attention.school.lastSuccess = now
        ws.profile.attention.school.unfinishedCourses = snapshot.unfinished
        ws.profile.attention.school.lastProblem = nil
        ws.profile.attention.school.accountMark = ws.profile.attention.school.accountMark ?? snapshot.accountMark
    }

    /// Everything read before a problem stays, marked with when it was last right.
    private func noteSchool(_ error: Error) {
        let problem = (error as? SchoolError) ?? .canceled
        guard problem != .canceled else { return }
        changeAttention { settings in
            settings.school.lastProblem = Self.explain(problem)
            settings.school.status = switch problem {
            case .expired: .expired
            case .blocked, .wrongScopes: .blocked
            case .offline: .offline
            case .notConfigured, .canceled, .unreadable, .server: .failed
            }
        }
    }

    nonisolated static func explain(_ problem: SchoolError) -> String {
        switch problem {
        case .notConfigured: String(localized: "This copy of Afterlife has no Google client ID yet. Adding assignments by hand and from a file still works.")
        case .canceled: ""
        case .expired: String(localized: "The sign-in has expired. Connect again to keep it up to date.")
        case .offline: String(localized: "No connection. What you see is from the last successful update.")
        case .blocked: String(localized: "Your school or Google didn’t allow this. A school administrator may need to approve Afterlife.")
        case .wrongScopes: String(localized: "Both permissions are needed: your classes, and your own assignments. Connect again and leave both ticked.")
        case .unreadable: String(localized: "Classroom sent something Afterlife couldn’t read. Try again later.")
        case .server(let code): String(localized: "Classroom didn’t respond properly (code \(code)). Try again later.")
        }
    }

    /// Signs out. The assignments already read stay until they are deleted.
    func disconnectSchool() async {
        await services.school.disconnect()
        changeAttention { $0.school.status = .off; $0.school.lastProblem = nil; $0.school.unfinishedCourses = [] }
    }

    func deleteSchool() async {
        await services.school.disconnect()
        deleteAttention(.school)
        changeAttention { $0.school = SchoolConnection(); $0.calendarOn = false }
    }
}
