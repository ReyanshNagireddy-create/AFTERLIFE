import PhotosUI
import SwiftUI

/// Everything between Start and Save. Reads the time from stored readings; the ticking is display only.
struct SessionScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let session = model.workspace.openSession {
                if session.status == .awaitingReview { ReviewView(session: session) } else { TimerView(session: session) }
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .foregroundStyle(Palette.ink).pageBackground()
    }
}

private struct TimerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var session: SessionRecord
    @State private var confirmsCancel = false

    var body: some View {
        // Paused sessions don't tick at all.
        TimelineView(.periodic(from: .now, by: session.status == .running ? 1 : 3600)) { _ in
            let reading = model.clock.read()
            let left = SessionEngine.remaining(session, at: reading)
            let fraction = 1 - Double(left) / Double(max(1, session.budgetSeconds))
            content(left: left, fraction: fraction)
                .onChange(of: left == 0, initial: true) { _, isOver in if isOver { model.settleSession() } }
        }
        .sensoryFeedback(.success, trigger: session.status)
        .confirmationDialog("Stop without logging?", isPresented: $confirmsCancel, titleVisibility: .visible) {
            Button("Stop without logging", role: .destructive) { model.cancelSession() }
            Button("Keep going", role: .cancel) {}
        } message: { Text("No time is saved. To keep what you’ve done, choose Finish instead.") }
    }

    private func content(left: Int, fraction: Double) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button("Hide timer", systemImage: "chevron.down") { model.showsSession = false }.labelStyle(.iconOnly).buttonStyle(TextButtonStyle())
                Spacer()
                Button("Stop") { confirmsCancel = true }.buttonStyle(TextButtonStyle()).accessibilityIdentifier("cancelSession")
            }
            .padding(.horizontal, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        AreaLabel(area: session.activity.area)
                        Text(session.activity.title).font(.title.bold()).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    }
                    if !session.activity.steps.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(session.activity.steps.enumerated()), id: \.offset) { index, step in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(index + 1, format: .number).font(.time(.subheadline)).foregroundStyle(Palette.action)
                                    Text(step)
                                }
                            }
                        }
                    }
                    if !session.activity.doneWhen.isEmpty {
                        Label(session.activity.doneWhen, systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                }
                .padding(.horizontal, Metrics.margin).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            // Open sky for the sun.
            Color.clear.frame(minHeight: 60, idealHeight: 150, maxHeight: 150)
            VStack(spacing: 0) {
                Text(Phrase.countdown(left)).font(.system(size: typeSize.isAccessibilitySize ? 76 : 68, weight: .semibold, design: .rounded)).monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true)).lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityLabel("Time left").accessibilityValue(Phrase.spokenDuration(max(60, left))).accessibilityIdentifier("timeLeft")
                Text(session.status == .paused ? "Paused" : "left").foregroundStyle(Palette.secondary).accessibilityHidden(session.status != .paused)
            }
            .padding(.bottom, 20)
            controls.padding(.horizontal, Metrics.margin).padding(.bottom, 12)
        }
        .background {
            SessionHorizon(fraction: fraction, seed: UInt64(truncatingIfNeeded: session.day.number) &+ UInt64(session.plannedSeconds), lift: typeSize.isAccessibilitySize ? 360 : 318)
                // Steps once a second. Gliding between steps would redraw the whole scene 60 times a second for as long as the session lasts.
                .ignoresSafeArea()
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            if session.status == .paused {
                Button("Resume") { model.resumeSession() }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("resume")
            } else {
                Button("Pause") { model.pauseSession() }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("pause")
            }
            HStack(spacing: 10) {
                Button("Add 5 min") { model.extendSession() }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("addFive")
                Button("Finish") { model.finishSession() }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("finish")
            }
        }
    }
}

/// Two seconds if you want: one tap for what happened, one for whether it was worth it.
private struct ReviewView: View {
    @Environment(AppModel.self) private var model
    var session: SessionRecord
    @State private var outcome: Outcome?
    @State private var rating: WorthRating?
    @State private var minutes = 0
    @State private var note = ""
    @State private var photo: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var photoProblem = false
    @State private var isSaving = false
    @State private var showsMore = false
    @State private var editedMinutes = false

    private var tracked: Int { Int(session.accumulated.rounded()) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("How did it go?").font(.system(.largeTitle, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text(session.activity.title).font(.title3).foregroundStyle(Palette.secondary)
                    if session.clockAnomaly {
                        Label("Your phone’s clock changed during this session, so check the time below.", systemImage: "clock.badge.questionmark").font(.subheadline)
                    } else if session.endedWhileAway {
                        Text("That session ended while you were away. How much time should we log?").font(.subheadline)
                    }
                }
                AdaptiveRow(spacing: 8) {
                    ForEach(Outcome.allCases) { option in
                        ChoiceChip(title: option.title, isSelected: outcome == option, fills: true) { outcome = option }.accessibilityIdentifier("outcome.\(option.rawValue)")
                    }
                }
                if outcome != .skipped {
                    WorthPicker(rating: $rating)
                    MinuteStepper(title: "Time spent", minutes: Binding(get: { minutes }, set: { minutes = $0; editedMinutes = true }), range: 0...720, step: 1)
                }
                DisclosureGroup("Add a note or photo", isExpanded: $showsMore) {
                    VStack(alignment: .leading, spacing: 14) {
                        TextField("Note", text: $note, prompt: Text("What do you want to remember?"), axis: .vertical).lineLimit(2...5)
                            .padding(14).background(Palette.surface, in: .rect(cornerRadius: 14, style: .continuous))
                        let hasPhoto = photoData != nil
                        PhotosPicker(selection: $photo, matching: .images, preferredItemEncoding: .compatible) {
                            Label(hasPhoto ? "Photo added" : "Choose a photo", systemImage: hasPhoto ? "checkmark" : "photo")
                        }
                        .buttonStyle(QuietButtonStyle())
                        if photoProblem { Text("That photo couldn’t be loaded. You can still save.").font(.subheadline).foregroundStyle(Palette.secondary) }
                    }
                    .padding(.top, 12)
                }
                .tint(Palette.action)
            }
            .padding(Metrics.margin).padding(.top, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                Button("Save") {
                    guard let outcome, !isSaving else { return }
                    isSaving = true
                    // Seconds stay exact unless the person changed the minutes.
                    let seconds = editedMinutes ? minutes * 60 : tracked
                    Task { await model.confirmSession(session.id, outcome: outcome, seconds: seconds, rating: outcome == .skipped ? nil : rating, note: note, photo: photoData) }
                }
                .buttonStyle(PrimaryButtonStyle()).disabled(outcome == nil || isSaving).accessibilityIdentifier("saveReview")
                AdaptiveRow {
                    Button("Keep going 5 min") { model.extendSession() }.buttonStyle(TextButtonStyle())
                    Spacer()
                    Button("Don’t log") { model.cancelSession() }.buttonStyle(TextButtonStyle())
                }
            }
            .padding(.horizontal, Metrics.margin).padding(.vertical, 8).background(Palette.canvas)
        }
        .onAppear { minutes = Int((Double(tracked) / 60).rounded()); note = session.note }
        .onChange(of: photo) { _, item in
            Task {
                photoData = try? await item?.loadTransferable(type: Data.self)
                photoProblem = item != nil && photoData == nil
            }
        }
        .sensoryFeedback(.success, trigger: isSaving)
    }
}

/// Correct or delete something already saved.
struct SessionEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: UUID
    @State private var outcome = Outcome.done
    @State private var rating: WorthRating?
    @State private var minutes = 0
    @State private var note = ""
    @State private var confirmsDelete = false
    @State private var editedMinutes = false

    var body: some View {
        NavigationStack {
            JournalForm {
                if let session = model.workspace.sessions[id: id] {
                    Section {
                        Text(session.activity.title).font(.headline)
                        LabeledContent("Day", value: Phrase.mediumDate(session.day))
                        if session.isManual { LabeledContent("Added", value: String(localized: "By hand")) }
                    }
                    Section {
                        Picker("Outcome", selection: $outcome) { ForEach(Outcome.allCases) { Text($0.title).tag($0) } }
                        if outcome != .skipped {
                            MinuteStepper(title: "Time spent", minutes: Binding(get: { minutes }, set: { minutes = $0; editedMinutes = true }), range: 0...720, step: 1)
                            WorthPicker(rating: $rating)
                        }
                        TextField("Note", text: $note, prompt: Text("Note (optional)"), axis: .vertical).lineLimit(1...6).accessibilityIdentifier("sessionNote")
                    }
                    Section {
                        Button("Save as a memory") { model.sheet = .memory(nil, sessionID: id) }
                        Button("Delete entry", role: .destructive) { confirmsDelete = true }.destructive().accessibilityIdentifier("deleteEntry")
                    }
                }
            }
            .journalList().navigationTitle("Edit entry").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let exact = model.workspace.sessions[id: id]?.confirmedSeconds ?? 0
                        model.editSession(id, seconds: editedMinutes || exact == 0 ? minutes * 60 : exact, outcome: outcome, rating: outcome == .skipped ? nil : rating, note: note)
                        dismiss()
                    }
                    .accessibilityIdentifier("saveEntry")
                }
            }
            .alert("Delete this entry?", isPresented: $confirmsDelete) {
                Button("Delete", role: .destructive) { dismiss(); model.deleteSession(id) }
                Button("Keep it", role: .cancel) {}
            } message: { Text("Its minutes leave your totals, charts and skill path. Linked memories stay.") }
        }
        .onAppear {
            guard let session = model.workspace.sessions[id: id] else { return }
            outcome = session.outcome ?? .done
            rating = session.rating
            minutes = Int((Double(session.credit) / 60).rounded())
            note = session.note
        }
    }
}
