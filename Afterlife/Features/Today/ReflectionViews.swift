import SwiftUI

/// A short, self-reported note about phone time. Never presented as a measurement.
struct ReflectionEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: UUID?
    @State private var minutes = 15
    @State private var day = Date()
    @State private var hasTime = false
    @State private var time = Date()
    @State private var category = UsageCategory.social
    @State private var purpose = UsagePurpose.unsure
    @State private var linked: UUID?
    @State private var note = ""
    @State private var confirmsDelete = false
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            JournalForm {
                Section {
                    MinuteStepper(title: "About how long", minutes: $minutes, range: 1...720)
                    DatePicker("Day", selection: $day, in: ...model.clock.now, displayedComponents: .date)
                    Toggle("Add an approximate time", isOn: $hasTime.animation())
                    if hasTime { DatePicker("Around", selection: $time, displayedComponents: .hourAndMinute) }
                } header: { Text("Self-reported") } footer: { Text("Your own estimate, kept separate from activity minutes.") }
                Section("What was it for?") {
                    FlowLayout {
                        ForEach(UsagePurpose.allCases) { option in ChoiceChip(title: option.title, isSelected: purpose == option) { purpose = option } }
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    Picker("Kind of app", selection: $category) { ForEach(UsageCategory.allCases) { Text($0.title).tag($0) } }
                    let sessions = model.workspace.confirmedSessions.filter { $0.day == LocalDay(day, in: model.clock.timeZone()) }
                    if !sessions.isEmpty {
                        Picker("Same time as", selection: $linked) {
                            Text("Nothing").tag(UUID?.none)
                            ForEach(sessions) { Text($0.activity.title).tag(UUID?.some($0.id)) }
                        }
                    }
                    TextField("Note", text: $note, prompt: Text("Note (optional)"), axis: .vertical).lineLimit(1...4)
                }
                if id != nil { Button("Delete reflection", role: .destructive) { confirmsDelete = true }.destructive() }
            }
            .journalList().navigationTitle("Phone time").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.accessibilityIdentifier("saveReflection") }
            }
            .confirmationDialog("Delete this reflection?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete reflection", role: .destructive) { if let id { model.deleteReflection(id) }; dismiss() }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        day = model.clock.now
        time = model.clock.now
        guard let entry = model.workspace.reflections[id: id] else { return }
        let zone = model.clock.timeZone()
        minutes = max(1, entry.seconds / 60)
        day = entry.day.date(minuteOfDay: 720, in: zone)
        if let minute = entry.minuteOfDay { hasTime = true; time = entry.day.date(minuteOfDay: minute, in: zone) }
        category = entry.category
        purpose = entry.purpose
        linked = entry.linkedSessionID
        note = entry.note
    }

    private func save() {
        let date = LocalDay(day, in: model.clock.timeZone())
        var entry = model.workspace.reflections[id: id] ?? UsageReflection(day: date, seconds: 0, category: category, purpose: purpose, now: model.clock.now)
        entry.day = date
        entry.minuteOfDay = hasTime ? model.minuteOfDay(time) : nil
        entry.seconds = minutes * 60
        entry.category = category
        entry.purpose = purpose
        entry.linkedSessionID = linked
        entry.note = note
        model.saveReflection(entry)
        dismiss()
    }
}

/// Something that already happened, away from the timer.
struct LogActivitySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var minutes = 15
    @State private var area = Area.custom
    @State private var goalID: UUID?
    @State private var activityID: String?
    @State private var day = Date()
    @State private var hasTime = false
    @State private var time = Date()
    @State private var outcome = Outcome.done
    @State private var rating: WorthRating?
    @State private var note = ""

    var body: some View {
        NavigationStack {
            JournalForm {
                ActivityChoice(title: $title, minutes: $minutes, area: $area, goalID: $goalID, activityID: $activityID)
                Section("When") {
                    DatePicker("Day", selection: $day, in: ...model.clock.now, displayedComponents: .date)
                    Toggle("Add an approximate time", isOn: $hasTime.animation())
                    if hasTime { DatePicker("Around", selection: $time, displayedComponents: .hourAndMinute) }
                }
                Section("How it went") {
                    Picker("Outcome", selection: $outcome) { Text(Outcome.done.title).tag(Outcome.done); Text(Outcome.partly.title).tag(Outcome.partly) }
                    WorthPicker(rating: $rating)
                    TextField("Note", text: $note, prompt: Text("Note (optional)"), axis: .vertical).lineLimit(1...4)
                }
            }
            .journalList().navigationTitle("Log an activity").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.logManually(model.makeSnapshot(title: title, minutes: minutes, area: area, goalID: goalID, activityID: activityID),
                                          day: LocalDay(day, in: model.clock.timeZone()), minuteOfDay: hasTime ? model.minuteOfDay(time) : nil,
                                          seconds: minutes * 60, outcome: outcome, rating: rating, note: note)
                        dismiss()
                    }
                    .unavailable(title.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("saveLog")
                }
            }
        }
        .onAppear { day = model.clock.now; time = model.clock.now }
    }
}

struct WorthPicker: View {
    @Binding var rating: WorthRating?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Worth your time?").font(.headline)
            AdaptiveRow(spacing: 8) {
                ForEach(WorthRating.allCases) { option in
                    ChoiceChip(title: option.title, isSelected: rating == option, fills: true) { rating = rating == option ? nil : option }
                        .accessibilityIdentifier("worth.\(option.rawValue)")
                }
            }
        }
    }
}
