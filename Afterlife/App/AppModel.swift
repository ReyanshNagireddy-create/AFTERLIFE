import Foundation
import Observation
import SwiftUI

/// The single source of truth for the interface. It holds an immutable snapshot of the records,
/// changes it through `commit`, and writes the difference to storage in order.
@MainActor @Observable
final class AppModel {
    enum Phase: Equatable { case loading, ready, failed }

    struct Notice: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var canUndo = false
    }

    struct Problem: Identifiable, Equatable {
        let id = UUID()
        var title: String
        var message: String
    }

    private(set) var phase = Phase.loading
    private(set) var workspace: Workspace
    private(set) var today: LocalDay
    private(set) var damagedRecords = 0
    private(set) var isSample = false
    private(set) var reminderPermission = ReminderPermission.notAsked
    var notice: Notice?
    var problem: Problem?

    // Navigation
    var tab = AppTab.today
    var sheet: SheetRoute?
    var showsSession = false
    var experimentPath: [UUID] = []
    /// The day Weekly Replay opens on. `nil` when it's closed.
    var replayDay: LocalDay?
    var memoriesPlace = MemoriesPlace.sky
    var memoryPath: [UUID] = []
    /// Pages that are always dark, so the bar under them is too.
    var showsNight: Bool { tab == .today || tab == .memories && memoriesPlace == .sky && memoryPath.isEmpty }
    /// The star that was just added, so it can arrive once.
    var newestStar: UUID?
    /// Set while a just-saved star is finding its place on the session screen.
    var arrivingStar: UUID?
    var reviewDraft: ReviewDraft?
    /// The reminder question someone waved away.
    var hiddenCueQuestion: UUID?

    // Today
    var choices: TodayChoices
    private(set) var suggestion: RankedActivity?
    private(set) var suggestionRequest: SuggestionRequest?
    private var earlierSuggestions: [RankedActivity] = []
    var canGoBack: Bool { !earlierSuggestions.isEmpty }
    var shownThisRound: Set<String> = []

    @ObservationIgnored let services: Services
    @ObservationIgnored let screenTime: any ScreenTimeClient
    @ObservationIgnored private(set) var media: MediaStore
    @ObservationIgnored private var store: (any RecordStoring)?
    @ObservationIgnored private var writes: Task<Void, Never>?
    @ObservationIgnored private var sideEffects: Task<Void, Never>?
    @ObservationIgnored private var undoPoint: (before: Workspace, after: Workspace)?
    @ObservationIgnored private var setAside: (workspace: Workspace, store: (any RecordStoring)?, media: MediaStore, damaged: Int)?
    @ObservationIgnored private var pendingLink: URL?
    @ObservationIgnored private var opening: Task<Void, Never>?

    var clock: AppClock { services.clock }

    init(services: Services, screenTime: any ScreenTimeClient) {
        self.services = services
        self.screenTime = screenTime
        workspace = Workspace(now: services.clock.now)
        today = services.clock.today
        choices = TodayChoices(minutes: 15, energy: nil, place: .anywhere)
        media = MediaStore(root: services.mediaURL)
    }

    // MARK: Lifecycle

    /// Opens the records. Safe to call from a shortcut, a reminder button and the app at once: they
    /// all wait for the same work.
    func start() async {
        if phase == .ready { return }
        if let opening { await opening.value; return }
        let work = Task { await load() }
        opening = work
        await work.value
        opening = nil
    }

    private func load() async {
        phase = .loading
        do {
            try services.prepareDirectory()
            let open = services.openStore, url = services.storeURL
            let opened = try await Task.detached { try open(url) }.value
            store = opened
            let loaded = try await opened.load()
            damagedRecords = loaded.damaged
            if let existing = loaded.workspace {
                workspace = existing
            } else {
                workspace = Workspace(now: clock.now)
                #if DEBUG
                if let fixture = TestHooks.fixture { workspace = await SampleData.fixture(named: fixture, clock: clock, media: media) }
                #endif
                var changes = ChangeSet()
                var fresh = workspace
                changes = fresh.reconcile(against: Workspace(now: clock.now), now: clock.now)
                changes.profile.upserts = [workspace.profile]
                try await opened.apply(changes)
            }
            choices = TodayChoices(workspace.profile)
            #if DEBUG
            if let first = TestHooks.tab { tab = first }
            if TestHooks.environment["AFTERLIFE_INVITATION"] == "1" {
                sheet = .invitation(Challenge(createdAt: clock.now, modifiedAt: clock.now, title: "Seven evening walks", activity: "Walk for ten minutes after dinner", firstDay: today, lastDay: today + 6))
            }
            #endif
            phase = .ready
            await becomeActive()
            await media.removeOrphans(keeping: workspace.assets)
            if let link = pendingLink { pendingLink = nil; open_(link) }
        } catch {
            phase = .failed
        }
    }

    /// Called on launch, on return to the foreground and when the day changes.
    func becomeActive() async {
        guard phase == .ready else { return }
        let day = clock.today
        let now = clock.now
        let changedDay = day != today
        today = day
        settleSession()
        settleIntent()
        commit { ws in
            if ws.profile.lastOpenedDay != day {
                ws.profile.previousOpenedDay = ws.profile.lastOpenedDay
                ws.profile.lastOpenedDay = day
            }
            PlanRoller.roll(&ws, today: day, now: now)
            // Presentation history is only useful for a while.
            ws.suggestions.removeAll { day - $0.day > 90 }
            ws.expireAttention(today: day)
        }
        if suggestion == nil || changedDay || suggestionRequest?.dayPart != DayPart(now, in: clock.timeZone()) { refreshSuggestion() }
        reminderPermission = await services.notifications.permission()
        screenTime.refresh()
        await noteDeliveredReminders()
        scheduleSideEffects()
    }

    /// Waits until every change so far is on disk.
    func flush() async { await writes?.value }

    // MARK: Changes

    /// The only way records change. The screen updates at once; storage follows in order.
    @discardableResult
    func commit(undo label: String? = nil, _ change: (inout Workspace) -> Void) -> Bool {
        let before = workspace
        var next = before
        change(&next)
        let changes = next.reconcile(against: before, now: clock.now)
        guard !changes.isEmpty else { return false }
        workspace = next
        persist(changes)
        if let label {
            undoPoint = (before, next)
            notice = Notice(text: label, canUndo: true)
        }
        scheduleSideEffects()
        return true
    }

    func undo() {
        guard let point = undoPoint else { return }
        undoPoint = nil
        notice = nil
        commit { $0.undo(from: point.after, to: point.before) }
        refreshSuggestion()
    }

    private func persist(_ changes: ChangeSet) {
        guard let store else { return }
        let previous = writes
        writes = Task { [weak self] in
            await previous?.value
            do { try await store.apply(changes) } catch { await self?.recover(from: store) }
        }
    }

    /// A failed write means the screen is ahead of storage. Go back to what is really saved.
    private func recover(from failed: any RecordStoring) async {
        if let loaded = try? await failed.load(), let saved = loaded.workspace { workspace = saved }
        problem = Problem(title: String(localized: "That change wasn’t saved"),
                          message: String(localized: "Your phone may be low on storage. Free up some space, then try again. Everything saved earlier is still here."))
    }

    /// Closes whatever covers the tabs, then opens a sheet. Two can't be on screen at once.
    func go(to route: SheetRoute, tab next: AppTab? = nil) {
        let isCovered = replayDay != nil || sheet != nil
        replayDay = nil
        sheet = nil
        if let next { tab = next }
        Task {
            if isCovered { try? await Task.sleep(for: .milliseconds(600)) }
            sheet = route
        }
    }

    func say(_ text: String) { notice = Notice(text: text) }

    // MARK: Reminders and widget

    private func scheduleSideEffects() {
        guard !isSample, phase == .ready else { return }
        sideEffects?.cancel()
        sideEffects = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self, !self.isSample else { return }
            // Decide everything before waiting. The sample could open while reminders are being saved.
            let planned = ReminderPlanner.plan(self.workspace, now: self.clock.read(), timeZone: self.clock.timeZone())
            self.services.widget.publish(self.widgetSnapshot())
            await ReminderScheduler.reconcile(planned, with: self.services.notifications)
        }
    }

    /// Brings reminders up to date right away. Shortcuts and reminder buttons have only a moment.
    func syncReminders() async {
        guard !isSample, phase == .ready else { return }
        sideEffects?.cancel()
        let planned = ReminderPlanner.plan(workspace, now: clock.read(), timeZone: clock.timeZone())
        services.widget.publish(widgetSnapshot())
        await ReminderScheduler.reconcile(planned, with: services.notifications)
        reminderPermission = await services.notifications.permission()
    }

    func widgetSnapshot() -> WidgetSnapshot {
        let next = workspace.profile.widgetShowsPlan ? workspace.plan(on: today).first { $0.status == .planned } : nil
        return WidgetSnapshot(updatedAt: clock.now, nextTitle: next?.activity.title, nextMinutes: next?.activity.minutes,
                              minutesChoice: workspace.profile.defaultMinutes, dayNumber: today.number)
    }

    /// Asks once, and only after the person turns a reminder on.
    func allowReminders() async -> Bool {
        reminderPermission = await services.notifications.permission()
        if reminderPermission == .notAsked {
            _ = await services.notifications.request()
            reminderPermission = await services.notifications.permission()
        }
        return reminderPermission == .allowed
    }

    // MARK: Suggestions

    func refreshSuggestion() {
        let now = clock.now
        let request = SuggestionRequest(minutes: choices.minutes, energy: choices.energy, place: choices.place, now: now,
                                        day: today, dayPart: DayPart(now, in: clock.timeZone()))
        let last = workspace.suggestions.last { $0.feedback != nil }?.shownID
        var ranked = Recommender.rank(workspace, for: request, excluding: shownThisRound, previous: last)
        if ranked.isEmpty && !shownThisRound.isEmpty {
            // Everything eligible has been shown once, so start the round again.
            shownThisRound = []
            ranked = Recommender.rank(workspace, for: request, previous: last)
        }
        suggestionRequest = request
        suggestion = ranked.first
        record(ranked, request)
    }

    private func record(_ ranked: [RankedActivity], _ request: SuggestionRequest) {
        guard let top = ranked.first else { return }
        let event = SuggestionEvent(createdAt: request.now, modifiedAt: request.now, day: request.day, dayPart: request.dayPart,
                                    minutes: request.minutes, energy: request.energy, place: request.place,
                                    candidateIDs: ranked.prefix(12).map(\.id), shownID: top.id,
                                    strongestFactors: Array(top.strongestFactors.prefix(3)), modelVersion: Recommender.version)
        commit { ws in
            // Flicking through choices is one question, not five unanswered ones.
            if let last = ws.suggestions.last, last.feedback == nil, request.now.timeIntervalSince(last.createdAt) < 120 { ws.suggestions.removeLast() }
            ws.suggestions.append(event)
        }
    }

    /// Remembers what was on the card, so swiping back can bring it home.
    func leaveSuggestion() {
        guard let suggestion else { return }
        earlierSuggestions.append(suggestion)
        if earlierSuggestions.count > 12 { earlierSuggestions.removeFirst() }
    }

    /// Goes back one card. The earlier "another idea" is taken back too, so changing your mind teaches nothing.
    func previousIdea() {
        guard let earlier = earlierSuggestions.popLast() else { return }
        commit { ws in
            if let last = ws.suggestions.last, last.feedback == nil { ws.suggestions.removeLast() }
            if let index = ws.suggestions.lastIndex(where: { $0.shownID == earlier.id && $0.feedback == .another }) { ws.suggestions[index].feedback = nil }
        }
        shownThisRound.remove(earlier.id)
        suggestion = earlier
    }

    func forgetEarlierSuggestions() { earlierSuggestions = [] }

    func answerSuggestion(_ feedback: SuggestionFeedback) {
        guard let shown = suggestion else { return }
        commit { ws in
            guard let index = ws.suggestions.lastIndex(where: { $0.shownID == shown.id && $0.feedback == nil }) else { return }
            ws.suggestions[index].feedback = feedback
        }
    }

    // MARK: Sample workspace

    func enterSample() async {
        guard !isSample else { return }
        await flush()
        let folder = URL.temporaryDirectory.appending(path: "AfterlifeSample-\(UUID().uuidString)")
        let sampleMedia = MediaStore(root: folder.appending(path: "Media"))
        let sample = await SampleData.workspace(clock: clock, media: sampleMedia)
        setAside = (workspace, store, media, damagedRecords)
        isSample = true
        sideEffects?.cancel()
        workspace = sample
        store = nil
        media = sampleMedia
        damagedRecords = 0
        resetNavigation()
        refreshSuggestion()
    }

    /// Throws the sample away and returns to exactly what was there before.
    func exitSample() async {
        guard isSample, let real = setAside else { return }
        let folder = media.root.deletingLastPathComponent()
        workspace = real.workspace
        store = real.store
        media = real.media
        damagedRecords = real.damaged
        setAside = nil
        isSample = false
        try? FileManager.default.removeItem(at: folder)
        resetNavigation()
        refreshSuggestion()
        // Opening the sample may have interrupted an update to the real reminders and widget.
        scheduleSideEffects()
    }

    private func resetNavigation() {
        tab = .today
        sheet = nil
        showsSession = false
        experimentPath = []
        notice = nil
        undoPoint = nil
        shownThisRound = []
        earlierSuggestions = []
        replayDay = nil
        newestStar = nil
        choices = TodayChoices(workspace.profile)
    }

    // MARK: Backup and erase

    func makeBackup(includePhotos: Bool) async throws -> Data {
        await flush()
        var photos: [String: Data] = [:]
        if includePhotos {
            for asset in workspace.assets {
                for name in [asset.fileName, asset.thumbnailName] { photos[name] = await media.data(named: name) }
            }
        }
        let snapshot = workspace, reading = clock.read(), files = photos
        return try await Task.detached { try BackupCodec.encode(snapshot, photos: files, includePhotos: includePhotos, reading: reading) }.value
    }

    /// Replaces everything with the backup, or changes nothing if any step fails.
    func restore(_ file: BackupFile) async throws {
        guard let store, !isSample else { return }
        await flush()
        let files = Dictionary(file.attachments.map { ($0.name, $0.data) }, uniquingKeysWith: { first, _ in first })
        let incoming = file.workspace.droppingAssets { files[$0.fileName] == nil }
        try await media.swap(in: files) { try await store.replaceAll(with: incoming) }
        workspace = incoming
        damagedRecords = 0
        await services.notifications.removeAll()
        resetNavigation()
        await becomeActive()
        refreshSuggestion()
    }

    func eraseEverything() async -> Bool {
        guard let store, !isSample else { return false }
        await flush()
        do { try await store.eraseAll() } catch {
            problem = Problem(title: String(localized: "Nothing was erased"), message: String(localized: "Storage didn’t respond. Restart your phone and try again."))
            return false
        }
        // Deleted rows can linger inside a database file, so the file is emptied and reopened too.
        self.store = nil
        writes = nil
        let open = services.openStore, url = services.storeURL
        do {
            self.store = try await Task.detached {
                try RecordStore.destroyFile(at: url)
                return try open(url)
            }.value
        } catch { phase = .failed }
        await media.removeAll()
        await services.notifications.removeAll()
        await services.school.disconnect()
        services.widget.clear()
        screenTime.disconnect()
        ExportFolder.clear()
        if let name = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: name) }
        workspace = Workspace(now: clock.now)
        var changes = ChangeSet()
        changes.profile.upserts = [workspace.profile]
        persist(changes)
        await flush()
        resetNavigation()
        refreshSuggestion()
        return true
    }

    // MARK: Links

    func open(_ url: URL) {
        guard phase == .ready else { pendingLink = url; return }
        open_(url)
    }

    private func open_(_ url: URL) {
        if url.isFileURL { openInvitation(url); return }
        guard let link = DeepLink(url), workspace.profile.onboarding == .finished else { return }
        sheet = nil
        switch link {
        case .today(let minutes):
            tab = .today
            if let minutes { choices.minutes = minutes; shownThisRound = []; refreshSuggestion() }
        case .plan: tab = .today
        case .session(let id):
            tab = .today
            settleSession()
            if let session = workspace.sessions[id: id] {
                if session.status.isOpen { showsSession = true }
            } else {
                say(String(localized: "That session was deleted."))
            }
        case .experiment(let id):
            tab = .experiments
            if workspace.experiments[id: id] != nil { experimentPath = [id] } else { say(String(localized: "That experiment was deleted.")) }
        case .recap(let day):
            tab = .memories
            let start = day.weekStart(startingOn: workspace.profile.weekStart)
            if RecapEngine.make(workspace, span: .week, range: DayRange(start, start + 6)) != nil { sheet = .recap(.week, DayRange(start, start + 6)) }
            else { say(String(localized: "There’s nothing recorded for that week.")) }
        case .capsule(let id):
            tab = .memories
            if workspace.capsules[id: id] != nil { sheet = .capsule(id) } else { say(String(localized: "That note was deleted.")) }
        }
    }

    private func openInvitation(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= ChallengeFile.maxBytes else { throw ChallengeFile.Failure.tooLarge }
            let challenge = try ChallengeFile.read(try Data(contentsOf: url), today: today, now: clock.now)
            tab = .memories
            sheet = .invitation(challenge)
        } catch {
            problem = Problem(title: String(localized: "This invitation can’t be opened"), message: ChallengeFile.explain(error))
        }
    }
}

struct TodayChoices: Equatable {
    var minutes: Int
    var energy: EnergyLevel?
    var place: PlaceContext

    init(minutes: Int, energy: EnergyLevel?, place: PlaceContext) {
        self.minutes = minutes; self.energy = energy; self.place = place
    }

    init(_ profile: Profile) { self.init(minutes: profile.defaultMinutes, energy: profile.defaultEnergy, place: profile.defaultPlace) }
}

/// The four ways to look at what's been kept.
enum MemoriesPlace: String, CaseIterable, Identifiable {
    case sky, timeline, photos, recaps
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sky: String(localized: "Stars")
        case .timeline: String(localized: "Timeline")
        case .photos: String(localized: "Photos")
        case .recaps: String(localized: "Recaps")
        }
    }
}

/// Sheets that can be opened from more than one place.
enum SheetRoute: Identifiable, Equatable {
    case settings
    case reason
    case reflection(UUID?)
    case editSession(UUID)
    case logActivity
    case planItem(UUID?)
    case editPlan
    case activities
    case goal(UUID?)
    case memory(UUID?, sessionID: UUID?)
    case capsule(UUID?)
    case recap(RecapSpan, DayRange)
    case experimentSetup(String?)
    case challenge(UUID?)
    case invitation(Challenge)
    case startIntent
    case attention
    case shortcutGuide
    case sources
    case school
    case task(UUID?)
    case mirror

    /// A recap takes the whole screen. Everything else is a sheet.
    var fillsScreen: Bool { if case .recap = self { true } else { false } }

    var id: String {
        switch self {
        case .settings: "settings"
        case .reason: "reason"
        case .reflection(let id): "reflection" + (id?.uuidString ?? "")
        case .editSession(let id): "session" + id.uuidString
        case .logActivity: "log"
        case .planItem(let id): "plan" + (id?.uuidString ?? "")
        case .editPlan: "editPlan"
        case .activities: "activities"
        case .goal(let id): "goal" + (id?.uuidString ?? "")
        case .memory(let id, let session): "memory" + (id?.uuidString ?? "") + (session?.uuidString ?? "")
        case .capsule(let id): "capsule" + (id?.uuidString ?? "")
        case .recap(let span, let range): "recap" + span.rawValue + String(range.first.number)
        case .experimentSetup(let id): "experiment" + (id ?? "")
        case .challenge(let id): "challenge" + (id?.uuidString ?? "")
        case .invitation(let challenge): "invitation" + challenge.id.uuidString
        case .startIntent: "startIntent"
        case .attention: "attention"
        case .shortcutGuide: "shortcutGuide"
        case .sources: "sources"
        case .school: "school"
        case .task(let id): "task" + (id?.uuidString ?? "")
        case .mirror: "mirror"
        }
    }
}

extension ChallengeFile {
    static func explain(_ error: Error) -> String {
        switch error as? Failure {
        case .tooLarge: String(localized: "The file is larger than an invitation should be.")
        case .newerVersion: String(localized: "It was made with a newer version of Afterlife.")
        case .badTitle, .badActivity: String(localized: "Its text is missing, too long or contains hidden characters.")
        case .badDates: String(localized: "Its dates don’t make sense.")
        case .ended: String(localized: "This challenge has already ended.")
        case .unreadable, .none: String(localized: "The file isn’t a valid Afterlife invitation.")
        }
    }
}

/// Temporary files made for sharing. Emptied after every share, cancel and erase.
enum ExportFolder {
    static var url: URL { URL.temporaryDirectory.appending(path: "AfterlifeExports") }

    static func file(named name: String) throws -> URL {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        return url.appending(path: name)
    }

    static func clear() { try? FileManager.default.removeItem(at: url) }
}
