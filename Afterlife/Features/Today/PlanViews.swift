import SwiftUI

struct PlanSection: View {
    @Environment(AppModel.self) private var model
    @State private var showsAll = false

    var body: some View {
        let items = model.workspace.plan(on: model.today)
        let open = items.filter { $0.status == .planned }
        let closed = items.filter { $0.status != .planned }
        let shown = showsAll ? open + closed : Array((open + closed).prefix(3))
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: "Today")
                if open.count > 1 { Button("Reorder") { model.sheet = .editPlan }.buttonStyle(TextButtonStyle()) }
                Button("Add to plan", systemImage: "plus") { model.sheet = .planItem(nil) }.labelStyle(.iconOnly).buttonStyle(TextButtonStyle()).accessibilityIdentifier("addPlan")
            }
            // What's already in the sky today, beside what's still planned.
            let finished = model.workspace.moments(in: DayRange(model.today, model.today)).filter { moment in !items.contains { $0.id == moment.planItemID } }
            if !finished.isEmpty {
                VStack(spacing: 0) {
                    ForEach(finished) { moment in
                        Button { model.sheet = .editSession(moment.id) } label: {
                            HStack(spacing: 14) {
                                StarMark(category: moment.activity.area.category, size: 14).frame(width: 20)
                                Text(moment.activity.title).frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                                Text(Phrase.duration(moment.credit)).font(.time(.subheadline)).foregroundStyle(Palette.secondary)
                            }
                            .padding(.horizontal, 12).frame(minHeight: 48).contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Edits this entry")
                    }
                }
                .surface(padding: 6)
            }
            if items.isEmpty {
                if finished.isEmpty { Text("Nothing planned, and that’s fine. Add something if it helps.").foregroundStyle(Palette.secondary) }
            } else {
                VStack(spacing: 0) {
                    ForEach(shown) { item in
                        PlanRow(item: item)
                        if item.id != shown.last?.id { Divider().padding(.leading, 52) }
                    }
                }
                .surface(padding: 6)
                if items.count > 3 {
                    Button { withAnimation(Motion.settle) { showsAll.toggle() } } label: { Text(showsAll ? "Show less" : "Show all \(items.count)") }.buttonStyle(TextButtonStyle())
                }
            }
        }
    }
}

private struct PlanRow: View {
    @Environment(AppModel.self) private var model
    var item: PlanItem

    var body: some View {
        HStack(spacing: 4) {
            Button { model.completePlan(item) } label: {
                Image(systemName: item.status == .done ? "checkmark.circle.fill" : item.status == .skipped ? "arrow.uturn.right.circle" : "circle")
                    .font(.title2).foregroundStyle(item.status == .planned ? Palette.secondary : Palette.action).frame(width: 48, height: 56).contentShape(.rect)
            }
            .buttonStyle(.plain).disabled(item.status != .planned)
            .accessibilityLabel(item.status == .done ? "Done" : item.status == .skipped ? "Skipped" : "Mark \(item.activity.title) as done")
            VStack(alignment: .leading, spacing: 2) {
                Text(item.activity.title).strikethrough(item.status == .skipped)
                HStack(spacing: 10) {
                    if let minute = item.minuteOfDay { Label(Phrase.time(minuteOfDay: minute), systemImage: "clock").labelStyle(.titleAndIcon) }
                    Text(Phrase.duration(item.activity.minutes * 60))
                    if item.seriesID != nil { Image(systemName: "repeat").accessibilityLabel("Repeats") }
                }
                .font(.subheadline).foregroundStyle(Palette.secondary)
            }
            .padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
            if item.status == .planned {
                Button("Start") { model.start(item) }.buttonStyle(TextButtonStyle()).accessibilityLabel("Start \(item.activity.title)")
            }
            Menu { actions } label: { Image(systemName: "ellipsis").foregroundStyle(Palette.secondary).frame(width: 44, height: 56).contentShape(.rect) }
                .accessibilityLabel("Options for \(item.activity.title)")
        }
        .padding(.horizontal, 4)
        .contextMenu { actions }
    }

    @ViewBuilder private var actions: some View {
        if item.status == .planned {
            Button("Edit", systemImage: "pencil") { model.sheet = .planItem(item.id) }
            Button("Move to tomorrow", systemImage: "arrow.right") { model.movePlan(item, to: model.today + 1) }
            Button("Skip", systemImage: "arrow.uturn.right") { model.skipPlan(item) }
        } else {
            Button("Put back in plan", systemImage: "arrow.uturn.left") { model.updatePlan(item.id) { $0.status = .planned } }
        }
        if let series = item.seriesID { Button("Stop repeating", systemImage: "repeat") { model.endSeries(series) } }
        Button("Remove", systemImage: "trash", role: .destructive) { model.removePlan(item) }
    }
}

struct PlanOrderSheet: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let items = model.workspace.plan(on: model.today).filter { $0.status == .planned }
        NavigationStack {
            JournalList {
                ForEach(items) { item in
                    Text(item.activity.title)
                        .accessibilityAction(named: "Move up") { shift(item, -1, items) }
                        .accessibilityAction(named: "Move down") { shift(item, 1, items) }
                }
                .onMove { source, target in
                    var ids = items.map(\.id)
                    ids.move(fromOffsets: source, toOffset: target)
                    model.reorderPlan(on: model.today, ids)
                }
                .onDelete { offsets in for index in offsets { model.removePlan(items[index]) } }
            }
            .journalList().environment(\.editMode, .constant(.active)).navigationTitle("Today’s plan").navigationBarTitleDisplayMode(.inline).toolbar { CloseButton() }
        }
        .presentationDetents([.medium, .large])
    }

    private func shift(_ item: PlanItem, _ offset: Int, _ items: [PlanItem]) {
        var ids = items.map(\.id)
        guard let index = ids.firstIndex(of: item.id), ids.indices.contains(index + offset) else { return }
        ids.swapAt(index, index + offset)
        model.reorderPlan(on: model.today, ids)
    }
}

/// Picks an existing activity or a title of the person's own.
struct ActivityChoice: View {
    @Environment(AppModel.self) private var model
    @Binding var title: String
    @Binding var minutes: Int
    @Binding var area: Area
    @Binding var goalID: UUID?
    @Binding var activityID: String?

    var body: some View {
        Section("What") {
            TextField("Activity", text: $title, prompt: Text("What would you like to do?"), axis: .vertical).roomyPrompt().accessibilityIdentifier("activityTitle")
                .onChange(of: title) { if let id = activityID, model.activity(id)?.title != title { activityID = nil } }
            Menu {
                ForEach(Area.allCases) { group in
                    let list = Catalog.resolved(with: model.workspace.activities).filter { $0.area == group && !$0.isHidden }
                    if !list.isEmpty {
                        Menu(group.title) { ForEach(list) { item in Button(item.title) { pick(item) } } }
                    }
                }
            } label: { Label("Choose from activities", systemImage: "list.bullet") }
            MinuteStepper(title: "Time", minutes: $minutes)
        }
        Section {
            Picker("Goal", selection: $goalID) {
                Text("None").tag(UUID?.none)
                ForEach(model.workspace.activeGoals) { Text($0.title).tag(UUID?.some($0.id)) }
            }
            .onChange(of: goalID) { if let goal = model.workspace.goals[id: goalID] { area = goal.area } }
            Picker("Area", selection: $area) { ForEach(Area.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
        }
    }

    private func pick(_ item: ActivityItem) {
        activityID = item.id
        title = item.title
        minutes = item.suggestedMinutes
        area = item.area
        goalID = Recommender.goalMatch(item, goals: model.workspace.activeGoals).goal?.id
    }
}

extension AppModel {
    func activity(_ id: String?) -> ActivityItem? {
        guard let id else { return nil }
        return workspace.activities[key: id] ?? Catalog.byID[id]
    }

    func makeSnapshot(title: String, minutes: Int, area: Area, goalID: UUID?, activityID: String?) -> ActivitySnapshot {
        let source = activity(activityID)
        return ActivitySnapshot(activityID: activityID, title: title.trimmingCharacters(in: .whitespacesAndNewlines), minutes: minutes, area: area,
                                goalID: goalID, steps: source?.steps ?? [], doneWhen: source?.doneWhen ?? "")
    }
}

struct PlanItemEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: UUID?
    @State private var title = ""
    @State private var minutes = 15
    @State private var area = Area.custom
    @State private var goalID: UUID?
    @State private var activityID: String?
    @State private var day = Date()
    @State private var hasTime = false
    @State private var time = Date()
    @State private var reminder = false
    @State private var repeats: Set<Weekday> = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            JournalForm {
                ActivityChoice(title: $title, minutes: $minutes, area: $area, goalID: $goalID, activityID: $activityID)
                Section("When") {
                    DatePicker("Day", selection: $day, in: model.today.start(in: model.clock.timeZone())..., displayedComponents: .date)
                    Toggle("At a set time", isOn: $hasTime.animation())
                    if hasTime {
                        DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                        Toggle("Remind me", isOn: Binding(get: { reminder }, set: { on in
                            guard on else { reminder = false; return }
                            Task { reminder = await model.allowReminders(); if !reminder { model.problem = .remindersOff } }
                        }))
                    }
                }
                if id == nil {
                    Section { WeekdayPicker(selection: $repeats, weekStart: model.weekStart) } header: { Text("Repeat on") } footer: { Text("Leave empty for a one-time plan.") }
                }
            }
            .journalList().navigationTitle(id == nil ? "Add to plan" : "Edit plan").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.unavailable(title.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("savePlan")
                }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let zone = model.clock.timeZone()
        day = model.clock.now
        time = model.today.date(minuteOfDay: 16 * 60, in: zone)
        goalID = nil
        guard let item = model.workspace.plan[id: id] else { minutes = model.choices.minutes; return }
        title = item.activity.title
        minutes = item.activity.minutes
        area = item.activity.area
        goalID = item.activity.goalID
        activityID = item.activity.activityID
        day = item.day.date(minuteOfDay: 720, in: zone)
        reminder = item.reminder
        if let minute = item.minuteOfDay { hasTime = true; time = item.day.date(minuteOfDay: minute, in: zone) }
    }

    private func save() {
        let snapshot = model.makeSnapshot(title: title, minutes: minutes, area: area, goalID: goalID, activityID: activityID)
        let target = LocalDay(day, in: model.clock.timeZone())
        let minute = hasTime ? model.minuteOfDay(time) : nil
        if let id {
            model.updatePlan(id) { $0.activity = snapshot; $0.day = target; $0.minuteOfDay = minute; $0.reminder = reminder && hasTime }
        } else {
            model.addPlan(snapshot, day: target, minuteOfDay: minute, reminder: reminder && hasTime, repeats: repeats)
        }
        dismiss()
    }
}

extension AppModel.Problem {
    static var remindersOff: AppModel.Problem {
        .init(title: String(localized: "Reminders are off for Afterlife"), message: String(localized: "You can allow them in the Settings app under Notifications. Everything else works without them."))
    }
}

extension AppModel {
    func minuteOfDay(_ date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = clock.timeZone()
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
