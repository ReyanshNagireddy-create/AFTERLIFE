import AuthenticationServices
import SwiftUI
import UniformTypeIdentifiers

/// Schoolwork with its deadlines. Works fully offline, from what the student types or imports.
struct SchoolView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: EditorRoute?
    @State private var isImporting = false
    @State private var preview: AssignmentCSV.Preview?
    @State private var showsCalendar = false
    @State private var showsAllDone = false
    /// Inside another screen the back button already takes the leading corner.
    var isPushed = false

    enum EditorRoute: Identifiable { case new, task(UUID); var id: String { switch self { case .new: "new"; case .task(let id): id.uuidString } } }

    var body: some View {
        let now = model.clock.now, today = model.today
        let tasks = model.workspace.tasks.filter { $0.archivedAt == nil }
        let open = tasks.filter { $0.currentSubmission == nil }.sorted { ($0.sortKey, $0.id.uuidString) < ($1.sortKey, $1.id.uuidString) }
        let done = tasks.filter { $0.currentSubmission != nil }.sorted { ($1.currentSubmission?.at ?? .distantPast) < ($0.currentSubmission?.at ?? .distantPast) }
        JournalList {
            if tasks.isEmpty {
                Section {
                    EmptyNote(title: "Add an assignment", message: "Type one in, or bring in a list. Afterlife only writes down when you start and turn things in. It never submits or changes schoolwork.") {
                        Button("Add an assignment") { editing = .new }.buttonStyle(PrimaryButtonStyle()).padding(.top, 8)
                    }
                    .padding(.vertical, 6)
                }
            }
            if !open.isEmpty { Section("Still open") { ForEach(open) { row($0, now, today) } } }
            if !done.isEmpty { Section("Turned in") { ForEach(done.prefix(showsAllDone ? 200 : 4)) { row($0, now, today) }; if done.count > 4, !showsAllDone { Button("Show all \(done.count)") { withAnimation(Motion.quick) { showsAllDone = true } }.foregroundStyle(Palette.action) } } }
            Section {
                NavigationLink { RoutineList() } label: { Label("Your weekly routine", systemImage: "calendar.day.timeline.left") }.accessibilityIdentifier("routines")
                Button { isImporting = true } label: { Label("Import a spreadsheet", systemImage: "tablecells") }.accessibilityIdentifier("importCSV")
                ShareLink(item: TextFile(name: "Afterlife assignments.csv", text: AssignmentCSV.template), preview: SharePreview(Text("Assignment template"))) { Label("Get the blank template", systemImage: "square.and.arrow.down") }
                Button { showsCalendar = true } label: { Label("Choose from a calendar", systemImage: "calendar") }
                NavigationLink { ClassroomSetup() } label: { Label("Google Classroom", systemImage: "person.crop.rectangle.stack") }.accessibilityIdentifier("classroom")
            } header: { Text("Bring in more") } footer: { Text("Everything here stays on this phone.") }
        }
        .journalList().navigationTitle("Schoolwork").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: isPushed ? .topBarTrailing : .topBarLeading) { Button("Add", systemImage: "plus") { editing = .new }.accessibilityIdentifier("addTask") } }
        .sheet(item: $editing) { route in
            Group { switch route { case .new: TaskEditor(id: nil); case .task(let id): TaskEditor(id: id) } }.foregroundStyle(Palette.ink).presentationBackground(Palette.canvas)
        }
        .sheet(isPresented: $showsCalendar) { CalendarPicker().foregroundStyle(Palette.ink).presentationBackground(Palette.canvas) }
        .sheet(item: Binding(get: { preview.map(PreviewBox.init) }, set: { if $0 == nil { preview = nil } })) { ImportPreview(preview: $0.preview).foregroundStyle(Palette.ink).presentationBackground(Palette.canvas) }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            guard case .success(let url) = result else { return }
            let allowed = url.startAccessingSecurityScopedResource()
            defer { if allowed { url.stopAccessingSecurityScopedResource() } }
            // The size is checked before anything is read.
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let data = size <= AssignmentCSV.maxBytes ? (try? Data(contentsOf: url)) ?? Data() : Data(count: AssignmentCSV.maxBytes + 1)
            preview = AssignmentCSV.read(data, existing: model.workspace.tasks, now: model.clock.now, zone: model.clock.timeZone())
        }
    }

    private struct PreviewBox: Identifiable { var preview: AssignmentCSV.Preview; var id: String { "\(preview.tasks.count).\(preview.problems.count).\(preview.duplicates)" } }

    private func row(_ task: SchoolTask, _ now: Date, _ today: LocalDay) -> some View {
        let state = SchoolEngine.state(task, now: now, today: today), running = model.workspace.workBlocks.contains { $0.taskID == task.id && $0.isRunning }
        return Button { editing = .task(task.id) } label: {
            HStack(spacing: 14) {
                Image(systemName: running ? "record.circle" : state.symbol).font(.body.weight(.medium)).foregroundStyle(state == .submitted || state == .submittedLate ? Palette.lavender : running ? Palette.action : Palette.secondary).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.title).foregroundStyle(Palette.ink)
                    Text([task.course, running ? String(localized: "Working now") : state == .planned ? nil : state.title, task.due.map { SchoolText.due($0, today: today) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")).font(.subheadline).foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 48).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading) {
            if running { Button("Pause") { model.pauseWork(task.id) }.tint(Palette.violet) } else if task.currentSubmission == nil { Button("Start work") { model.startWork(task.id) }.tint(Palette.teal) }
        }
        .accessibilityIdentifier("task")
    }
}

extension SchoolTask {
    var sortKey: Double { due.map { Double($0.day.number) + Double($0.minute ?? 1440) / 1441 } ?? .greatestFiniteMagnitude }
}

enum SchoolText {
    /// "Due Friday, 10:00 PM" or "Due Friday, no time given".
    static func due(_ due: DueMoment, today: LocalDay) -> String {
        let day = Phrase.relative(due.day, today: today)
        guard let minute = due.minute else { return String(localized: "due \(day.lowercasedIfRelative), no time given") }
        return String(localized: "due \(day.lowercasedIfRelative), \(Phrase.time(minuteOfDay: minute))")
    }

    static func margin(_ margin: SchoolEngine.Margin) -> String? {
        switch margin {
        case .seconds(0): String(localized: "Exactly at the deadline")
        case .seconds(let value): value > 0 ? String(localized: "\(Phrase.clockLength(value)) before the deadline") : String(localized: "\(Phrase.clockLength(-value)) after the deadline")
        case .days(0): String(localized: "On the day it was due")
        case .days(let value): value > 0 ? String(localized: "\(Phrase.days(value)) before the due date") : String(localized: "\(Phrase.days(-value)) after the due date")
        case .unknown: nil
        }
    }
}

private extension String {
    var lowercasedIfRelative: String { [String(localized: "Today"), String(localized: "Tomorrow"), String(localized: "Yesterday")].contains(self) ? lowercased() : self }
}

/// A small text file for the share sheet.
struct TextFile: Transferable {
    var name: String
    var text: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.text.utf8) }.suggestedFileName { $0.name }
    }
}

private struct ImportPreview: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var preview: AssignmentCSV.Preview
    var body: some View {
        NavigationStack {
            JournalList {
                Section {
                    Text(preview.tasks.isEmpty ? "Nothing new to add" : "\(preview.tasks.count) assignments ready to add").font(.headline)
                    if preview.duplicates > 0 { Text("\(preview.duplicates) are already here and will be skipped.").foregroundStyle(Palette.secondary) }
                }
                if !preview.problems.isEmpty { Section("Rows to fix") { ForEach(preview.problems.prefix(30)) { problem in LabeledContent(problem.line == 0 ? String(localized: "File") : String(localized: "Row \(problem.line)")) { Text(problem.message) } } } }
                if !preview.tasks.isEmpty {
                    Section("New") { ForEach(preview.tasks.prefix(60)) { task in VStack(alignment: .leading, spacing: 2) { Text(task.title); Text([task.course, task.due.map { SchoolText.due($0, today: model.today) } ?? String(localized: "No due date")].filter { !$0.isEmpty }.joined(separator: ", ")).font(.subheadline).foregroundStyle(Palette.secondary) } } }
                }
            }
            .journalList().navigationTitle("Check before adding").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { model.importTasks(preview.tasks); dismiss() }.unavailable(preview.tasks.isEmpty) }
            }
        }
    }
}

/// Reads only the calendars that are ticked, and only while this page is open.
private struct CalendarPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var calendars: [CalendarChoice]?
    @State private var chosen: Set<String> = []
    @State private var entries: [CalendarEntry] = []
    @State private var picked: Set<String> = []
    @State private var isDenied = false

    var body: some View {
        NavigationStack {
            JournalList {
                if isDenied { Section { Text("Afterlife isn’t allowed to read calendars. You can change that in the Settings app, or type assignments in by hand.") } }
                else if let calendars {
                    Section { ForEach(calendars) { item in Toggle(item.title, isOn: Binding(get: { chosen.contains(item.id) }, set: { if $0 { chosen.insert(item.id) } else { chosen.remove(item.id) } })) } } header: { Text("Calendars") } footer: { Text("Nothing is read from a calendar until you tick it.") }
                    if !entries.isEmpty {
                        Section { ForEach(entries) { entry in
                            Toggle(isOn: Binding(get: { picked.contains(entry.id) }, set: { if $0 { picked.insert(entry.id) } else { picked.remove(entry.id) } })) { VStack(alignment: .leading, spacing: 2) { Text(entry.title); Text(SchoolText.due(entry.due, today: model.today)).font(.subheadline).foregroundStyle(Palette.secondary) } }
                        } } header: { Text("Next 60 days") } footer: { Text("An event passing doesn’t mean the work was done. You still mark that yourself.") }
                    }
                } else { Section { Button("Choose calendars") { Task { await load() } } } footer: { Text("iOS will ask for calendar access. Afterlife reads titles and dates from the calendars you tick, and saves only the events you pick.") } }
            }
            .journalList().navigationTitle("From a calendar").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { model.importCalendar(entries.filter { picked.contains($0.id) }); dismiss() }.unavailable(picked.isEmpty) }
            }
            .task(id: chosen) {
                let start = model.clock.now
                entries = chosen.isEmpty ? [] : await model.services.calendar.entries(in: chosen, from: start, to: start.addingTimeInterval(60 * 86_400))
                picked.formIntersection(entries.map(\.id))
            }
        }
    }

    private func load() async {
        guard await model.services.calendar.allow() else { isDenied = true; return }
        calendars = await model.services.calendar.calendars()
    }
}

private struct ClassroomSetup: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webSession
    @State private var isWorking = false
    @State private var confirmsDelete = false

    var body: some View {
        let school = model.attention.school, ready = model.services.school.isConfigured
        JournalForm {
            Section {
                Text("Reads the titles, deadlines and turn-in times of your own assignments. It can’t see grades, classmates, attachments or messages, and it can’t change or submit anything.")
                if !ready {
                    Label("This copy of Afterlife has no Google client ID yet, so it can’t connect. Everything else here works without it.", systemImage: "info.circle")
                    Text("Whoever builds the app adds one in Config/School.local.xcconfig. SETUP.md has the steps. A school may also need to approve it.").font(.subheadline).foregroundStyle(Palette.secondary)
                }
                if let problem = school.lastProblem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.circle") }
            }
            Section {
                if school.status == .connected || school.status == .offline {
                    LabeledContent("Last updated") { Text(school.lastSuccess?.formatted(date: .abbreviated, time: .shortened) ?? String(localized: "Never")) }
                    Button("Update now") { run { await model.syncSchool() } }.disabled(isWorking)
                    Button("Disconnect") { run { await model.disconnectSchool() } }
                } else {
                    Button("Connect Google Classroom") { run { await model.connectSchool { url, scheme in try await webSession.authenticate(using: url, callbackURLScheme: scheme, preferredBrowserSession: .ephemeral) } } }.disabled(!ready || isWorking || model.isSample).accessibilityIdentifier("connectSchool")
                }
                if isWorking { ProgressView() }
            } footer: { Text("You sign in on Google’s own page. Afterlife never sees your password, and the sign-in is kept in this phone’s Keychain.") }
            if !school.unfinishedCourses.isEmpty { Section("Couldn’t be read last time") { ForEach(school.unfinishedCourses, id: \.self) { Text($0) } } }
            Section { Button("Delete schoolwork from this phone", role: .destructive) { confirmsDelete = true }.destructive().disabled(model.workspace.tasks.isEmpty) } footer: { Text("Nothing changes in Classroom.") }
        }
        .journalList().navigationTitle("Google Classroom").navigationBarTitleDisplayMode(.inline)
        .alert("Delete schoolwork?", isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) { run { await model.deleteSchool() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Assignments, work times and turn-ins are removed from this phone.") }
    }

    private func run(_ work: @escaping @MainActor () async -> Void) { isWorking = true; Task { await work(); isWorking = false } }
}

/// School, practice and shifts, so a day can be compared with days like it.
private struct RoutineList: View {
    @Environment(AppModel.self) private var model
    @State private var editing: RoutineBlock?
    var body: some View {
        JournalList {
            Section {
                ForEach(model.workspace.routines.sorted { ($0.startMinute, $0.title) < ($1.startMinute, $1.title) }) { block in
                    Button { editing = block } label: {
                        HStack(spacing: 14) {
                            Image(systemName: block.kind.symbol).foregroundStyle(Palette.action).frame(width: 26).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(block.title).foregroundStyle(Palette.ink)
                                Text("\(Weekday.ordered(startingOn: model.workspace.profile.weekStart).filter(block.weekdays.contains).map(\.shortName).formatted(.list(type: .and, width: .narrow))), \(Phrase.time(minuteOfDay: block.startMinute)) to \(Phrase.time(minuteOfDay: block.endMinute % 1440))").font(.subheadline).foregroundStyle(Palette.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { offsets in let list = model.workspace.routines.sorted { ($0.startMinute, $0.title) < ($1.startMinute, $1.title) }; for index in offsets { model.deleteRoutine(list[index].id) } }
                Button("Add a block", systemImage: "plus") { editing = RoutineBlock(createdAt: model.clock.now, modifiedAt: model.clock.now, title: "", kind: .school, weekdays: [.monday, .tuesday, .wednesday, .thursday, .friday], startMinute: 8 * 60, endMinute: 15 * 60, firstDay: model.today) }.accessibilityIdentifier("addRoutine")
            } footer: { Text("Used only to compare similar days. It never sets reminders.") }
        }
        .journalList().navigationTitle("Weekly routine").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { RoutineEditor(block: $0).foregroundStyle(Palette.ink).presentationBackground(Palette.canvas) }
    }
}

private struct RoutineEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var block: RoutineBlock
    var body: some View {
        NavigationStack {
            JournalForm {
                Section {
                    Picker("Kind", selection: $block.kind) { ForEach(RoutineKind.allCases) { Text($0.title).tag($0) } }
                    TextField(block.kind.title, text: $block.title)
                }
                Section { WeekdayPicker(selection: $block.weekdays, weekStart: model.workspace.profile.weekStart) }
                Section {
                    DatePicker("Starts", selection: time(\.startMinute), displayedComponents: .hourAndMinute)
                    DatePicker("Ends", selection: time(\.endMinute), displayedComponents: .hourAndMinute)
                } footer: { if block.endMinute > 1440 { Text("Ends the next day.") } }
            }
            .journalList().navigationTitle("Routine block").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.unavailable(block.weekdays.isEmpty || block.endMinute == block.startMinute) }
            }
        }
    }

    private func time(_ key: WritableKeyPath<RoutineBlock, Int>) -> Binding<Date> {
        let zone = model.clock.timeZone(), today = model.today
        return Binding(get: { today.date(minuteOfDay: block[keyPath: key] % 1440, in: zone) }, set: { date in
            block[keyPath: key] = CueLearner.minuteOfDay(date, zone)
            // An end before the start means it runs past midnight.
            block.endMinute = block.endMinute % 1440 + (block.endMinute % 1440 < block.startMinute ? 1440 : 0)
        })
    }

    private func save() {
        if block.title.trimmingCharacters(in: .whitespaces).isEmpty { block.title = block.kind.title }
        block.title = String(block.title.prefix(60))
        model.saveRoutine(block)
        dismiss()
    }
}
