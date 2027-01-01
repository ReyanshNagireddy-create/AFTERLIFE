import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var name = ""

    var body: some View {
        let profile = model.workspace.profile
        NavigationStack {
            JournalForm {
                if model.damagedRecords > 0 {
                    Section { Label("\(Phrase.records(model.damagedRecords)) couldn’t be read. Nothing was removed from storage. Export a backup before changing anything.", systemImage: "exclamationmark.triangle") }
                }
                Section {
                    TextField("First name (optional)", text: $name).textContentType(.givenName).onSubmit(saveName)
                    NavigationLink("Goals") { GoalsList() }.accessibilityIdentifier("goals")
                    NavigationLink("Activities") { ActivitiesView() }.accessibilityIdentifier("activities")
                }
                Section {
                    Toggle("Personalize suggestions", isOn: bind(\.personalize) { model.refreshSuggestion() })
                    NavigationLink("What it has learned") { LearningView() }
                } footer: { Text("Uses your own “worth your time” answers, on this phone only.") }
                Section {
                    NavigationLink("Plans and reminders") { AttentionSettingsView() }.accessibilityIdentifier("attention")
                    NavigationLink("What AFTERLIFE learned") { MirrorView() }.accessibilityIdentifier("mirror")
                    NavigationLink("What my phone knows") { SourcesView() }.accessibilityIdentifier("sources")
                } header: { Text("Time on your phone") }
                Section {
                    NavigationLink("Reminders") { RemindersView() }.accessibilityIdentifier("reminders")
                    if model.services.widget.isAvailable {
                        Toggle("Show my next plan in the widget", isOn: bind(\.widgetShowsPlan)).accessibilityIdentifier("widgetShowsPlan")
                    }
                    if model.screenTime.status == .approved { Button("Disconnect Screen Time") { model.screenTime.disconnect(); model.say(String(localized: "Disconnected. Your app choices were cleared.")) } }
                } footer: {
                    if model.services.widget.isAvailable { Text("The widget stays generic unless you turn this on. It never shows notes, photos or experiments.") }
                }
                Section {
                    Picker("Appearance", selection: bind(\.appearance)) { ForEach(Appearance.allCases) { Text($0.title).tag($0) } }
                    Picker("Week starts on", selection: bind(\.weekStart)) { ForEach([Weekday.sunday, .monday, .saturday]) { Text($0.name).tag($0) } }
                    Picker("Usual time", selection: bind(\.defaultMinutes)) { ForEach([5, 10, 15, 30, 45], id: \.self) { Text(Phrase.duration($0 * 60)).tag($0) } }
                } footer: { Text("Text size, motion and contrast follow your phone’s Accessibility settings.") }
                Section { NavigationLink("Your data") { DataView() }.accessibilityIdentifier("yourData") } footer: { Text("Everything stays on this phone. There’s no account and no server.") }
                #if DEBUG
                Section("Developer") { NavigationLink("Skies") { SkyPreview() }.accessibilityIdentifier("skies") }
                #endif
                if model.isSample { Section { Button("Exit sample") { Task { await model.exitSample() } } } }
                else { Section { Button("Explore a sample week") { Task { await model.enterSample() } }.accessibilityIdentifier("settingsSample") } }
            }
            .journalList().navigationTitle("Settings").navigationBarTitleDisplayMode(.inline).toolbar { CloseButton() }
        }
        .onAppear { name = profile.displayName }.onDisappear(perform: saveName)
    }

    private func saveName() { if name != model.workspace.profile.displayName { model.updateProfile { $0.displayName = String(name.prefix(40)) } } }

    private func bind<Value>(_ key: WritableKeyPath<Profile, Value>, then: (() -> Void)? = nil) -> Binding<Value> {
        Binding(get: { model.workspace.profile[keyPath: key] }, set: { value in model.updateProfile { $0[keyPath: key] = value }; then?() })
    }
}

private struct LearningView: View {
    @Environment(AppModel.self) private var model
    @State private var confirms = false
    var body: some View {
        let profile = model.workspace.profile
        let evidence = Recommender.evidence(from: model.workspace.sessions, cutoff: profile.learningCutoff, now: model.clock.now)
        JournalList {
            if evidence.byActivity.isEmpty { EmptyNote(title: "Nothing yet", message: "When you answer “Worth your time?” with yes or no, it shows up here.") }
            Section {
                ForEach(evidence.byActivity.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }, id: \.key) { id, item in
                    LabeledContent(model.activity(id)?.title ?? String(localized: "Deleted activity")) { Text("\(item.yes) of \(item.count)").font(.time(.body)) }
                        .accessibilityValue("Worth it \(item.yes) of \(item.count) times")
                }
            } footer: { if !evidence.byActivity.isEmpty { Text("Times you marked each one worth it. Answers fade: one from 28 days ago counts half as much as one from today.") } }
            Section {
                Button("Forget learned preferences", role: .destructive) { confirms = true }.destructive().accessibilityIdentifier("forget")
            } footer: {
                if let cutoff = profile.learningCutoff { Text("Answers before \(cutoff.formatted(date: .abbreviated, time: .shortened)) no longer affect suggestions.") }
            }
        }
        .journalList().navigationTitle("What it has learned").navigationBarTitleDisplayMode(.inline)
        .alert("Forget learned preferences?", isPresented: $confirms) {
            Button("Forget", role: .destructive) { model.forgetPreferences() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Suggestions start fresh. Your activities, memories and charts stay exactly as they are.") }
    }
}

struct GoalsList: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Goal?
    @State private var adds = false
    var body: some View {
        let archived = model.workspace.goals.filter { !$0.isActive }
        JournalList {
            Section {
                ForEach(model.workspace.activeGoals) { row($0) }
                Button("Add a goal", systemImage: "plus") { adds = true }.accessibilityIdentifier("addGoal")
            }
            if !archived.isEmpty { Section("Archived") { ForEach(archived) { row($0) } } }
        }
        .journalList().navigationTitle("Goals").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { GoalEditor(id: $0.id).foregroundStyle(Palette.ink) }
        .sheet(isPresented: $adds) { GoalEditor(id: nil).foregroundStyle(Palette.ink) }
    }
    private func row(_ goal: Goal) -> some View {
        Button { editing = goal } label: {
            AdaptiveRow {
                Label { Text(goal.title) } icon: { Image(systemName: goal.area.symbol).foregroundStyle(Palette.area(goal.area)) }
                Spacer(minLength: 0)
                Text(goal.priority.title).foregroundStyle(Palette.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct GoalEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: UUID?
    @State private var goal = Goal(title: "", area: .create, now: Date(timeIntervalSinceReferenceDate: 0))
    @State private var loaded = false
    @State private var confirmsDelete = false

    var body: some View {
        NavigationStack {
            JournalForm {
                Section {
                    TextField("Goal", text: $goal.title, prompt: Text("Take better photos"), axis: .vertical).roomyPrompt().accessibilityIdentifier("goalName")
                    TextField("A small first action", text: $goal.firstAction, prompt: Text("Photograph a reflection"), axis: .vertical).roomyPrompt()
                }
                Section {
                    Picker("Area", selection: $goal.area) { ForEach(Area.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
                    Picker("Priority", selection: $goal.priority) { ForEach(GoalPriority.allCases) { Text($0.title).tag($0) } }
                }
                Section("A plan you can change anytime") {
                    MinuteStepper(title: "Each session", minutes: $goal.minutes)
                    Stepper(value: $goal.sessionsPerWeek, in: 1...14) { LabeledContent("Each week") { Text(Phrase.sessions(goal.sessionsPerWeek)) } }
                    WeekdayPicker(selection: $goal.preferredDays, weekStart: model.weekStart)
                }
                if let id {
                    Section {
                        Button(goal.isActive ? "Archive goal" : "Restore goal") { model.archiveGoal(id, goal.isActive); dismiss() }
                        Button("Delete goal", role: .destructive) { confirmsDelete = true }.destructive().accessibilityIdentifier("deleteGoal")
                    } footer: { Text("Archiving keeps all of its history.") }
                }
            }
            .journalList().navigationTitle(id == nil ? "New goal" : "Edit goal").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { model.saveGoal(goal, addStarterPath: true); dismiss() }.unavailable(goal.title.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("saveGoal")
                }
            }
            .alert("Delete “\(goal.title)”?", isPresented: $confirmsDelete) {
                let scope = model.scope(ofGoal: goal.id)
                Button("Delete goal, keep history", role: .destructive) { model.deleteGoal(goal.id, includingHistory: false); dismiss() }
                if scope.sessions > 0 { Button("Delete goal and history", role: .destructive) { model.deleteGoal(goal.id, includingHistory: true); dismiss() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                let scope = model.scope(ofGoal: goal.id)
                Text("This removes \(scope.planned) planned items, \(scope.milestones) milestones and \(scope.scenarios) saved plans. You can keep or delete its \(scope.sessions) logged activities. Its \(scope.memories) memories stay either way.")
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let existing = model.workspace.goals[id: id] { goal = existing } else { goal.createdAt = model.clock.now; goal.modifiedAt = model.clock.now; goal.minutes = model.workspace.profile.defaultMinutes }
        }
    }
}

struct ActivitiesView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: ActivityItem?
    @State private var search = ""

    var body: some View {
        let all = Catalog.resolved(with: model.workspace.activities).filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
        JournalList {
            Section { Button("Add your own", systemImage: "plus") { editing = blank }.accessibilityIdentifier("addActivity") }
            ForEach(Area.allCases) { area in
                let list = all.filter { $0.area == area && !$0.isHidden }
                if !list.isEmpty { Section(area.title) { ForEach(list) { row($0) } } }
            }
            let hidden = all.filter(\.isHidden)
            if !hidden.isEmpty {
                Section("Hidden") {
                    ForEach(hidden) { item in
                        AdaptiveRow { Text(item.title).foregroundStyle(Palette.secondary); Spacer(minLength: 0); Button("Show again") { model.setHidden(item, false); model.refreshSuggestion() }.buttonStyle(TextButtonStyle()) }
                    }
                }
            }
        }
        .journalList().searchable(text: $search, prompt: "Find an activity").navigationTitle("Activities").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { ActivityEditor(activity: $0).foregroundStyle(Palette.ink) }
    }

    private var blank: ActivityItem {
        ActivityItem(id: UUID().uuidString, title: "", minMinutes: 5, suggestedMinutes: 10, area: model.workspace.activeGoals.first?.area ?? .custom, energy: .low)
    }

    private func row(_ item: ActivityItem) -> some View {
        Button { editing = item } label: {
            AdaptiveRow { VStack(alignment: .leading, spacing: 2) { Text(item.title); if item.isCustom { Text("Yours").font(.footnote).foregroundStyle(Palette.secondary) } }; Spacer(minLength: 0); Text(Phrase.duration(item.suggestedMinutes * 60)).font(.time(.subheadline)).foregroundStyle(Palette.secondary) }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .swipeActions { Button("Hide", systemImage: "eye.slash") { model.setHidden(item, true, undo: String(localized: "Hidden.")); model.refreshSuggestion() } }
        .accessibilityAction(named: "Hide") { model.setHidden(item, true, undo: String(localized: "Hidden.")); model.refreshSuggestion() }
    }
}

private struct ActivityEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var activity: ActivityItem
    @State private var steps = ""

    var body: some View {
        NavigationStack {
            JournalForm {
                Section {
                    TextField("Activity", text: $activity.title, prompt: Text("Practice two songs"), axis: .vertical).roomyPrompt().accessibilityIdentifier("activityName")
                    TextField("It’s done when…", text: $activity.doneWhen, prompt: Text("It’s done when… (optional)"), axis: .vertical).roomyPrompt()
                    TextField("Steps", text: $steps, prompt: Text("Steps, one per line (optional)"), axis: .vertical).lineLimit(1...6)
                }
                Section {
                    MinuteStepper(title: "Usually takes", minutes: $activity.suggestedMinutes)
                    MinuteStepper(title: "At least", minutes: $activity.minMinutes, range: 1...max(1, activity.suggestedMinutes))
                    Picker("Energy it needs", selection: $activity.energy) { ForEach(EnergyLevel.allCases) { Text($0.title).tag($0) } }
                    Picker("Area", selection: $activity.area) { ForEach(Area.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
                }
                Section {
                    FlowLayout { ForEach([PlaceContext.home, .away, .quiet]) { place in ChoiceChip(title: place.title, isSelected: activity.places.contains(place)) { toggle(&activity.places, place) } } }
                } header: { Text("Where it works") } footer: { Text("Leave empty if it works anywhere.") }
                if !model.workspace.activeGoals.isEmpty {
                    Section("Counts toward") {
                        ForEach(model.workspace.activeGoals) { goal in
                            Toggle(goal.title, isOn: Binding(get: { activity.goalIDs.contains(goal.id) }, set: { _ in toggle(&activity.goalIDs, goal.id) }))
                        }
                    }
                }
                if model.workspace.activities[key: activity.id] != nil {
                    Section { Button(activity.isCustom ? "Delete activity" : "Restore the original", role: activity.isCustom ? .destructive : nil) { model.removeActivity(activity); dismiss() } } footer: { Text("Anything already logged keeps its name and minutes.") }
                }
            }
            .journalList().navigationTitle(activity.title.isEmpty ? "New activity" : "Edit activity").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        activity.steps = steps.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        activity.minMinutes = min(activity.minMinutes, activity.suggestedMinutes)
                        model.saveActivity(activity)
                        dismiss()
                    }
                    .unavailable(activity.title.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("saveActivity")
                }
            }
        }
        .onAppear { steps = activity.steps.joined(separator: "\n") }
    }

    private func toggle<T: Hashable>(_ set: inout Set<T>, _ value: T) { if set.contains(value) { set.remove(value) } else { set.insert(value) } }
}

struct RemindersView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        let settings = model.workspace.profile.reminders
        JournalForm {
            if model.reminderPermission == .denied {
                Section {
                    Text("Notifications are off for Afterlife. Your choices here are kept and start working if you turn them on.")
                    Button("Open Settings") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } }
                }
            }
            Section {
                toggle("When a session’s time is up", \.sessionFinish)
            } footer: { Text("Arrives when the timer you started ends, at any hour.") }
            Section {
                toggle("A daily nudge to pick something", \.dailyPlanning)
                if settings.dailyPlanning { DatePicker("Time", selection: minute(\.dailyPlanningMinute), displayedComponents: .hourAndMinute) }
                toggle("Experiment check-ins", \.experimentCheckIn)
                toggle("When a weekly recap is ready", \.weeklyRecap)
                toggle("When a note to yourself opens", \.capsules)
            } footer: { Text("Reminders never include your notes or activity names.") }
            Section {
                Stepper(value: bind(\.dailyCap), in: 1...4) { LabeledContent("At most each day") { Text(settings.dailyCap, format: .number) } }
                DatePicker("Quiet from", selection: minute(\.quietStart), displayedComponents: .hourAndMinute)
                DatePicker("Quiet until", selection: minute(\.quietEnd), displayedComponents: .hourAndMinute)
            } footer: { Text("Afterlife’s own reminders stay out of quiet hours. iOS may deliver them a little late.") }
        }
        .journalList().navigationTitle("Reminders").navigationBarTitleDisplayMode(.inline)
    }

    private func toggle(_ title: LocalizedStringKey, _ key: WritableKeyPath<ReminderSettings, Bool>) -> some View {
        Toggle(title, isOn: Binding(get: { model.workspace.profile.reminders[keyPath: key] }, set: { on in
            guard on else { model.updateProfile { $0.reminders[keyPath: key] = false }; return }
            Task {
                // Permission is asked here, once, because the person just chose a reminder.
                let allowed = await model.allowReminders()
                model.updateProfile { $0.reminders[keyPath: key] = true }
                if !allowed && model.reminderPermission != .denied { model.updateProfile { $0.reminders[keyPath: key] = false } }
            }
        }))
    }

    private func bind<Value>(_ key: WritableKeyPath<ReminderSettings, Value>) -> Binding<Value> {
        Binding(get: { model.workspace.profile.reminders[keyPath: key] }, set: { value in model.updateProfile { $0.reminders[keyPath: key] = value } })
    }

    private func minute(_ key: WritableKeyPath<ReminderSettings, Int>) -> Binding<Date> {
        Binding(get: { model.today.date(minuteOfDay: model.workspace.profile.reminders[keyPath: key], in: model.clock.timeZone()) },
                set: { date in let value = model.minuteOfDay(date); model.updateProfile { $0.reminders[keyPath: key] = value } })
    }
}

extension UTType {
    static let afterlifeBackup = UTType(exportedAs: "dev.afterlife.backup", conformingTo: .json)
    static let afterlifeChallenge = UTType(exportedAs: "dev.afterlife.challenge", conformingTo: .json)
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.afterlifeBackup, .json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct DataView: View {
    @Environment(AppModel.self) private var model
    @State private var includesPhotos = true
    @State private var document: BackupDocument?
    @State private var exports = false
    @State private var imports = false
    @State private var isWorking = false
    @State private var incoming: BackupFile?
    @State private var preview: BackupPreview?
    @State private var confirmsErase = false
    @State private var eraseText = ""

    var body: some View {
        let ws = model.workspace
        JournalForm {
            Section("On this phone") {
                LabeledContent("Logged activities", value: ws.confirmedSessions.count, format: .number)
                LabeledContent("Memories", value: ws.memories.count, format: .number)
                LabeledContent("Phone time notes", value: ws.reflections.count, format: .number)
                LabeledContent("Experiments", value: ws.experiments.count, format: .number)
                LabeledContent("Photos", value: ByteCountFormatStyle(spellsOutZero: false).format(Int64(ws.assets.reduce(0) { $0 + $1.byteCount })))
            }
            Section {
                Toggle("Include photos", isOn: $includesPhotos)
                Button { export() } label: { HStack { Text("Export a backup"); if isWorking { Spacer(); ProgressView() } } }.disabled(isWorking).accessibilityIdentifier("exportBackup")
            } header: { Text("Backup") } footer: {
                Text("The file isn’t encrypted. It contains your notes, goals and answers, so keep it somewhere private. Screen Time choices are never included.")
            }
            Section {
                Button("Restore from a backup") { imports = true }.disabled(model.isSample || isWorking).accessibilityIdentifier("restoreBackup")
            } footer: { Text(model.isSample ? "Exit the sample to restore a backup." : "You’ll see what’s inside before anything changes.") }
            Section {
                Button("Erase everything", role: .destructive) { eraseText = ""; confirmsErase = true }.destructive().disabled(model.isSample).accessibilityIdentifier("eraseAll")
            } footer: { Text("Your phone’s own iCloud or computer backups may still hold an older copy. Manage those in the Settings app.") }
        }
        .journalList().navigationTitle("Your data").navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exports, document: document, contentType: .afterlifeBackup, defaultFilename: "Afterlife \(model.today.isoString)") { result in
            document = nil
            if case .success = result { model.say(String(localized: "Backup saved.")) }
            if case .failure = result { model.problem = .init(title: String(localized: "The backup wasn’t saved"), message: String(localized: "Choose another place, or free up some space and try again.")) }
        }
        .fileImporter(isPresented: $imports, allowedContentTypes: [.afterlifeBackup, .json]) { result in if case .success(let url) = result { read(url) } }
        .sheet(item: Binding(get: { preview.map(IdentifiedPreview.init) }, set: { if $0 == nil { preview = nil; incoming = nil } })) { item in
            RestorePreview(preview: item.value) { restore() }
        }
        .alert("Erase everything?", isPresented: $confirmsErase) {
            TextField("Type ERASE", text: $eraseText).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button("Erase", role: .destructive) { Task { if await model.eraseEverything() { model.sheet = nil } } }.disabled(eraseText.uppercased() != "ERASE")
            Button("Cancel", role: .cancel) {}
        } message: { Text("This deletes every goal, activity, memory, photo and setting in Afterlife on this phone. It can’t be undone. Type ERASE to confirm.") }
    }

    private struct IdentifiedPreview: Identifiable { var value: BackupPreview; var id: Date { value.exportedAt } }

    private func export() {
        isWorking = true
        Task {
            defer { isWorking = false }
            do { document = BackupDocument(data: try await model.makeBackup(includePhotos: includesPhotos)); exports = true }
            catch { model.problem = .init(title: String(localized: "The backup wasn’t made"), message: String(localized: "It’s too large. Try again without photos.")) }
        }
    }

    private func read(_ url: URL) {
        isWorking = true
        let current = model.workspace
        Task {
            defer { isWorking = false }
            do {
                let file = try await Task.detached {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= BackupCodec.maxBytes else { throw BackupError.tooLarge }
                    return try BackupCodec.decode(Data(contentsOf: url, options: .mappedIfSafe))
                }.value
                incoming = file
                preview = BackupCodec.preview(file, current: current)
            } catch { model.problem = .init(title: String(localized: "This file can’t be restored"), message: BackupCodec.explain(error)) }
        }
    }

    private func restore() {
        guard let file = incoming else { return }
        preview = nil
        isWorking = true
        Task {
            defer { isWorking = false; incoming = nil }
            do { try await model.restore(file); model.say(String(localized: "Backup restored.")) }
            catch { model.problem = .init(title: String(localized: "Nothing was changed"), message: String(localized: "The restore didn’t finish, so your current records were kept as they were.")) }
        }
    }
}

extension BackupCodec {
    static func explain(_ error: Error) -> String {
        switch error as? BackupError {
        case .tooLarge, .tooManyRecords: String(localized: "It’s larger than Afterlife can read.")
        case .notABackup: String(localized: "It isn’t an Afterlife backup.")
        case .newerVersion: String(localized: "It was made with a newer version. Update Afterlife, then try again.")
        case .duplicates(let count): String(localized: "It contains \(Phrase.records(count)) twice, so it may have been edited.")
        case .invalidValues: String(localized: "Some numbers or dates in it are impossible.")
        case .unsafeFile: String(localized: "A photo inside it is damaged or has an unexpected name.")
        case .damaged, .none: String(localized: "The file is damaged or incomplete.")
        }
    }
}

private struct RestorePreview: View {
    @Environment(\.dismiss) private var dismiss
    @State private var confirms = false
    var preview: BackupPreview
    var restore: () -> Void
    var body: some View {
        NavigationStack {
            JournalList {
                Section {
                    LabeledContent("Made", value: preview.exportedAt.formatted(date: .long, time: .shortened))
                    LabeledContent("Goals", value: preview.goals, format: .number)
                    LabeledContent("Logged activities", value: preview.sessions, format: .number)
                    LabeledContent("Memories", value: preview.memories, format: .number)
                    LabeledContent("Experiments", value: preview.experiments, format: .number)
                    LabeledContent("Photos", value: preview.photos, format: .number)
                }
                Section {
                    if preview.alreadyHere > 0 { Text("Already on this phone: \(Phrase.records(preview.alreadyHere)). You won’t get doubles.") }
                    Text("Restoring replaces everything currently in Afterlife. If anything goes wrong, your current records stay.")
                }
                Button("Replace with this backup", role: .destructive) { confirms = true }.destructive()
            }
            .journalList().navigationTitle("Restore").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .confirmationDialog("Replace everything on this phone?", isPresented: $confirms, titleVisibility: .visible) { Button("Replace", role: .destructive) { restore() } }
        }
        .foregroundStyle(Palette.ink)
    }
}
