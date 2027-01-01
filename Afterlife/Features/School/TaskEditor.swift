import SwiftUI

/// One assignment: what it is, what happened to it, and the story around its start.
struct TaskEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: UUID?
    @State private var draft: SchoolTask?
    @State private var hasDue = false
    @State private var hasTime = false
    @State private var due = Date.now
    @State private var hasPlan = false
    @State private var plan = Date.now
    @State private var effort = 0
    @State private var entersTime = false
    @State private var turnInTime = Date.now
    @State private var confirmsDelete = false

    var body: some View {
        NavigationStack {
            JournalForm {
                if let saved = id.flatMap({ model.workspace.tasks[id: $0] }) { status(saved) }
                if draft != nil { fields }
                if let id { Section { Button("Delete assignment", role: .destructive) { confirmsDelete = true }.destructive().alert("Delete this assignment?", isPresented: $confirmsDelete) { Button("Delete", role: .destructive) { model.deleteTask(id); dismiss() }; Button("Cancel", role: .cancel) {} } message: { Text("Its work times go too. Nothing changes in Classroom.") } } }
            }
            .journalList().navigationTitle(id == nil ? "New assignment" : "Assignment").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.unavailable((draft?.title ?? "").trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("saveTask") }
            }
        }
        .onAppear(perform: load)
    }

    // MARK: What happened

    @ViewBuilder private func status(_ task: SchoolTask) -> some View {
        let blocks = model.workspace.workBlocks.filter { $0.taskID == task.id }, running = blocks.contains(where: \.isRunning), paused = !running && blocks.contains(where: \.isOpen)
        Section {
            VStack(alignment: .leading, spacing: 14) {
                TimelineView(.periodic(from: .now, by: running ? 1 : 60)) { _ in
                    let worked = SchoolEngine.worked(blocks, now: model.clock.read())
                    AdaptiveRow(alignment: .firstTextBaseline) {
                        Label(running ? String(localized: "Working now") : SchoolEngine.state(task, now: model.clock.now, today: model.today).title, systemImage: running ? "record.circle" : SchoolEngine.state(task, now: model.clock.now, today: model.today).symbol).font(.headline)
                        Spacer(minLength: 0)
                        if worked > 0 { Text(Phrase.clockLength(worked)).font(.time(.title3)).accessibilityLabel("Worked \(Phrase.spokenLength(worked))") }
                    }
                }
                if let current = task.currentSubmission, let text = SchoolText.margin(SlipEngine.margin(task, current)) { Text(text).font(.subheadline).foregroundStyle(Palette.secondary) }
                if task.currentSubmission == nil {
                    AdaptiveRow(spacing: 10) {
                        if running { Button("Pause") { model.pauseWork(task.id) }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("pauseWork") }
                        else { Button(paused ? "Resume" : "Start work") { model.startWork(task.id) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("startWork") }
                        if running || paused { Button("Stop") { model.finishWork(task.id) }.buttonStyle(QuietButtonStyle()) }
                    }
                    AdaptiveRow(spacing: 10) {
                        Button("Mark turned in now") { model.markSubmitted(task.id) }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("markSubmitted")
                        Button("Earlier time…") { turnInTime = model.clock.now; withAnimation(Motion.quick) { entersTime.toggle() } }.buttonStyle(QuietButtonStyle())
                    }
                    if entersTime {
                        DatePicker("Turned in", selection: $turnInTime, in: ...model.clock.now)
                        Button("Save that time") { model.markSubmitted(task.id, at: turnInTime); entersTime = false }.buttonStyle(QuietButtonStyle())
                    }
                }
            }
            .buttonStyle(.plain).padding(.vertical, 6)
            if task.plannedStart != nil { NavigationLink { StoryView(taskID: task.id) } label: { Label("What happened around the start", systemImage: "camera.filters") }.accessibilityIdentifier("story") }
        } footer: { Text("Marking it here only writes it down. You still turn it in where your school asks you to.") }
    }

    // MARK: Fields

    private var fields: some View {
        Group {
            Section {
                TextField("Title", text: text(\.title)).accessibilityIdentifier("taskTitle")
                TextField("Class (optional)", text: text(\.course))
            }
            Section {
                Toggle("Has a deadline", isOn: $hasDue)
                if hasDue {
                    DatePicker("Due", selection: $due, displayedComponents: hasTime ? [.date, .hourAndMinute] : [.date])
                    Toggle("Has a time", isOn: $hasTime)
                }
            } footer: { if hasDue && !hasTime { Text("Without a time, only days are compared. Afterlife won’t guess midnight.") } }
            Section {
                Toggle("Plan when to start", isOn: $hasPlan).accessibilityIdentifier("hasPlan")
                if hasPlan { DatePicker("Start", selection: $plan) }
                Stepper(value: $effort, in: 0...480, step: 5) { LabeledContent("Expected work") { Text(effort == 0 ? String(localized: "Not sure") : Phrase.minutes(effort)) } }
            }
            if let id, let saved = model.workspace.tasks[id: id], SchoolEngine.startSlip(saved, blocks: model.workspace.workBlocks).map({ $0 > 60 }) ?? false || saved.reasons.isEmpty == false {
                Section {
                    FlowLayout { ForEach(DelayReason.allCases) { reason in ChoiceChip(title: reason.title, isSelected: saved.reasons.contains(reason)) { model.setReasons(id, saved.reasons.symmetricDifference([reason])) } } }.buttonStyle(.plain)
                } header: { Text("What got in the way?") } footer: { Text("Optional. Kept as your own words, never as a score.") }
            }
        }
    }

    private func text(_ key: WritableKeyPath<SchoolTask, String>) -> Binding<String> { Binding(get: { draft?[keyPath: key] ?? "" }, set: { draft?[keyPath: key] = $0 }) }

    private func load() {
        guard draft == nil else { return }
        let now = model.clock.now, zone = model.clock.timeZone()
        let task = id.flatMap { model.workspace.tasks[id: $0] } ?? SchoolTask(title: "", now: now)
        draft = task
        hasDue = task.due != nil
        hasTime = task.due?.minute != nil
        due = task.due.map { $0.instant ?? $0.day.date(minuteOfDay: $0.minute ?? 1_320, in: zone) } ?? (model.today + 1).date(minuteOfDay: 1_320, in: zone)
        hasPlan = task.plannedStart != nil
        plan = task.plannedStart ?? now.addingTimeInterval(3_600)
        effort = task.effortMinutes ?? 0
    }

    private func save() {
        guard var task = draft else { return }
        let zone = model.clock.timeZone()
        // Actions on this page may have changed the saved copy, so only the fields are replaced.
        if let id, let saved = model.workspace.tasks[id: id] { let title = task.title, course = task.course; task = saved; task.title = title; task.course = course }
        if hasDue {
            let minute = hasTime ? CueLearner.minuteOfDay(due, zone) : nil
            let next = DueMoment(day: LocalDay(due, in: zone), minute: minute, timeZoneID: minute == nil ? nil : zone.identifier)
            if task.due?.instant == nil || task.due?.instant != next.instant { task.due = next }
        } else { task.due = nil }
        task.plannedStart = hasPlan ? plan : nil
        task.plannedZoneID = hasPlan ? zone.identifier : nil
        task.effortMinutes = effort == 0 ? nil : effort
        model.saveTask(task)
        model.changeAttention { $0.schoolOn = true }
        dismiss()
    }
}
