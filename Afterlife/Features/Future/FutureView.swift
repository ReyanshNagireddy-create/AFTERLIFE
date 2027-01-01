import Charts
import SwiftUI

struct FutureView: View {
    @Environment(AppModel.self) private var model
    @State private var goalID: UUID?
    @State private var draft: ScenarioPlan?
    @State private var showsMath = false
    @State private var showsChart = false
    @State private var compared: UUID?
    @State private var savesPlan = false
    @State private var planName = ""

    var body: some View {
        let goals = model.workspace.activeGoals
        let goal = goals.first { $0.id == goalID } ?? goals.first
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    if let goal {
                        if goals.count > 1 {
                            FlowLayout {
                                ForEach(goals) { item in ChoiceChip(title: item.title, symbol: item.area.symbol, isSelected: item.id == goal.id) { goalID = item.id; draft = nil; compared = nil } }
                            }
                        }
                        planner(goal)
                        SkillPath(goal: goal)
                    } else {
                        EmptyNote(title: "Choose something to look ahead at", message: "Add a goal and you can see what a few small sessions a week would add up to.") {
                            Button("Add a goal") { model.sheet = .goal(nil) }.buttonStyle(PrimaryButtonStyle()).padding(.top, 8)
                        }
                    }
                    Achievements()
                }
                .padding(Metrics.margin).padding(.bottom, 24)
            }
            .pageBackground().navigationTitle("Future").toolbar { SettingsButton() }
            .alert("Name this plan", isPresented: $savesPlan) {
                TextField("Plan name", text: $planName)
                Button("Save") { if let goal, let draft { model.saveScenario(goalID: goal.id, name: planName.isEmpty ? String(localized: "Plan") : planName, plan: draft) } }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func current(_ goal: Goal) -> ScenarioPlan {
        ScenarioPlan(minutes: goal.minutes, sessionsPerWeek: goal.sessionsPerWeek, followThrough: 1, startDay: model.today, weeks: draft?.weeks ?? 12, weekdays: goal.preferredDays)
    }

    @ViewBuilder private func planner(_ goal: Goal) -> some View {
        let now = current(goal)
        let plan = draft ?? now
        let other = model.workspace.scenarios.first { $0.id == compared }
        let base = other?.plan ?? now
        let a = FutureEngine.project(ScenarioPlan(minutes: base.minutes, sessionsPerWeek: base.sessionsPerWeek, followThrough: base.followThrough, startDay: plan.startDay, weeks: plan.weeks, weekdays: base.weekdays))
        let b = FutureEngine.project(plan)
        VStack(alignment: .leading, spacing: 18) {
            FuturePath(plan: plan, projection: b, logged: logged(goal), tint: goal.area.category)
            HorizonPicker(plan: plan) { weeks in change(plan) { $0.weeks = weeks } }
            VStack(spacing: 14) {
                MinuteStepper(title: "Each session", minutes: edit(\.minutes, plan))
                if plan.weekdays.isEmpty {
                    ValueStepper(title: "Each week", shown: Phrase.sessions(plan.sessionsPerWeek), value: edit(\.sessionsPerWeek, plan), range: 1...14, step: 1)
                        .accessibilityValue(Phrase.sessions(plan.sessionsPerWeek)).accessibilityIdentifier("sessionsPerWeek")
                }
                ValueStepper(title: "Follow-through", shown: plan.followThrough.formatted(.percent.precision(.fractionLength(0))), value: edit(\.followThrough, plan), range: 0...1, step: 0.05)
                .accessibilityValue(plan.followThrough.formatted(.percent.precision(.fractionLength(0)))).accessibilityIdentifier("followThrough")
                Slider(value: edit(\.followThrough, plan), in: 0...1, step: 0.05) { Text("Follow-through") }.accessibilityHidden(true)
                DatePicker("Starting", selection: Binding(get: { plan.startDay.date(minuteOfDay: 720, in: model.clock.timeZone()) }, set: { date in change(plan) { $0.startDay = LocalDay(date, in: model.clock.timeZone()) } }), displayedComponents: .date)
            }
            if plan != now || other != nil || showsChart {
                ProjectionChart(first: a, second: b, firstName: other?.name ?? String(localized: "Current plan"), secondName: String(localized: "Adjusted plan"), isChanged: plan != now || other != nil).transition(.opacity)
            } else {
                Button("Show as a chart") { withAnimation(Motion.quick) { showsChart = true } }.buttonStyle(TextButtonStyle())
            }
            DisclosureGroup("Certain days only") {
                WeekdayPicker(selection: edit(\.weekdays, plan), weekStart: model.weekStart).padding(.top, 8)
            }
            .tint(Palette.action)
            DisclosureGroup("Show the math", isExpanded: $showsMath) { math(plan, b).padding(.top, 8) }.tint(Palette.action).accessibilityIdentifier("showMath")
            Text("A projection is arithmetic, not a prediction. It’s never added to what you’ve logged.").font(.footnote).foregroundStyle(Palette.secondary)
            LoggedLine(goal: goal)
            if plan != now {
                VStack(spacing: 10) {
                    Button("Make this my plan") { model.applyScenario(plan, goalID: goal.id); draft = nil; compared = nil }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("applyPlan")
                    AdaptiveRow(spacing: 10) {
                        Button("Save for later") { planName = ""; savesPlan = true }.buttonStyle(QuietButtonStyle())
                        Button("Reset") { draft = nil; compared = nil }.buttonStyle(QuietButtonStyle())
                    }
                }
            }
            saved(goal)
        }
    }

    /// How many days ago each logged session of the last four weeks was.
    private func logged(_ goal: Goal) -> [Int] {
        model.workspace.sessions.filter { $0.isMoment && $0.activity.goalID == goal.id && $0.day > model.today - 28 && $0.day <= model.today }.map { model.today - $0.day }
    }

    private func change(_ plan: ScenarioPlan, _ update: (inout ScenarioPlan) -> Void) {
        var next = plan
        update(&next)
        draft = next
    }

    private func edit<Value>(_ key: WritableKeyPath<ScenarioPlan, Value>, _ plan: ScenarioPlan) -> Binding<Value> {
        Binding(get: { plan[keyPath: key] }, set: { value in change(plan) { $0[keyPath: key] = value } })
    }

    private func math(_ plan: ScenarioPlan, _ result: Projection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if plan.weekdays.isEmpty {
                Text("\(Phrase.minutes(plan.minutes)) × \(Phrase.sessions(plan.sessionsPerWeek)) × \(Phrase.weeks(plan.weeks))")
            } else {
                Text("\(Phrase.minutes(plan.minutes)) × \(Phrase.days(result.sessions)) that match")
            }
            Text("= \(Phrase.minutes(result.scheduledMinutes)), or \(Phrase.hours(minutes: Double(result.scheduledMinutes)))").fontWeight(.semibold).accessibilityIdentifier("scheduledMath")
            if plan.followThrough < 1 {
                Text("× \(plan.followThrough.formatted(.percent.precision(.fractionLength(0)))) follow-through = \(Phrase.hours(minutes: result.adjustedMinutes))").fontWeight(.semibold)
            }
        }
        .font(.callout).monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func saved(_ goal: Goal) -> some View {
        let list = model.workspace.scenarios.filter { $0.goalID == goal.id }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Saved plans").font(.headline)
                ForEach(list) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                            Text("\(Phrase.duration(item.plan.minutes * 60)), \(Phrase.sessions(item.plan.weekdays.isEmpty ? item.plan.sessionsPerWeek : item.plan.weekdays.count)) a week").font(.subheadline).foregroundStyle(Palette.secondary)
                        }
                        Spacer()
                        Menu {
                            Button(compared == item.id ? "Stop comparing" : "Compare", systemImage: "arrow.left.arrow.right") { compared = compared == item.id ? nil : item.id }
                            Button("Edit from here", systemImage: "slider.horizontal.3") { draft = item.plan }
                            Button("Delete", systemImage: "trash", role: .destructive) { if compared == item.id { compared = nil }; model.deleteScenario(item.id) }
                        } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect) }
                            .accessibilityLabel("Options for \(item.name)")
                    }
                }
            }
        }
    }
}

private struct ProjectionChart: View {
    var first: Projection
    var second: Projection
    var firstName: String
    var secondName: String
    var isChanged: Bool
    @State private var week: Int?

    /// Four even steps, always ending on the last week.
    private static func ticks(_ weeks: Int) -> [Int] { (0...4).map { weeks * $0 / 4 } }

    var body: some View {
        let shown = week.map { min(max(0, $0), second.points.count - 1) }
        VStack(alignment: .leading, spacing: 10) {
            Chart {
                if isChanged {
                    ForEach(first.points) { LineMark(x: .value("Week", $0.week), y: .value("Hours", $0.minutes / 60), series: .value("Plan", "first")).foregroundStyle(Palette.secondary).lineStyle(.init(lineWidth: 2, lineCap: .round, dash: [2, 5])) }
                }
                ForEach(second.points) { AreaMark(x: .value("Week", $0.week), y: .value("Hours", $0.minutes / 60)).foregroundStyle(Palette.action.opacity(0.1)) }
                ForEach(second.points) { LineMark(x: .value("Week", $0.week), y: .value("Hours", $0.minutes / 60), series: .value("Plan", "second")).foregroundStyle(Palette.action).lineStyle(.init(lineWidth: 2.5, lineCap: .round)) }
                if let shown {
                    RuleMark(x: .value("Week", shown)).foregroundStyle(Palette.hairline)
                    PointMark(x: .value("Week", shown), y: .value("Hours", second.points[shown].minutes / 60)).foregroundStyle(Palette.action).symbolSize(90)
                }
            }
            .chartXScale(domain: 0...max(first.points.count, second.points.count) - 1)
            .chartXAxis { AxisMarks(values: Self.ticks(max(first.points.count, second.points.count) - 1)) { value in AxisValueLabel(anchor: value.index == value.count - 1 ? .topTrailing : .top, collisionResolution: .disabled).foregroundStyle(Palette.secondary) } }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { AxisGridLine().foregroundStyle(Palette.hairline); AxisValueLabel().foregroundStyle(Palette.secondary) } }
            .chartXAxisLabel("Weeks").chartYAxisLabel("Hours")
            .chartXSelection(value: $week)
            .frame(height: 200)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityLabel("Projected hours by week")
            .accessibilityValue("\(secondName): \(Phrase.hours(minutes: second.adjustedMinutes)). \(firstName): \(Phrase.hours(minutes: first.adjustedMinutes)).")
            if let shown {
                Text("After \(Phrase.weeks(shown)): \(Phrase.hours(minutes: second.points[shown].minutes))").font(.subheadline)
            }
            if isChanged {
                AdaptiveRow(spacing: 18) {
                    key(secondName, dashed: false)
                    key("\(firstName), \(Phrase.hours(minutes: first.adjustedMinutes))", dashed: true)
                }
                .font(.subheadline).foregroundStyle(Palette.secondary)
            }
        }
    }

    private func key(_ name: String, dashed: Bool) -> some View {
        HStack(spacing: 6) {
            Path { $0.move(to: CGPoint(x: 0, y: 5)); $0.addLine(to: CGPoint(x: 20, y: 5)) }
                .stroke(dashed ? Palette.secondary : Palette.action, style: .init(lineWidth: 2.5, lineCap: .round, dash: dashed ? [2, 5] : [])).frame(width: 20, height: 10)
            Text(name)
        }
    }
}

/// Real minutes, kept visibly apart from the projection above.
private struct LoggedLine: View {
    @Environment(AppModel.self) private var model
    var goal: Goal
    var body: some View {
        let seconds = model.workspace.sessions.filter { $0.isMoment && $0.activity.goalID == goal.id }.reduce(0) { $0 + $1.credit }
        Label { Text("Logged so far: \(Phrase.duration(seconds))") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.action) }
            .font(.headline).accessibilityIdentifier("loggedSoFar")
    }
}

private struct SkillPath: View {
    @Environment(AppModel.self) private var model
    var goal: Goal
    @State private var opened: MilestoneProgress?
    @State private var edits = false

    var body: some View {
        let steps = SkillEngine.progress(model.workspace, goalID: goal.id)
        VStack(alignment: .leading, spacing: 12) {
            HStack { SectionTitle(title: "Skill path"); Button("Edit") { edits = true }.buttonStyle(TextButtonStyle()).accessibilityIdentifier("editPath") }
            if steps.isEmpty {
                EmptyNote(title: "No steps yet", message: "Add a few milestones you’d be glad to reach.") {
                    Button("Use a starting path") { model.saveMilestones(SkillEngine.starterPath(for: goal, now: model.clock.now), goalID: goal.id) }.buttonStyle(QuietButtonStyle()).padding(.top, 6)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    Button { opened = step } label: {
                        HStack(alignment: .top, spacing: 14) {
                            VStack(spacing: 0) {
                                Image(systemName: step.isMet ? "star.fill" : "star").font(.title3).foregroundStyle(step.isMet ? Palette.gold : Palette.secondary).accessibilityLabel(step.isMet ? "Reached" : "Not reached yet")
                                if index < steps.count - 1 { Rectangle().fill(step.isMet ? Palette.gold : Palette.hairline).frame(width: 1.5).frame(minHeight: 34) }
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(step.milestone.title).multilineTextAlignment(.leading)
                                    if model.workspace.profile.chosenMilestoneID == step.id { Image(systemName: "flag.fill").imageScale(.small).foregroundStyle(Palette.action).accessibilityLabel("Chosen milestone") }
                                }
                                Text(step.summary).font(.subheadline).foregroundStyle(Palette.secondary)
                            }
                            .padding(.bottom, 14)
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityElement(children: .combine)
                }
            }
        }
        .sheet(item: $opened) { MilestoneSheet(milestoneID: $0.id, goal: goal) }
        .sheet(isPresented: $edits) { PathEditor(goal: goal) }
    }
}

extension MilestoneProgress {
    var summary: String {
        switch milestone.rule {
        case .personal: isMet ? String(localized: "You marked this as reached") : String(localized: "You decide when")
        case .sessions: String(localized: "\(min(current, target)) of \(Phrase.sessions(target))")
        case .minutes: String(localized: "\(min(current, target)) of \(Phrase.minutes(target))")
        case .memories: String(localized: "\(min(current, target)) of \(target) saved memories")
        }
    }
}

private struct MilestoneSheet: View {
    @Environment(AppModel.self) private var model
    var milestoneID: UUID
    var goal: Goal

    var body: some View {
        NavigationStack {
            JournalList {
                if let step = SkillEngine.progress(model.workspace, goalID: goal.id).first(where: { $0.id == milestoneID }) {
                    Section {
                        Text(step.summary)
                        if step.milestone.rule == .personal {
                            Button(step.isMet ? "Mark as not reached" : "Mark as reached") { model.toggleMilestone(milestoneID) }
                        }
                        let chosen = model.workspace.profile.chosenMilestoneID == milestoneID
                        Button(chosen ? "Stop following this one" : "Make this my chosen milestone") { model.updateProfile { $0.chosenMilestoneID = chosen ? nil : milestoneID } }
                    }
                    if case .sessions(_, let ids) = step.milestone.rule {
                        Section("What counts") {
                            if ids.isEmpty { Text("Any finished activity logged to “\(goal.title)”.") }
                            ForEach(ids, id: \.self) { id in
                                if let item = model.activity(id) {
                                    Button { model.sheet = nil; model.begin(model.snapshot(item, minutes: item.suggestedMinutes, goal: goal), minutes: item.suggestedMinutes) } label: { Label("Start “\(item.title)”", systemImage: "play") }
                                }
                            }
                        }
                    }
                    if !step.evidence.isEmpty {
                        Section("Counted so far") {
                            ForEach(step.evidence, id: \.self) { id in
                                if let session = model.workspace.sessions[id: id] { LabeledContent(session.activity.title, value: Phrase.shortDate(session.day)) }
                                else if let memory = model.workspace.memories[id: id] { LabeledContent(memory.title, value: Phrase.shortDate(memory.day)) }
                            }
                        }
                    }
                    Section { Text("Progress comes from your records. If you edit or delete one, this updates to match.").font(.footnote).foregroundStyle(Palette.secondary) }
                }
            }
            .journalList().navigationTitle(model.workspace.milestones[id: milestoneID]?.title ?? "").navigationBarTitleDisplayMode(.inline).toolbar { CloseButton() }
        }
        .foregroundStyle(Palette.ink).presentationDetents([.medium, .large])
    }
}

private struct PathEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var goal: Goal
    @State private var steps: [Milestone] = []

    private enum Kind: Hashable { case personal, sessions, minutes, memories }

    var body: some View {
        NavigationStack {
            JournalList {
                ForEach($steps) { $step in
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Milestone", text: $step.title, axis: .vertical).roomyPrompt().font(.headline)
                        Picker("Counts", selection: kind($step)) {
                            Text("I decide").tag(Kind.personal)
                            Text("Sessions").tag(Kind.sessions)
                            Text("Minutes").tag(Kind.minutes)
                            Text("Saved memories").tag(Kind.memories)
                        }
                        switch step.rule {
                        case .sessions(let count, let ids): Stepper(Phrase.sessions(count), value: Binding(get: { count }, set: { step.rule = .sessions(count: $0, activityIDs: ids) }), in: 1...200)
                        case .minutes(let count): Stepper(Phrase.minutes(count), value: Binding(get: { count }, set: { step.rule = .minutes($0) }), in: 10...6000, step: 10)
                        case .memories(let count): Stepper(Phrase.times(count), value: Binding(get: { count }, set: { step.rule = .memories($0) }), in: 1...100)
                        case .personal: EmptyView()
                        }
                    }
                }
                .onDelete { steps.remove(atOffsets: $0) }
                .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
                Button("Add milestone", systemImage: "plus") {
                    steps.append(Milestone(createdAt: model.clock.now, modifiedAt: model.clock.now, goalID: goal.id, title: "", order: steps.count, rule: .personal))
                }
            }
            .journalList().navigationTitle("Edit path").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { model.saveMilestones(steps.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }, goalID: goal.id); dismiss() }
                }
                ToolbarItem(placement: .bottomBar) { EditButton() }
            }
        }
        .foregroundStyle(Palette.ink)
        .onAppear { steps = model.workspace.milestones.filter { $0.goalID == goal.id }.sorted { $0.order < $1.order } }
    }

    private func kind(_ step: Binding<Milestone>) -> Binding<Kind> {
        Binding(get: {
            switch step.wrappedValue.rule {
            case .personal: .personal
            case .sessions: .sessions
            case .minutes: .minutes
            case .memories: .memories
            }
        }, set: { kind in
            step.wrappedValue.rule = switch kind {
            case .personal: .personal
            case .sessions: .sessions(count: 3, activityIDs: [])
            case .minutes: .minutes(60)
            case .memories: .memories(3)
            }
        })
    }
}

private struct Achievements: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed: AchievementKind?

    var body: some View {
        let earned = SkillEngine.achievements(model.workspace)
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Firsts")
            VStack(spacing: 0) {
                ForEach(AchievementKind.allCases) { kind in
                    let has = earned[kind] ?? false
                    HStack(spacing: 14) {
                        Image(systemName: has ? kind.symbol : "circle.dashed").foregroundStyle(has ? Palette.action : Palette.secondary).frame(width: 28).accessibilityHidden(true)
                        Text(kind.title).foregroundStyle(has ? Palette.ink : Palette.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        if has {
                            Button(model.workspace.profile.seenAchievements.contains(kind) ? "Replay" : "Reveal") {
                                model.updateProfile { $0.seenAchievements.insert(kind) }
                                revealed = kind
                            }
                            .buttonStyle(TextButtonStyle()).accessibilityLabel("Reveal \(kind.title)")
                        } else { Text("Not yet").font(.subheadline).foregroundStyle(Palette.secondary) }
                    }
                    .frame(minHeight: 50)
                    if kind != AchievementKind.allCases.last { Divider() }
                }
            }
        }
        .sheet(item: $revealed) { RevealSheet(kind: $0) }
    }
}

private struct RevealSheet: View {
    @Environment(\.dismiss) private var dismiss
    var kind: AchievementKind
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = 0.0
    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                SkyStill(phase: .twilight, waterline: 0.28)
                SpreadStars(spread: ConstellationEngine.spread(model.workspace, over: DayRange(model.today - 27, model.today)), depth: 0.74, drawn: drawn)
            }
            .frame(height: 260).clipped()
            VStack(spacing: 8) {
                Image(systemName: kind.symbol).font(.title).foregroundStyle(Palette.action).accessibilityHidden(true)
                Text(kind.title).font(.title2.bold()).multilineTextAlignment(.center)
                Text("This one stays yours. Nothing expires.").foregroundStyle(Palette.secondary)
            }
            Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle()).padding(.horizontal, Metrics.margin)
        }
        .padding(.bottom, 24).foregroundStyle(Palette.ink).frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.canvas.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .task {
            guard !reduceMotion else { drawn = 1; return }
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.easeOut(duration: 1.5)) { drawn = 1 }
        }
        .sensoryFeedback(Touch.complete, trigger: drawn > 0)
    }
}
