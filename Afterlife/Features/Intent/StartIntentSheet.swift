import SwiftUI

/// Two choices and one button. Closes as soon as the reminder is set.
struct StartIntentSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var purposeID = PurposeOption.reply
    @State private var minutes = 5
    @State private var isCustom = false
    @State private var note = ""
    @State private var aliasID: UUID?
    @State private var cue = CueKind.bell
    @State private var isLoaded = false
    @State private var isStarting = false
    @State private var asksToReplace = false

    var body: some View {
        let settings = model.attention
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Menu {
                        Picker("What are you here for?", selection: $purposeID) { ForEach(settings.visiblePurposes) { Label($0.title, systemImage: PurposeOption.symbol($0.id)).tag($0.id) } }
                    } label: { row("What are you here for?", value: settings.purposeTitle(purposeID), symbol: PurposeOption.symbol(purposeID)) }
                        .accessibilityIdentifier("purposeMenu")
                    if purposeID == PurposeOption.other {
                        TextField("In your own words", text: $note, prompt: Text("In your own words (optional)")).padding(.horizontal, 18).frame(minHeight: 52).background(Palette.control, in: .rect(cornerRadius: 18, style: .continuous)).accessibilityIdentifier("purposeNote")
                    }
                    Menu {
                        ForEach(settings.durations, id: \.self) { value in Button { minutes = value; isCustom = false } label: { if minutes == value && !isCustom { Label(Phrase.minutes(value), systemImage: "checkmark") } else { Text(Phrase.minutes(value)) } } }
                        Button("Custom…") { isCustom = true }
                    } label: { row("How long?", value: Phrase.minutes(minutes), symbol: "clock") }
                        .accessibilityIdentifier("lengthMenu")
                    if isCustom {
                        ValueStepper(title: "Minutes", shown: minutes.formatted(), value: $minutes, range: AttentionSettings.durationRange, step: 1).padding(.horizontal, 18).padding(.vertical, 6)
                    }
                    HStack(spacing: 10) {
                        Menu {
                            Picker("Reminder", selection: $cue) { ForEach(CueKind.explicit) { Label($0.title, systemImage: $0.symbol).tag($0) } }
                        } label: {
                            Image(systemName: cue.symbol).font(.body.weight(.semibold)).foregroundStyle(Palette.ink).frame(width: 54, height: 54).background(Palette.control, in: .circle)
                        }
                        .accessibilityLabel("Reminder for this plan").accessibilityValue(cue.title).accessibilityIdentifier("cueMenu")
                        Button("Start") { start() }.buttonStyle(PrimaryButtonStyle()).disabled(isStarting).accessibilityIdentifier("startPlan")
                    }
                    .padding(.top, 4)
                    Text(footnote).font(.footnote).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                    if !model.workspace.aliases.isEmpty {
                        HStack(spacing: 0) {
                            Text("Which app? Optional.").font(.subheadline).foregroundStyle(Palette.secondary).accessibilityHidden(true)
                            Spacer(minLength: 8)
                            Picker("App", selection: $aliasID) {
                                Text("Not said").tag(UUID?.none)
                                ForEach(model.workspace.aliases) { Text($0.name).tag(UUID?.some($0.id)) }
                            }
                            .pickerStyle(.menu).tint(Palette.action)
                        }
                        .frame(minHeight: 44)
                    }
                }
                .padding(.horizontal, Metrics.margin).padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("Before you open an app").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(height), .large])
        .sensoryFeedback(Touch.begin, trigger: isStarting) { _, now in now }
        .confirmationDialog("You already have a plan running", isPresented: $asksToReplace, titleVisibility: .visible) {
            Button("Replace it") { begin() }
            Button("Keep it") { dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Replacing closes the first plan and its reminder.") }
        .onAppear {
            guard !isLoaded else { return }
            isLoaded = true
            purposeID = settings.lastPurposeID.flatMap { last in settings.visiblePurposes.first { $0.id == last }?.id } ?? settings.visiblePurposes.first?.id ?? PurposeOption.other
            minutes = settings.lastMinutes ?? 5
            isCustom = !settings.durations.contains(minutes)
            cue = settings.cue
        }
    }

    /// Just tall enough for what's shown, so the thumb reaches Start without moving.
    private var height: CGFloat { 334 + (isCustom ? 68 : 0) + (purposeID == PurposeOption.other ? 64 : 0) + (model.workspace.aliases.isEmpty ? 0 : 56) }

    private var footnote: String {
        if cue == .off { return String(localized: "The time shows in Afterlife only.") }
        if model.reminderPermission == .denied { return String(localized: "Notifications are off for Afterlife, so the time only shows in the app. You can turn them on in Settings.") }
        if model.wouldBeSilent(minutes: minutes, cue: cue) { return String(localized: "It’ll be quiet hours by then, so the reminder has no sound.") }
        if model.reminderPermission == .notAsked { return String(localized: "iOS will ask if Afterlife can send you this reminder.") }
        return cue.detail
    }

    private func row(_ title: LocalizedStringKey, value: String, symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.body.weight(.medium)).foregroundStyle(Palette.action).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.footnote).foregroundStyle(Palette.secondary)
                Text(value).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(Palette.secondary).accessibilityHidden(true)
        }
        .padding(.horizontal, 18).padding(.vertical, 10).frame(minHeight: 62).background(Palette.control, in: .rect(cornerRadius: 20, style: .continuous)).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func start() { if model.workspace.activeIntent != nil { asksToReplace = true } else { begin() } }

    private func begin() {
        guard !isStarting else { return }
        isStarting = true
        let request = AppModel.IntentRequest(purposeID: purposeID, note: purposeID == PurposeOption.other ? note : "", minutes: minutes, aliasID: aliasID, entry: .app,
                                            // Only a changed choice is passed on, so a running experiment still decides the rest.
                                            cue: cue == model.attention.cue ? nil : cue)
        Task {
            // Asked here, once, because this is the moment a reminder is wanted.
            if cue != .off, !model.isSample, model.reminderPermission == .notAsked { _ = await model.allowReminders() }
            await model.startIntent(request)
            dismiss()
        }
    }
}
