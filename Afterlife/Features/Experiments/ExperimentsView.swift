import SwiftUI

struct ExperimentsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let current = model.workspace.currentExperiment
        let past = model.workspace.experiments.filter { $0.status == .ended || $0.status == .archived }.sorted { $0.createdAt > $1.createdAt }
        NavigationStack(path: $model.experimentPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    if let current {
                        CurrentExperiment(experiment: current)
                    } else {
                        Text("Try two ways of doing something, on days picked at random, and see which one suits you.")
                            .font(.title3).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if !past.isEmpty { pastList(past) }
                    library(isBusy: current != nil)
                }
                .padding(Metrics.margin).padding(.bottom, 24)
            }
            .pageBackground().navigationTitle("Experiments").toolbar { SettingsButton() }
            .navigationDestination(for: UUID.self) { ExperimentDetail(id: $0) }
        }
    }

    private func pastList(_ list: [Experiment]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Finished")
            ForEach(list) { item in
                NavigationLink(value: item.id) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.question).multilineTextAlignment(.leading)
                            Text(ExperimentResultText.headline(result(item))).font(.subheadline).foregroundStyle(Palette.secondary).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").foregroundStyle(Palette.secondary).accessibilityHidden(true)
                    }
                    .padding(.vertical, 10).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityIdentifier("pastExperiment")
                Divider()
            }
        }
    }

    private func result(_ item: Experiment) -> ExperimentEngine.Result {
        ExperimentEngine.analyze(item, assignments: model.workspace.assignments(for: item.id), observations: model.workspace.observations(for: item.id))
    }

    private func library(isBusy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: isBusy ? "For later" : "Start with a question")
            if isBusy { Text("One experiment runs at a time, so each result stays clear.").font(.subheadline).foregroundStyle(Palette.secondary) }
            ForEach(ExperimentTemplate.all) { template in
                Button { model.sheet = .experimentSetup(template.id) } label: {
                    AdaptiveRow(alignment: .top, spacing: 14) {
                        Image(systemName: template.symbol).font(.title3).foregroundStyle(Palette.action).frame(minWidth: 30).accessibilityHidden(true)
                        Text(template.question).font(.body.weight(.medium)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .surface(padding: 18)
                }
                .buttonStyle(.plain).disabled(isBusy).opacity(isBusy ? 0.55 : 1).accessibilityIdentifier("template.\(template.id)")
            }
            Button("Design your own") { model.sheet = .experimentSetup(nil) }.buttonStyle(QuietButtonStyle()).disabled(isBusy)
        }
    }
}

/// The two routines on one timeline. A sits above the line, B below, and shape repeats the letter.
struct TrialTimeline: View {
    var assignments: [TrialAssignment]
    var observations: [TrialObservation]
    var today: LocalDay
    var metric: TrialMetric
    var showsValues: Bool

    var body: some View {
        let byID = Dictionary(observations.map { ($0.assignmentID, $0) }, uniquingKeysWith: { $1 })
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(assignments) { slot in
                    let value = byID[slot.id]?.value
                    let isPast = slot.day <= today
                    VStack(spacing: 6) {
                        marker(slot, value: value, isPast: isPast).opacity(slot.condition == .a ? 1 : 0)
                        Rectangle().fill(Palette.hairline).frame(width: 34, height: 1)
                        marker(slot, value: value, isPast: isPast).opacity(slot.condition == .b ? 1 : 0)
                        Text(slot.day.components.day, format: .number).font(.caption).foregroundStyle(slot.day == today ? Palette.ink : Palette.secondary).fontWeight(slot.day == today ? .bold : .regular)
                    }
                }
            }
        }
        .defaultScrollAnchor(assignments.contains { $0.day < today - 6 } ? .trailing : .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timeline")
        .accessibilityValue(Text("\(observations.filter { $0.value != nil }.count) of \(Phrase.days(assignments.count)) recorded"))
    }

    private func marker(_ slot: TrialAssignment, value: Double?, isPast: Bool) -> some View {
        let recorded = value != nil
        // Future days stay unlabeled so the order can't shape plans.
        let known = slot.day <= today
        return ZStack {
            RoundedRectangle(cornerRadius: slot.condition == .a ? 16 : 7, style: .continuous)
                .fill(recorded ? (slot.condition == .a ? Palette.violet : Palette.teal) : .clear)
            RoundedRectangle(cornerRadius: slot.condition == .a ? 16 : 7, style: .continuous)
                .strokeBorder(recorded ? .clear : Palette.secondary, style: .init(lineWidth: 1.5, dash: isPast ? [] : [3, 3]))
            Group {
                if showsValues, let value { metric.isBinary ? Text(Image(systemName: value >= 0.5 ? "checkmark" : "minus")) : Text(value, format: .number.precision(.fractionLength(0))) }
                else if known { Text(recorded || slot.day == today ? slot.condition.letter : "?") }
            }
            .font(.footnote.weight(.bold)).foregroundStyle(recorded ? Color.white : Palette.secondary)
        }
        .frame(width: 34, height: 34)
    }
}

private struct CurrentExperiment: View {
    @Environment(AppModel.self) private var model
    var experiment: Experiment

    var body: some View {
        let slots = model.workspace.assignments(for: experiment.id)
        let answers = model.workspace.observations(for: experiment.id)
        let observed = Set(answers.filter { $0.value != nil }.map(\.assignmentID))
        let isComplete = ExperimentEngine.isComplete(slots, observed: observed, today: model.today)
        VStack(alignment: .leading, spacing: 22) {
            Text(experiment.question).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
            TrialTimeline(assignments: slots, observations: answers, today: model.today, metric: experiment.metric, showsValues: false)
            if experiment.status == .paused {
                EmptyNote(title: "Paused", message: "Everything recorded is kept. Days you haven’t reached yet will move to later dates.") {
                    Button("Resume") { model.resumeExperiment(experiment.id) }.buttonStyle(PrimaryButtonStyle()).padding(.top, 8)
                }
            } else if isComplete {
                EmptyNote(title: "All days are in", message: "You can see how the two routines compared.") {
                    Button("See the result") { model.endExperiment(experiment.id); model.experimentPath = [experiment.id] }.buttonStyle(PrimaryButtonStyle()).padding(.top, 8)
                }
            } else if let slot = model.todaysSlot(experiment) {
                TodayTrial(experiment: experiment, slot: slot)
            } else if let next = slots.first(where: { $0.day > model.today }) {
                EmptyNote(title: "Nothing to do today", message: "Your next day is \(Phrase.mediumDate(next.day)).")
            }
            NavigationLink(value: experiment.id) { Text("Details and options") }.buttonStyle(TextButtonStyle()).accessibilityIdentifier("experimentDetails")
        }
    }
}

/// Today in three steps: pick a time, follow the routine, answer once.
struct TodayTrial: View {
    @Environment(AppModel.self) private var model
    var experiment: Experiment
    var slot: TrialAssignment
    @State private var time = Date()
    @State private var editsAnswer = false

    var body: some View {
        let answer = model.observation(for: slot)
        VStack(alignment: .leading, spacing: 18) {
            if experiment.metric.asksForStartTime && slot.plannedMinute == nil {
                Text("When do you plan to start today?").font(.headline)
                DatePicker("Start time", selection: $time, displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity).frame(height: 150).clipped()
                Button("Set time and see today’s routine") { model.setPlannedMinute(model.minuteOfDay(time), for: slot) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("setTrialTime")
            } else {
                AdaptiveRow(alignment: .top, spacing: 14) {
                    Text(slot.condition.letter).font(.title2.bold()).foregroundStyle(.white).frame(width: 46, height: 46)
                        .background(slot.condition == .a ? Palette.violet : Palette.teal, in: .rect(cornerRadius: slot.condition == .a ? 23 : 10, style: .continuous)).accessibilityLabel("Routine \(slot.condition.letter)")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(slot.condition == .a ? experiment.routineA : experiment.routineB).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        if let minute = slot.plannedMinute { Text("Planned for \(Phrase.time(minuteOfDay: minute))").foregroundStyle(Palette.secondary) }
                    }
                }
                if answer?.value == nil && !editsAnswer {
                    if experiment.metric != .yesNo { Button("Start the task") { model.startTrialSession(experiment, slot: slot) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("startTrial") }
                    Button("Answer by hand") { editsAnswer = true }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("answerByHand")
                } else {
                    TrialAnswer(experiment: experiment, slot: slot)
                }
            }
        }
        .surface()
        .onAppear { time = model.today.date(minuteOfDay: 16 * 60, in: model.clock.timeZone()) }
    }
}

/// The answer and how closely the routine was followed. The two are always separate questions.
struct TrialAnswer: View {
    @Environment(AppModel.self) private var model
    var experiment: Experiment
    var slot: TrialAssignment
    @State private var minutes = 15

    var body: some View {
        let answer = model.observation(for: slot)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text(experiment.outcomeQuestion).font(.headline)
                if experiment.metric.isBinary {
                    AdaptiveRow(spacing: 8) {
                        ChoiceChip(title: String(localized: "Yes"), isSelected: answer?.value == 1, fills: true) { save(1, answer) }.accessibilityIdentifier("trial.yes")
                        ChoiceChip(title: String(localized: "No"), isSelected: answer?.value == 0, fills: true) { save(0, answer) }.accessibilityIdentifier("trial.no")
                        ChoiceChip(title: String(localized: "Not sure"), isSelected: answer != nil && answer?.value == nil, fills: true) { save(nil, answer) }
                    }
                } else {
                    MinuteStepper(title: "Minutes", minutes: $minutes, range: 0...600, step: 1)
                    Button("Save minutes") { save(Double(minutes), answer) }.buttonStyle(QuietButtonStyle())
                }
                if answer?.sessionID != nil { Text("Filled in from your session. Change it if it’s wrong.").font(.footnote).foregroundStyle(Palette.secondary) }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Did you follow the routine?").font(.headline)
                AdaptiveRow(spacing: 8) {
                    ForEach(Adherence.allCases) { option in
                        ChoiceChip(title: option.title, isSelected: answer?.adherence == option, fills: true) { model.record(answer?.value, adherence: option, for: slot, missingReason: answer?.missingReason) }.accessibilityIdentifier("adherence.\(option.rawValue)")
                    }
                }
            }
        }
        .onAppear { minutes = Int(answer?.value ?? 15) }
    }

    private func save(_ value: Double?, _ answer: TrialObservation?) {
        model.record(value, adherence: answer?.adherence, for: slot, missingReason: value == nil ? String(localized: "You weren’t sure") : nil)
    }
}

enum ExperimentResultText {
    static func headline(_ result: ExperimentEngine.Result) -> String {
        guard result.hasEnough, let difference = result.difference else { return String(localized: "Too little information to compare") }
        if abs(difference) < 0.05 { return String(localized: "No difference between A and B") }
        let leader = difference > 0 ? "B" : "A"
        if result.metric.isBinary { return String(localized: "\(leader) was ahead by \(abs(difference).formatted(.number.precision(.fractionLength(1)))) percentage points") }
        return String(localized: "\(leader) was ahead by \(abs(difference).formatted(.number.precision(.fractionLength(0...1)))) minutes at the median")
    }
}

struct ExperimentDetail: View {
    @Environment(AppModel.self) private var model
    var id: UUID
    @State private var confirms: Confirmation?
    @State private var editing: TrialAssignment?
    @State private var keeps: TrialCondition?

    private enum Confirmation: Identifiable { case end, delete; var id: Self { self } }

    var body: some View {
        if let experiment = model.workspace.experiments[id: id] {
            let slots = model.workspace.assignments(for: id)
            let answers = model.workspace.observations(for: id)
            let isOver = experiment.status == .ended || experiment.status == .archived
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    Text(experiment.question).font(.title.bold()).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    if experiment.design == .beforeAfter { Text("Before and after. Without random days, other changes could explain a difference.").foregroundStyle(Palette.secondary) }
                    if isOver { ResultPanel(experiment: experiment, result: ExperimentEngine.analyze(experiment, assignments: slots, observations: answers)) }
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "Days")
                        TrialTimeline(assignments: slots, observations: answers, today: isOver ? (slots.last?.day ?? model.today) : model.today, metric: experiment.metric, showsValues: isOver)
                        Text("\(answers.filter { $0.value != nil }.count) of \(Phrase.days(slots.count)) recorded").font(.subheadline).foregroundStyle(Palette.secondary).accessibilityIdentifier("recordedDays")
                        if !isOver { Text("Results stay hidden until the end, so they can’t sway your answers.").font(.subheadline).foregroundStyle(Palette.secondary) }
                    }
                    routines(experiment)
                    history(experiment, slots, answers)
                    options(experiment, isOver: isOver)
                }
                .padding(Metrics.margin).padding(.bottom, 24)
            }
            .pageBackground().navigationBarTitleDisplayMode(.inline)
            .sheet(item: $editing) { slot in AnswerSheet(experiment: experiment, slot: slot) }
            .sheet(item: $keeps) { condition in KeepRoutineSheet(experiment: experiment, condition: condition) }
            .alert(confirms == .delete ? "Delete this experiment?" : "End this experiment?", isPresented: Binding(get: { confirms != nil }, set: { if !$0 { confirms = nil } }), presenting: confirms) { kind in
                Button(kind == .delete ? "Delete" : "End now", role: .destructive) { kind == .delete ? model.deleteExperiment(id) : model.endExperiment(id) }
                Button("Cancel", role: .cancel) {}
            } message: { kind in
                Text(kind == .delete ? "This removes \(Phrase.days(slots.count)) and \(answers.count) answers. Activities you logged stay." : "Days you haven’t reached count as not recorded.")
            }
        } else {
            EmptyNote(title: "This experiment was deleted", message: "Go back to see the others.").padding(Metrics.margin).frame(maxHeight: .infinity, alignment: .top).pageBackground()
        }
    }

    private func routines(_ experiment: Experiment) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "The two routines")
            Label(experiment.routineA, systemImage: "a.circle.fill")
            Label(experiment.routineB, systemImage: "b.square.fill")
            Text("Question each day: \(experiment.outcomeQuestion)").foregroundStyle(Palette.secondary)
            if experiment.version > 1 { Text("Version \(experiment.version). The earlier version is kept under Finished.").font(.footnote).foregroundStyle(Palette.secondary) }
        }
    }

    @ViewBuilder private func history(_ experiment: Experiment, _ slots: [TrialAssignment], _ answers: [TrialObservation]) -> some View {
        let past = slots.filter { $0.day <= model.today }
        if !past.isEmpty {
            DisclosureGroup("Answers and edits") {
                ForEach(past.reversed()) { slot in
                    let answer = answers.first { $0.assignmentID == slot.id }
                    Button { editing = slot } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(Phrase.shortDate(slot.day)), routine \(slot.condition.letter)")
                                if let answer, !answer.revisions.isEmpty { Text("Edited \(Phrase.times(answer.revisions.count))").font(.footnote).foregroundStyle(Palette.secondary) }
                                if let reason = answer?.missingReason, answer?.value == nil { Text(reason).font(.footnote).foregroundStyle(Palette.secondary) }
                            }
                            Spacer()
                            Text(text(answer?.value, experiment.metric)).foregroundStyle(answer?.value == nil ? Palette.secondary : Palette.ink)
                        }
                        .frame(minHeight: 48).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
            .tint(Palette.action)
        }
    }

    private func text(_ value: Double?, _ metric: TrialMetric) -> String {
        guard let value else { return String(localized: "Not recorded") }
        return metric.isBinary ? (value >= 0.5 ? String(localized: "Yes") : String(localized: "No")) : Phrase.duration(Int(value * 60))
    }

    @ViewBuilder private func options(_ experiment: Experiment, isOver: Bool) -> some View {
        VStack(spacing: 10) {
            if isOver {
                Menu("Keep a routine") {
                    Button("Keep A") { keeps = .a }
                    Button("Keep B") { keeps = .b }
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Repeat this test") { model.sheet = .experimentSetup("repeat:" + id.uuidString) }.buttonStyle(QuietButtonStyle()).disabled(model.workspace.currentExperiment != nil)
                if experiment.status == .ended { Button("Archive") { model.archiveExperiment(id) }.buttonStyle(QuietButtonStyle()) }
            } else {
                if experiment.status == .active { Button("Pause") { model.pauseExperiment(id) }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("pauseExperiment") }
                else { Button("Resume") { model.resumeExperiment(id) }.buttonStyle(PrimaryButtonStyle()) }
                Button("Change the question or measure") { model.sheet = .experimentSetup("revise:" + id.uuidString) }.buttonStyle(QuietButtonStyle())
                Button("End early") { confirms = .end }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("endExperiment")
            }
            Button("Delete experiment", role: .destructive) { confirms = .delete }.destructive().frame(minHeight: 44)
        }
    }
}

private struct AnswerSheet: View {
    @Environment(AppModel.self) private var model
    var experiment: Experiment
    var slot: TrialAssignment
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(slot.condition == .a ? experiment.routineA : experiment.routineB).font(.title3.weight(.semibold))
                    TrialAnswer(experiment: experiment, slot: slot)
                    if let revisions = model.observation(for: slot)?.revisions, !revisions.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Earlier answers").font(.headline)
                            ForEach(Array(revisions.enumerated()), id: \.offset) { _, revision in
                                LabeledContent(revision.at.formatted(date: .abbreviated, time: .shortened), value: revision.value.map { experiment.metric.isBinary ? ($0 >= 0.5 ? String(localized: "Yes") : String(localized: "No")) : Phrase.duration(Int($0 * 60)) } ?? String(localized: "Not recorded"))
                            }
                        }
                    }
                }
                .padding(Metrics.margin)
            }
            .pageBackground().navigationTitle(Phrase.mediumDate(slot.day)).navigationBarTitleDisplayMode(.inline).toolbar { CloseButton() }
        }
        .foregroundStyle(Palette.ink).presentationDetents([.medium, .large])
    }
}

/// Denominators first, the difference next, and the limits always in view.
private struct ResultPanel: View {
    @Environment(AppModel.self) private var model
    var experiment: Experiment
    var result: ExperimentEngine.Result

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(ExperimentResultText.headline(result)).font(.title2.bold()).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("resultHeadline")
            arm(.a, result.a, experiment.routineA)
            arm(.b, result.b, experiment.routineB)
            if let difference = result.difference {
                LabeledContent(experiment.metric.isBinary ? "B compared with A" : "B compared with A, median") {
                    Text(experiment.metric.isBinary ? Phrase.points(difference) : "\(difference.formatted(.number.precision(.fractionLength(0...1)).sign(strategy: .always()))) min").font(.time(.body)).foregroundStyle(Palette.ink)
                }
                .accessibilityIdentifier("resultDifference")
                if result.hasEnough {
                    Text(abs(difference) >= experiment.usefulDifference ? "That’s at least the difference you said would matter to you." : "That’s smaller than the difference you said would matter to you.")
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("What to keep in mind").font(.headline)
                Text("\(result.recorded) of \(Phrase.days(result.planned)) recorded.").accessibilityIdentifier("coverage")
                if !result.missingDays.isEmpty { Text("Missing: \(result.missingDays.map(Phrase.shortDate).joined(separator: ", ")). A missing day is left out, never counted as a no.").accessibilityIdentifier("missingDays") }
                if result.a.notFollowed + result.b.notFollowed > 0 { Text("The routine wasn’t fully followed on \(Phrase.days(result.a.notFollowed + result.b.notFollowed)). Those days still count, which can make the two look more alike.") }
                if !result.hasEnough { Text("A comparison needs at least five recorded days for each routine and 70% of planned days.") }
                else { Text("This is a small personal test. It can point you somewhere, but chance alone could produce a difference like this.") }
            }
            .font(.subheadline).foregroundStyle(Palette.secondary)
        }
        .surface()
    }

    private func arm(_ condition: TrialCondition, _ arm: ExperimentEngine.Arm, _ routine: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            AdaptiveRow(alignment: .firstTextBaseline) {
                Text("\(condition.letter). \(routine)").fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                Text(experiment.metric.isBinary ? (arm.rate.map(Phrase.percent) ?? "–") : (arm.median.map { Phrase.duration(Int($0 * 60)) } ?? "–")).font(.time(.title2, weight: .bold)).accessibilityIdentifier("rate.\(condition.letter)")
            }
            if experiment.metric.isBinary {
                HStack(spacing: 4) {
                    ForEach(0..<max(arm.planned, 1), id: \.self) { index in
                        let recorded = index < arm.recorded
                        RoundedRectangle(cornerRadius: 3).fill(index < arm.successes ? (condition == .a ? Palette.violet : Palette.teal) : recorded ? Palette.control : .clear)
                            .overlay { if !recorded { RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.secondary, style: .init(lineWidth: 1, dash: [3, 2])) } }.frame(height: 12)
                    }
                }
                .accessibilityHidden(true)
            }
            Text(experiment.metric.isBinary ? "\(arm.successes) of \(arm.recorded) recorded days" : "Median of \(Phrase.days(arm.recorded))").font(.subheadline).foregroundStyle(Palette.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Turns a routine into an editable plan. Nothing is added until it's confirmed here.
private struct KeepRoutineSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var experiment: Experiment
    var condition: TrialCondition
    @State private var title = ""
    @State private var minutes = 15
    @State private var weekdays: Set<Weekday> = []
    @State private var hasTime = false
    @State private var time = Date()

    var body: some View {
        NavigationStack {
            JournalForm {
                Section("Routine") { TextField("Routine", text: $title, axis: .vertical).roomyPrompt(); MinuteStepper(title: "Time", minutes: $minutes) }
                Section("Repeat on") { WeekdayPicker(selection: $weekdays, weekStart: model.weekStart) }
                Section { Toggle("At a set time", isOn: $hasTime); if hasTime { DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute) } }
            }
            .journalList().navigationTitle("Keep routine \(condition.letter)").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add to plan") {
                        let snapshot = ActivitySnapshot(activityID: nil, title: title, minutes: minutes, area: experiment.activity?.area ?? .custom, goalID: experiment.activity?.goalID)
                        model.addPlan(snapshot, day: model.today, minuteOfDay: hasTime ? model.minuteOfDay(time) : nil, reminder: false, repeats: weekdays)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || weekdays.isEmpty)
                }
            }
        }
        .foregroundStyle(Palette.ink)
        .onAppear {
            let routine = condition == .a ? experiment.routineA : experiment.routineB
            title = experiment.activity.map { "\(routine): \($0.title)" } ?? routine
            minutes = experiment.minutes(for: condition)
            weekdays = experiment.weekdays
            time = model.today.date(minuteOfDay: 16 * 60, in: model.clock.timeZone())
        }
    }
}

struct ExperimentSetup: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var templateID: String?
    @State private var draft: AppModel.TrialDraft?
    @State private var previous: Experiment?

    var body: some View {
        NavigationStack {
            if let draft {
                form(Binding(get: { self.draft ?? draft }, set: { self.draft = $0 }))
            } else { Color.clear }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard draft == nil else { return }
        if let text = templateID, let split = text.firstIndex(of: ":"), let source = model.workspace.experiments[id: UUID(uuidString: String(text[text.index(after: split)...]))] {
            draft = model.draft(from: source)
            if text.hasPrefix("revise") { previous = source }
        } else {
            draft = model.draft(from: ExperimentTemplate.all.first { $0.id == templateID })
        }
    }

    private func form(_ draft: Binding<AppModel.TrialDraft>) -> some View {
        let value = draft.wrappedValue
        let days = ExperimentEngine.eligibleDays(from: value.startDay, weekdays: value.weekdays, count: value.plannedCount)
        return JournalForm {
            if previous != nil { Section { Text("Changing the question starts a new version. What you’ve recorded stays with the old one.").foregroundStyle(Palette.secondary) } }
            Section("Question") { TextField("Question", text: draft.question, prompt: Text("Does … help me …?"), axis: .vertical).roomyPrompt() }
            Section {
                LabeledContent { TextField("Routine A", text: draft.routineA, prompt: Text("The way you do it now"), axis: .vertical).roomyPrompt() } label: { Image(systemName: "a.circle.fill").accessibilityLabel("A") }
                LabeledContent { TextField("Routine B", text: draft.routineB, prompt: Text("One small change"), axis: .vertical).roomyPrompt() } label: { Image(systemName: "b.square.fill").accessibilityLabel("B") }
            } header: { Text("Two routines") } footer: { Text("Keep both easy and safe. This isn’t for medicine, food, sleep or anything risky.") }
            Section("What you’ll record") {
                Picker("Measure", selection: draft.metric) { ForEach(TrialMetric.allCases) { Text($0.title).tag($0) } }
                    .onChange(of: value.metric) { _, metric in draft.wrappedValue.usefulDifference = metric.isBinary ? 20 : 5; draft.wrappedValue.outcomeQuestion = metric == .yesNo ? "" : metric.title + "?" }
                if value.metric == .yesNo { TextField("Yes or no question", text: draft.outcomeQuestion, prompt: Text("Did it feel easier?"), axis: .vertical).roomyPrompt() }
                Stepper(value: draft.usefulDifference, in: 5...80, step: 5) {
                    LabeledContent("Smallest difference that matters") { Text(value.metric.isBinary ? "\(Int(value.usefulDifference)) points" : "\(Int(value.usefulDifference)) min") }
                }
            }
            Section {
                WeekdayPicker(selection: draft.weekdays, weekStart: model.weekStart)
                Stepper(value: draft.plannedCount, in: 6...60, step: 2) { LabeledContent("Days to include") { Text(value.plannedCount, format: .number) } }
                DatePicker("Start", selection: Binding(get: { value.startDay.date(minuteOfDay: 720, in: model.clock.timeZone()) }, set: { draft.wrappedValue.startDay = LocalDay($0, in: model.clock.timeZone()) }), in: model.today.start(in: model.clock.timeZone())..., displayedComponents: .date)
            } header: { Text("When") } footer: {
                if let last = days.last { Text("\(Phrase.days(days.count)) on the weekdays you chose, ending \(Phrase.fullDate(last)).").accessibilityIdentifier("projectedEnd") }
            }
            Section {
                Picker("How days are chosen", selection: draft.design) { Text("Random, in balanced pairs").tag(TrialDesign.randomizedPairs); Text("A first, then B").tag(TrialDesign.beforeAfter) }
            } footer: { Text(value.design == .randomizedPairs ? "Each weekday is split between A and B, so neither gets all the easy days." : "Simpler, but observational: anything else that changes halfway can look like an effect.") }
            Section { taskFields(draft) } header: { Text("Task") } footer: { Text("Starting this task from the experiment fills in the answer for you.") }
        }
        .journalList().navigationTitle(previous == nil ? "New experiment" : "New version").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Start") { model.startExperiment(value, replacing: previous); dismiss() }.disabled(!value.isValid).accessibilityIdentifier("startExperiment")
            }
        }
    }

    @ViewBuilder private func taskFields(_ draft: Binding<AppModel.TrialDraft>) -> some View {
        TextField("Task", text: Binding(get: { draft.wrappedValue.activity?.title ?? "" }, set: { text in
            var task = draft.wrappedValue.activity ?? ActivitySnapshot(activityID: nil, title: "", minutes: 15, area: .custom, goalID: nil)
            task.title = text
            draft.wrappedValue.activity = text.isEmpty ? nil : task
        }), prompt: Text("Review my notes"), axis: .vertical)
        if let a = draft.wrappedValue.minutesA, let b = draft.wrappedValue.minutesB {
            MinuteStepper(title: "Time for A", minutes: Binding(get: { a }, set: { draft.wrappedValue.minutesA = $0 }))
            MinuteStepper(title: "Time for B", minutes: Binding(get: { b }, set: { draft.wrappedValue.minutesB = $0 }))
        } else if draft.wrappedValue.activity != nil {
            MinuteStepper(title: "Time", minutes: Binding(get: { draft.wrappedValue.activity?.minutes ?? 15 }, set: { draft.wrappedValue.activity?.minutes = $0 }))
        }
    }
}

/// The single active experiment, on Today.
struct ExperimentStrip: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let experiment = model.workspace.currentExperiment, let slot = model.todaysSlot(experiment) {
            let answered = model.observation(for: slot)?.value != nil
            Button { model.tab = .experiments; model.experimentPath = [] } label: {
                HStack(spacing: 14) {
                    Image(systemName: "arrow.left.arrow.right").foregroundStyle(Palette.action).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(experiment.question).multilineTextAlignment(.leading)
                        Text(answered ? "Recorded for today" : slot.plannedMinute == nil && experiment.metric.asksForStartTime ? "Pick today’s start time" : "Check in when you’re ready").font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(Palette.secondary).accessibilityHidden(true)
                }
                .surface(padding: 16)
            }
            .buttonStyle(.plain).accessibilityIdentifier("experimentStrip")
        }
    }
}
