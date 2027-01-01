import AppIntents
import SwiftUI

/// Two recipes to build by hand in Shortcuts. Afterlife can't add either one itself, and says so.
struct ShortcutGuide: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        JournalList {
            Section {
                Text("Make a Home Screen icon that asks what you’re there for, starts your plan, then opens the app. You build it once in Apple’s Shortcuts app, in about two minutes. Afterlife can’t add it for you.").foregroundStyle(Palette.secondary)
                ShortcutsLink().shortcutsLinkStyle(.automatic).frame(maxWidth: .infinity)
            }
            if model.reminderPermission == .notAsked {
                Section {
                    Button("Allow reminders") { Task { await model.allowPlanReminder() } }.accessibilityIdentifier("allowReminders")
                } footer: { Text("A shortcut can’t ask iOS for permission, so allow it here first. Without it, plans still run but nothing rings.") }
            }
            steps("Open an app with a plan", [
                "In Shortcuts, tap + to make a new shortcut.",
                "Add the action “Start Intent” from Afterlife. Leave both questions empty, so it asks each time.",
                "Add the action “Open App” under it and choose the app.",
                "Name it, then use Share, Add to Home Screen.",
                "Tap the new icon. Pick a reason, pick a length, and the app opens with your plan running."
            ], footer: "Canceling either question stops the shortcut. No plan starts and no reminder is set. You can move the original app off your Home Screen so the new icon is the one you reach for.")
            steps("Choose your own menu instead", [
                "Add “Choose from Menu” with the reasons you want.",
                "Under each one, add “Start Intent” with that reason and a length filled in.",
                "After the menu ends, add “Open App”."
            ], footer: "To change the choices later, edit the shortcut. If you use the first recipe, the choices come from Afterlife, so you change them under Plans and reminders, Reasons.")
            Section {
                Toggle("I’ve set this up", isOn: Binding(get: { model.attention.automationOn }, set: { on in model.changeAttention { $0.automationOn = on } })).accessibilityIdentifier("automationOn")
                ForEach(Array(automation.enumerated()), id: \.offset) { index, text in step(index + 1, text) }
            } header: { Text("Optional: rough open and close times") } footer: {
                Text("Times from signals are close, not exact, and are always marked ≈. Shortcuts can miss one, send it twice, or count Control Center as leaving. Afterlife only writes down the signal. It never reopens or closes an app, and it can’t see anything you do inside one.")
            }
        }
        .journalList().navigationTitle("Start from the Home Screen").navigationBarTitleDisplayMode(.inline)
    }

    private var automation: [LocalizedStringKey] {
        ["Add the app’s name under Plans and reminders, App names.",
         "In Shortcuts, make an automation with the App trigger. Choose the app, and “Is Opened”.",
         "Set it to run without asking, and add the action “Note App Opened” with the same name.",
         "Make a second automation for “Is Closed” with the action “Note App Closed”."]
    }

    private func steps(_ title: LocalizedStringKey, _ list: [LocalizedStringKey], footer: LocalizedStringKey) -> some View {
        Section { ForEach(Array(list.enumerated()), id: \.offset) { index, text in step(index + 1, text) } } header: { Text(title) } footer: { Text(footer) }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(number, format: .number).font(.time(.body, weight: .semibold)).foregroundStyle(Palette.action).frame(width: 18)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
