import PhotosUI
import SwiftUI

/// Chooses one photo through the system picker, which never gives the app access to the library.
struct PhotoField: View {
    @Environment(AppModel.self) private var model
    @Binding var change: PhotoChange
    var current: MediaAsset?
    @State private var item: PhotosPickerItem?
    @State private var preview: UIImage?
    @State private var isLoading = false
    @State private var failure: String?

    private var showsCurrent: Bool { if case .keep = change { current != nil } else { false } }

    var body: some View {
        let hasPhoto = preview != nil || showsCurrent
        let loading = isLoading
        Section {
            if let preview {
                Image(uiImage: preview).resizable().scaledToFit().clipShape(.rect(cornerRadius: 12)).frame(maxHeight: 280).frame(maxWidth: .infinity).accessibilityLabel("Chosen photo")
            } else if showsCurrent, let current {
                Color.clear.aspectRatio(CGFloat(current.width) / CGFloat(max(1, current.height)), contentMode: .fit).overlay { StoredPhoto(asset: current, maxPixels: 1200) }.clipShape(.rect(cornerRadius: 12)).frame(maxHeight: 280).frame(maxWidth: .infinity)
            }
            PhotosPicker(selection: $item, matching: .images, preferredItemEncoding: .compatible) {
                HStack { Label(hasPhoto ? "Choose another photo" : "Add a photo", systemImage: "photo"); if loading { Spacer(); ProgressView() } }
            }
            .disabled(isLoading).accessibilityIdentifier("choosePhoto")
            if hasPhoto { Button("Remove photo", role: .destructive) { change = current == nil ? .keep : .remove; preview = nil; item = nil } }
            if let failure { Text(failure).foregroundStyle(Palette.secondary) }
        }
        .task(id: item) { await load() }
    }

    private func load() async {
        guard let item else { return }
        isLoading = true
        failure = nil
        defer { isLoading = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw MediaError.missing }
            guard data.count <= MediaStore.maxInputBytes else { throw MediaError.tooLarge }
            guard let image = await Task.detached(operation: { MediaStore.preview(data) }).value else { throw MediaError.unreadable }
            guard !Task.isCancelled else { return }
            preview = image
            change = .replace(data)
        } catch is CancellationError {
        } catch {
            // iCloud downloads fail with the picker's own errors, so anything unknown means "missing".
            failure = AppModel.explain(error as? MediaError ?? .missing)
            self.item = nil
        }
    }
}

struct MemoryEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: UUID?
    var sessionID: UUID?
    @State private var title = ""
    @State private var note = ""
    @State private var date = Date()
    @State private var goalID: UUID?
    @State private var photo = PhotoChange.keep
    @State private var loaded = false
    @State private var isSaving = false
    @FocusState private var focus: Bool

    var body: some View {
        let existing = model.workspace.memories[id: id]
        NavigationStack {
            JournalForm {
                Section {
                    TextField("What do you want to remember?", text: $title, axis: .vertical).roomyPrompt().font(.title3).focused($focus).accessibilityIdentifier("memoryTitle")
                    TextField("More, if you like", text: $note, axis: .vertical).lineLimit(3...12).accessibilityIdentifier("memoryNote")
                }
                PhotoField(change: $photo, current: model.workspace.assets[id: existing?.assetID])
                Section {
                    DatePicker("Date", selection: $date, in: ...model.clock.now, displayedComponents: .date)
                    if !model.workspace.goals.isEmpty {
                        Picker("Goal", selection: $goalID) { Text("None").tag(UUID?.none); ForEach(model.workspace.goals) { Text($0.title).tag(UUID?.some($0.id)) } }
                    }
                }
            }
            .journalList().scrollDismissesKeyboard(.interactively).navigationTitle(id == nil ? "New memory" : "Edit memory").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(existing) }.unavailable(isSaving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("saveMemory") }
            }
            .interactiveDismissDisabled(isSaving)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let zone = model.clock.timeZone()
            if let existing { title = existing.title; note = existing.note; goalID = existing.goalID; date = min(existing.day.date(minuteOfDay: 720, in: zone), model.clock.now) }
            else {
                date = model.clock.now
                if let session = model.workspace.sessions[id: sessionID] { goalID = session.activity.goalID; date = min(session.day.date(minuteOfDay: 720, in: zone), model.clock.now) }
                focus = true
            }
        }
    }

    private func save(_ existing: Memory?) {
        isSaving = true
        Task {
            let saved = await model.saveMemory(id, day: LocalDay(date, in: model.clock.timeZone()), title: String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)), note: String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(5000)), photo: photo, goalID: goalID, sessionID: existing?.sessionID ?? sessionID)
            isSaving = false
            if saved { dismiss() }
        }
    }
}

struct CapsuleSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: UUID?
    @State private var edits = false
    @State private var confirms = false

    var body: some View {
        if let id {
            if let capsule = model.workspace.capsules[id: id] {
                if edits { CapsuleEditor(existing: capsule) } else { reading(capsule) }
            } else {
                NavigationStack { EmptyNote(title: "This note was deleted", message: "Nothing else changed.").padding(Metrics.margin).frame(maxHeight: .infinity, alignment: .top).pageBackground().toolbar { CloseButton() } }
            }
        } else { CapsuleEditor(existing: nil) }
    }

    private func reading(_ capsule: TimeCapsule) -> some View {
        let isDue = capsule.revealDay <= model.today
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if capsule.openedAt != nil {
                        if let asset = model.workspace.assets[id: capsule.assetID] {
                            Color.clear.aspectRatio(CGFloat(asset.width) / CGFloat(max(1, asset.height)), contentMode: .fit).overlay { StoredPhoto(asset: asset, maxPixels: 1600) }.clipShape(.rect(cornerRadius: Metrics.corner))
                        }
                        Text(capsule.title).font(.title.bold())
                        Text(capsule.note).font(.title3).lineSpacing(4).textSelection(.enabled).accessibilityIdentifier("capsuleNote")
                        Text("Written \(Phrase.fullDate(LocalDay(capsule.createdAt, in: model.clock.timeZone())))").foregroundStyle(Palette.secondary)
                    } else {
                        Image(systemName: "envelope").font(.system(size: 44, weight: .light)).foregroundStyle(Palette.action).accessibilityHidden(true)
                        Text(capsule.title).font(.title.bold())
                        if isDue { Button("Open it") { model.openCapsule(capsule.id) }.buttonStyle(PrimaryButtonStyle()) }
                        else {
                            Text("Opens \(Phrase.mediumDate(capsule.revealDay)), in \(Phrase.days(capsule.revealDay - model.today)).").font(.title3)
                            Text("It’s kept out of sight until then, but it isn’t locked. You can still edit it, and so could anyone using your unlocked phone.").foregroundStyle(Palette.secondary)
                            Button("Edit or change the date") { edits = true }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("editCapsule")
                        }
                    }
                }
                .padding(Metrics.margin)
            }
            .pageBackground().toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Delete", systemImage: "trash") { confirms = true } }
                CloseButton()
            }
            .alert("Delete this note?", isPresented: $confirms) {
                Button("Delete", role: .destructive) { dismiss(); Task { await model.deleteCapsule(capsule.id) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("It’s removed from this phone, along with any photo in it. This can’t be undone.") }
        }
    }
}

private struct CapsuleEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var existing: TimeCapsule?
    @State private var title = ""
    @State private var note = ""
    @State private var date = Date()
    @State private var photo = PhotoChange.keep
    @State private var loaded = false
    @State private var isSaving = false

    var body: some View {
        let zone = model.clock.timeZone()
        NavigationStack {
            JournalForm {
                Section {
                    TextField("Title", text: $title, prompt: Text("For the end of the project"), axis: .vertical).roomyPrompt().accessibilityIdentifier("capsuleTitle")
                    TextField("What do you want to tell yourself?", text: $note, axis: .vertical).lineLimit(4...14).accessibilityIdentifier("capsuleText")
                }
                PhotoField(change: $photo, current: model.workspace.assets[id: existing?.assetID])
                Section { DatePicker("Open on", selection: $date, in: (model.today + 1).start(in: zone)..., displayedComponents: .date) } footer: { Text("It’s kept out of sight until this day, but it isn’t locked or encrypted separately.") }
            }
            .journalList().navigationTitle(existing == nil ? "Note to my future self" : "Edit note").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        isSaving = true
                        Task {
                            let saved = await model.saveCapsule(existing?.id, title: String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)), note: String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(5000)), revealDay: max(LocalDay(date, in: zone), model.today + 1), photo: photo)
                            isSaving = false
                            if saved { dismiss() }
                        }
                    }
                    .unavailable(isSaving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("saveCapsule")
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let existing { title = existing.title; note = existing.note; date = existing.revealDay.date(minuteOfDay: 720, in: zone) }
            else { date = (model.today + 30).date(minuteOfDay: 720, in: zone) }
        }
    }
}
