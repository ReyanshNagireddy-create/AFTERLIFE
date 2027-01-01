import AppIntents
import Foundation

/// Two questions, then it starts. Canceling either one stops the shortcut and saves nothing.
struct StartIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Intent"
    static let description = IntentDescription("Say what you’re here for and for how long. Afterlife reminds you when the time is up.", categoryName: "Plans")
    static let openAppWhenRun = false
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @Parameter(title: "What are you here for?", requestValueDialog: "What are you here for?") var purpose: PurposeEntity?
    @Parameter(title: "How long?", requestValueDialog: "How long?") var length: LengthEntity?
    @Parameter(title: "Custom minutes", inclusiveRange: (1, 180), requestValueDialog: "How many minutes, from 1 to 180?") var customMinutes: Int?
    @Parameter(title: "App name") var app: AliasEntity?
    @Parameter(title: "If a plan is running") var ifBusy: BusyChoice?

    static var parameterSummary: some ParameterSummary {
        Summary("Start a plan for \(\.$purpose) lasting \(\.$length)") {
            \.$customMinutes
            \.$app
            \.$ifBusy
        }
    }

    /// Returns without a message on purpose. Shortcuts holds a message on screen until it's tapped,
    /// which would put one more tap between the answer and the app the shortcut opens next.
    @MainActor func perform() async throws -> some IntentResult {
        let model = try await AppRuntime.ready()
        model.settleIntent()
        // The running plan comes first: there's no point asking two questions if it's being kept.
        // One whose time is up can't be kept, so it isn't asked about.
        if let running = model.workspace.activeIntent, IntentEngine.remaining(running, at: model.clock.read()) > 0 {
            let name = model.attention.purposeTitle(running.purposeID)
            var choice = ifBusy
            if choice == nil { choice = try await $ifBusy.requestDisambiguation(among: [.replace, .keep], dialog: "You already have a plan running: \(name).") }
            if choice == .keep { return .result() }
        }
        let settings = model.attention
        var reason = purpose
        if reason == nil { reason = try await $purpose.requestDisambiguation(among: settings.visiblePurposes.map(PurposeEntity.init), dialog: "What are you here for?") }
        var time = length
        if time == nil { time = try await $length.requestDisambiguation(among: settings.durations.map(LengthEntity.init) + [LengthEntity(id: LengthEntity.custom)], dialog: await IntentSpeech.howLong(model)) }
        guard let reason, let time else { throw $purpose.needsValueError() }
        var minutes = time.id
        if minutes == LengthEntity.custom {
            var typed = customMinutes
            if typed == nil { typed = try await $customMinutes.requestValue("How many minutes, from 1 to 180?") }
            guard let typed, AttentionSettings.durationRange.contains(typed) else { throw $customMinutes.needsValueError("Choose a whole number from 1 to 180.") }
            minutes = typed
        }
        // Someone may have finished or started a plan while the questions were open.
        await model.startIntent(.init(purposeID: reason.id, minutes: minutes, aliasID: app?.id, entry: .shortcut))
        return .result()
    }
}

/// The starred pairing, with no questions at all.
struct RepeatFavorite: AppIntent {
    static let title: LocalizedStringResource = "Start Favorite Plan"
    static let description = IntentDescription("Starts the reason and length you starred in Afterlife, with no questions.", categoryName: "Plans")
    static let openAppWhenRun = false

    struct NothingStarred: LocalizedError {
        var errorDescription: String? { String(localized: "You haven’t starred a plan yet. You can in Afterlife, on the start screen.") }
    }

    @MainActor func perform() async throws -> some IntentResult {
        let model = try await AppRuntime.ready()
        model.settleIntent()
        guard let favorite = model.attention.favorite else { throw NothingStarred() }
        // Starting it again seconds later is a double run, not a second plan.
        if let running = model.workspace.activeIntent, running.entry == .favorite, model.clock.now.timeIntervalSince(running.startedAt) < 5 { return .result() }
        await model.startIntent(.init(purposeID: favorite.purposeID, minutes: favorite.minutes, aliasID: favorite.aliasID, entry: .favorite))
        return .result()
    }
}

struct FinishIntentPlan: AppIntent {
    static let title: LocalizedStringResource = "Finish Plan"
    static let description = IntentDescription("Marks the running plan as done.", categoryName: "Plans")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await AppRuntime.ready()
        model.settleIntent()
        guard model.workspace.activeIntent != nil else { return .result(dialog: "No plan is running.") }
        await model.finishIntent(as: .done, source: .shortcut)
        return .result(dialog: "Done.")
    }
}

struct ExtendIntentPlan: AppIntent {
    static let title: LocalizedStringResource = "Add 5 Minutes"
    static let description = IntentDescription("Moves the running plan’s deadline by five minutes.", categoryName: "Plans")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await AppRuntime.ready()
        model.settleIntent()
        guard model.workspace.activeIntent != nil else { return .result(dialog: "No plan is running.") }
        await model.extendIntent(source: .shortcut)
        guard let plan = model.workspace.activeIntent else { return .result(dialog: "No plan is running.") }
        return .result(dialog: "Now until \(Phrase.time(of: plan.deadline)).")
    }
}

/// For the "app is opened" automation. Says nothing and opens nothing.
struct AppOpenedSignal: AppIntent {
    static let title: LocalizedStringResource = "Note App Opened"
    static let description = IntentDescription("Use in an automation that runs when an app is opened. Afterlife saves only the name you gave it and the time.", categoryName: "Signals")
    static let openAppWhenRun = false
    @Parameter(title: "App name") var app: AliasEntity
    static var parameterSummary: some ParameterSummary { Summary("Note that \(\.$app) was opened") }

    @MainActor func perform() async throws -> some IntentResult {
        await (try AppRuntime.ready()).recordSignal(.appOpened, aliasID: app.id)
        return .result()
    }
}

/// For the "app is closed" automation.
struct AppClosedSignal: AppIntent {
    static let title: LocalizedStringResource = "Note App Closed"
    static let description = IntentDescription("Use in an automation that runs when an app is closed or you switch away. Afterlife saves only the name you gave it and the time.", categoryName: "Signals")
    static let openAppWhenRun = false
    @Parameter(title: "App name") var app: AliasEntity
    static var parameterSummary: some ParameterSummary { Summary("Note that \(\.$app) was closed") }

    @MainActor func perform() async throws -> some IntentResult {
        await (try AppRuntime.ready()).recordSignal(.appClosed, aliasID: app.id)
        return .result()
    }
}

enum IntentSpeech {
    /// The question also says when nothing will ring, while there's still time to choose around it.
    @MainActor static func howLong(_ model: AppModel) async -> IntentDialog {
        guard model.attention.cue != .off else { return "How long?" }
        return switch await model.services.notifications.permission() {
        case .allowed: "How long?"
        case .notAsked: "How long? Nothing will ring until you open Afterlife and allow reminders."
        case .denied: "How long? Notifications are off for Afterlife, so nothing will ring."
        }
    }
}

extension Phrase {
    /// A clock time in the phone's own zone.
    static func time(of date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

struct AfterlifeShortcuts: AppShortcutsProvider {
    static let shortcutTileColor = ShortcutTileColor.navy
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartIntent(), phrases: ["Start a plan in \(.applicationName)", "Start \(.applicationName) Intent"], shortTitle: "Start a plan", systemImageName: "scope")
        AppShortcut(intent: RepeatFavorite(), phrases: ["Start my favorite in \(.applicationName)"], shortTitle: "Favorite plan", systemImageName: "star")
        AppShortcut(intent: FinishIntentPlan(), phrases: ["I’m done in \(.applicationName)"], shortTitle: "Done", systemImageName: "checkmark")
        AppShortcut(intent: ExtendIntentPlan(), phrases: ["Five more minutes in \(.applicationName)"], shortTitle: "Add 5 minutes", systemImageName: "plus")
    }
}
