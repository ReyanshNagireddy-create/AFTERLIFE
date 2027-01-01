import AVFoundation
import SwiftUI
import UserNotifications

/// Everything about screen-use plans that someone may want to change.
struct AttentionSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var bell: AVAudioPlayer?
    @State private var editsPurposes = false
    @State private var isTesting = false

    var body: some View {
        let settings = model.attention
        JournalForm {
            Section {
                NavigationLink("Reasons") { PurposeEditor() }.accessibilityIdentifier("editPurposes")
                NavigationLink("Lengths") { DurationEditor() }
                NavigationLink("Favorite") { FavoriteEditor() }
                NavigationLink("App names") { AliasList() }.accessibilityIdentifier("appNames")
            } header: { Text("Choices") } footer: { Text("Afterlife never learns which app you open. A name is only a label you type.") }
            Section {
                if model.reminderPermission == .denied {
                    Text("Notifications are off for Afterlife. Until you turn them on, the time shows in the app only.")
                    Button("Open Settings") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } }
                }
                Picker("Reminder", selection: bind(\.cue)) { ForEach(CueKind.explicit) { Text($0.title).tag($0) } }.accessibilityIdentifier("defaultCue")
                Button("Hear the bell", systemImage: "play.circle") { playBell() }
                Button { Task { await sendTest() } } label: { HStack { Label("Send a test in 5 seconds", systemImage: "bell.and.waves.left.and.right"); if isTesting { Spacer(); ProgressView() } } }
                    .disabled(isTesting || model.isSample).accessibilityIdentifier("testReminder")
            } header: { Text("When time is up") } footer: { Text("Silent mode, Focus and your volume always win. Afterlife never overrides them.") }
            Section {
                Toggle("No sound in quiet hours", isOn: bind(\.silentInQuietHours))
                Toggle("Show the reason on the lock screen", isOn: bind(\.showsPurposeOnLockScreen))
                Stepper(value: Binding(get: { settings.dailyCueLimit ?? 0 }, set: { value in model.changeAttention { $0.dailyCueLimit = value == 0 ? nil : value } }), in: 0...30) {
                    LabeledContent("At most each day") { Text(settings.dailyCueLimit.map { $0.formatted() } ?? String(localized: "No limit")) }
                }
            } footer: { Text("Without the reason, the reminder says only that your minutes are up. Quiet hours are set under Reminders.") }
            Section {
                NavigationLink("Start from the Home Screen") { ShortcutGuide() }.accessibilityIdentifier("shortcutGuide")
                NavigationLink("What AFTERLIFE learned") { MirrorView() }.accessibilityIdentifier("mirrorLink")
                NavigationLink("What my phone knows") { SourcesView() }.accessibilityIdentifier("sourcesLink")
            }
        }
        .journalList().navigationTitle("Plans and reminders").navigationBarTitleDisplayMode(.inline)
    }

    private func bind<Value>(_ key: WritableKeyPath<AttentionSettings, Value>) -> Binding<Value> {
        Binding(get: { model.attention[keyPath: key] }, set: { value in model.changeAttention { $0[keyPath: key] = value } })
    }

    private func playBell() {
        guard let url = Bundle.main.url(forResource: "Bell", withExtension: "wav") else { return }
        // Follows the silent switch, like the real reminder.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        bell = try? AVAudioPlayer(contentsOf: url)
        bell?.play()
    }

    private func sendTest() async {
        isTesting = true
        defer { isTesting = false }
        guard await model.allowReminders() else { return }
        await model.services.notifications.sendTest(settings: model.attention)
        model.say(String(localized: "On its way. Lock your phone to see how it looks there."))
        try? await Task.sleep(for: .seconds(5))
    }
}

private struct PurposeEditor: View {
    @Environment(AppModel.self) private var model
    @State private var newTitle = ""

    var body: some View {
        let purposes = model.attention.purposes
        JournalList {
            Section {
                ForEach(purposes) { option in
                    HStack(spacing: 12) {
                        Image(systemName: PurposeOption.symbol(option.id)).foregroundStyle(Palette.action).frame(width: 26).accessibilityHidden(true)
                        TextField(PurposeOption.name(option.id), text: Binding(get: { option.title }, set: { text in edit(option.id) { $0.customTitle = text == PurposeOption.name(option.id) ? "" : String(text.prefix(40)) } }))
                        Button(option.isFavorite ? "Unpin" : "Pin to the top", systemImage: option.isFavorite ? "pin.fill" : "pin") { edit(option.id) { $0.isFavorite.toggle() } }.buttonStyle(IconButtonStyle(tint: option.isFavorite ? Palette.action : Palette.secondary))
                        Button(option.isHidden ? "Show" : "Hide", systemImage: option.isHidden ? "eye.slash" : "eye") { edit(option.id) { $0.isHidden.toggle() } }.buttonStyle(IconButtonStyle(tint: Palette.secondary))
                            .disabled(!option.isHidden && purposes.filter { !$0.isHidden }.count == 1)
                    }
                    .opacity(option.isHidden ? 0.55 : 1)
                }
                .onMove { from, to in model.changeAttention { $0.purposes.move(fromOffsets: from, toOffset: to) } }
            } footer: { Text("Drag to reorder. Pinned reasons come first. The same list appears in Shortcuts.") }
            Section {
                TextField("Add a reason", text: $newTitle).onSubmit(add).accessibilityIdentifier("newPurpose")
                Button("Add", action: add).disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .journalList().navigationTitle("Reasons").navigationBarTitleDisplayMode(.inline).toolbar { EditButton() }
    }

    private func edit(_ id: String, _ change: (inout PurposeOption) -> Void) {
        model.changeAttention { settings in if let index = settings.purposes.firstIndex(where: { $0.id == id }) { change(&settings.purposes[index]) } }
    }

    private func add() {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        model.changeAttention { $0.purposes.append(PurposeOption(id: "own." + UUID().uuidString, customTitle: String(title.prefix(40)))) }
        newTitle = ""
    }
}

private struct DurationEditor: View {
    @Environment(AppModel.self) private var model
    @State private var minutes = 25
    var body: some View {
        let list = model.attention.durations
        JournalList {
            Section {
                ForEach(list, id: \.self) { Text(Phrase.minutes($0)) }.onDelete { offsets in if list.count > offsets.count { model.changeAttention { $0.durations.remove(atOffsets: offsets) } } }
            } footer: { Text("“Custom” is always there too, for any whole number of minutes from 1 to 180.") }
            Section {
                ValueStepper(title: "New length", shown: Phrase.minutes(minutes), value: $minutes, range: AttentionSettings.durationRange, step: 1)
                Button("Add") { model.changeAttention { $0.durations = Array(Set($0.durations + [minutes])).sorted() } }.disabled(list.contains(minutes) || list.count >= 12)
                Button("Use the original lengths") { model.changeAttention { $0.durations = AttentionSettings().durations } }
            }
        }
        .journalList().navigationTitle("Lengths").navigationBarTitleDisplayMode(.inline).toolbar { EditButton() }
    }
}

private struct FavoriteEditor: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let settings = model.attention
        JournalForm {
            Section {
                Toggle("Keep a favorite", isOn: Binding(get: { settings.favorite != nil }, set: { on in
                    model.changeAttention { $0.favorite = on ? FavoritePairing(purposeID: $0.lastPurposeID ?? PurposeOption.reply, minutes: $0.lastMinutes ?? 5) : nil }
                })).accessibilityIdentifier("keepFavorite")
                if let favorite = settings.favorite {
                    Picker("Reason", selection: Binding(get: { favorite.purposeID }, set: { id in model.changeAttention { $0.favorite?.purposeID = id } })) { ForEach(settings.visiblePurposes) { Text($0.title).tag($0.id) } }
                    ValueStepper(title: "Length", shown: Phrase.minutes(favorite.minutes), value: Binding(get: { favorite.minutes }, set: { value in model.changeAttention { $0.favorite?.minutes = value } }), range: AttentionSettings.durationRange, step: 1)
                }
            } footer: { Text("A favorite starts with one tap, from Today or from a shortcut, and asks nothing.") }
        }
        .journalList().navigationTitle("Favorite").navigationBarTitleDisplayMode(.inline)
    }
}

private struct AliasList: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var removing: AppAlias?
    var body: some View {
        JournalList {
            Section {
                ForEach(model.workspace.aliases) { alias in
                    VStack(alignment: .leading, spacing: 6) {
                        TextField("Name", text: Binding(get: { alias.name }, set: { text in _ = model.saveAlias(alias.id, name: text, isSchool: alias.isSchool) }))
                        Toggle("Counts as school", isOn: Binding(get: { alias.isSchool }, set: { on in _ = model.saveAlias(alias.id, name: alias.name, isSchool: on) })).font(.subheadline)
                    }
                    .swipeActions { Button("Delete", role: .destructive) { removing = alias } }
                    .accessibilityAction(named: "Delete") { removing = alias }
                }
                TextField("Add a name", text: $name).onSubmit(add).accessibilityIdentifier("newAlias")
                Button("Add", action: add).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            } footer: { Text("“Video app” works as well as a real name. Afterlife can’t check, and doesn’t try.") }
        }
        .journalList().navigationTitle("App names").navigationBarTitleDisplayMode(.inline)
        .alert("Delete “\(removing?.name ?? "")”?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { alias in
            Button("Delete", role: .destructive) { model.deleteAlias(alias.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Its signals go too. Plans stay, without a name.") }
    }
    private func add() { if model.saveAlias(nil, name: name, isSchool: false) != nil { name = "" } }
}
