import SwiftUI

/// "What my phone knows": every source, what it gives, how sure it is, and how to stop it.
struct SourcesView: View {
    @Environment(AppModel.self) private var model
    @State private var removing: ConsentScope?

    var body: some View {
        let ws = model.workspace, settings = model.attention
        JournalForm {
            Section {
                source("Your plans", symbol: "scope", state: ws.intents.isEmpty ? "None yet" : "On", last: ws.intents.last?.startedAt,
                       gives: "The reason, planned minutes, extra time, and when you answered.", sure: "Exact to the second, from your own taps.")
                Button("Delete plans and their history", role: .destructive) { removing = .intent }.destructive().disabled(ws.intents.isEmpty)
            }
            Section {
                source("App signals", symbol: "antenna.radiowaves.left.and.right", state: settings.automationOn ? "On" : "Off", last: ws.events.last { $0.scope == .automation }?.occurredAt,
                       gives: "That a shortcut ran when you opened or left an app you named.", sure: "Close, not exact. Some may be missing.")
                if settings.automationOn { Button("Turn off") { model.changeAttention { $0.automationOn = false } } }
                Button("Delete signals", role: .destructive) { removing = .automation }.destructive().disabled(!ws.events.contains { $0.scope == .automation })
            } footer: { Text("Turning this off here stops new signals from being saved. Delete the automations in Shortcuts to stop them running.") }
            Section {
                source("Schoolwork", symbol: "graduationcap", state: schoolState, last: settings.school.lastSuccess ?? ws.tasks.map(\.modifiedAt).max(),
                       gives: "Titles, classes, deadlines, when you worked, and when you turned things in.", sure: "Your own entries are as exact as you make them. Classroom gives exact turn-in times.")
                if let problem = settings.school.lastProblem, !problem.isEmpty { Label(problem, systemImage: "exclamationmark.circle").font(.subheadline) }
                if !settings.school.unfinishedCourses.isEmpty { Text("Some classes couldn’t be read last time, so their work may be out of date.").font(.subheadline).foregroundStyle(Palette.secondary) }
                if settings.schoolOn, settings.school.status != .off { Button("Disconnect Classroom") { Task { await model.disconnectSchool() } } }
                Button("Delete schoolwork", role: .destructive) { removing = .school }.destructive().disabled(ws.tasks.isEmpty)
            }
            Section {
                source("Reminder ratings", symbol: "bell", state: settings.learns ? "Learning" : "Not learning", last: ws.intents.compactMap(\.ratedAt).max(),
                       gives: "Whether you called a reminder helpful.", sure: "Your own answers. Silence is never counted as an answer.")
                Button("Delete ratings", role: .destructive) { removing = .learning }.destructive().disabled(!ws.intents.contains { $0.ratedAt != nil })
            }
            Section {
                source("Screen Time", symbol: "hourglass", state: screenTimeState, last: nil, gives: "Drawn by iOS in its own window under Insights.", sure: "Afterlife can’t read, save, export or learn from it.")
            }
            Section {
                Picker("Keep for", selection: Binding(get: { settings.retentionDays }, set: { days in model.changeAttention { $0.retentionDays = days }; model.commit { $0.expireAttention(today: model.today) } })) {
                    ForEach(AttentionSettings.retentionChoices, id: \.self) { Text(Phrase.days($0)).tag($0) }
                }
                .accessibilityIdentifier("retention")
            } footer: { Text("Older plans, signals and schoolwork are deleted, and every number is worked out again without them. There’s no single “screen time total” here, because these sources measure different things.") }
        }
        .journalList().navigationTitle("What my phone knows").navigationBarTitleDisplayMode(.inline)
        .alert("Delete these records?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { scope in
            Button("Delete", role: .destructive) { if scope == .school { Task { await model.deleteSchool() } } else { model.deleteAttention(scope) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("They leave your replay and report too. This can’t be undone.") }
    }

    private var schoolState: String {
        switch model.attention.school.status {
        case .connected: String(localized: "Classroom connected")
        case .expired: String(localized: "Sign-in expired")
        case .blocked: String(localized: "Not allowed by your school")
        case .offline: String(localized: "Offline")
        case .failed: String(localized: "Needs attention")
        case .off: model.workspace.tasks.isEmpty ? String(localized: "Off") : String(localized: "Entered by you")
        }
    }

    private var screenTimeState: String {
        switch model.screenTime.status {
        case .approved: String(localized: "On")
        case .notInBuild: String(localized: "Not in this version")
        default: String(localized: "Off")
        }
    }

    private func source(_ title: LocalizedStringKey, symbol: String, state: String, last: Date?, gives: LocalizedStringKey, sure: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            AdaptiveRow(alignment: .firstTextBaseline) {
                Label { Text(title).font(.headline) } icon: { Image(systemName: symbol).foregroundStyle(Palette.action) }
                Spacer(minLength: 0)
                Text(state).font(.subheadline).foregroundStyle(Palette.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(gives)
                Text(sure).foregroundStyle(Palette.secondary)
                if let last { Text("Last: \(last.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(Palette.secondary) }
            }
            .font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    private func source(_ title: LocalizedStringKey, symbol: String, state: LocalizedStringResource, last: Date?, gives: LocalizedStringKey, sure: LocalizedStringKey) -> some View {
        source(title, symbol: symbol, state: String(localized: state), last: last, gives: gives, sure: sure)
    }
}
