import Foundation
import SwiftData
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("Persistence") struct PersistenceTests {
    func filled() async -> (Workspace, MediaStore, TestClock) {
        let time = TestClock()
        let media = MediaStore(root: scratchFolder().appending(path: "Media"))
        var ws = await SampleData.build(clock: time.clock, media: media, days: 28, perDay: 1...2, withArt: true)
        ws.weekNotes = [WeekNote(weekStart: fixtureDay - 2, now: time.now.wall)]
        ws.challenges = [Challenge(createdAt: time.now.wall, modifiedAt: time.now.wall, title: "Walks", activity: "Walk", firstDay: fixtureDay, lastDay: fixtureDay + 6)]
        ws.scenarios = [SavedScenario(createdAt: time.now.wall, modifiedAt: time.now.wall, goalID: ws.goals[0].id, name: "More", plan: ScenarioPlan(minutes: 30, sessionsPerWeek: 4, followThrough: 0.75, startDay: fixtureDay, weeks: 12))]
        return (ws, media, time)
    }
    func photos(_ ws: Workspace, _ media: MediaStore) async -> [String: Data] {
        var files: [String: Data] = [:]
        for name in await media.fileNames() { files[name] = await media.data(named: name) }
        return files
    }
    func sorted(_ ws: Workspace) -> Workspace {
        // Every list, because a store gives rows back in no particular order.
        var c = ws
        c.goals.sort { $0.recordKey < $1.recordKey }
        c.activities.sort { $0.recordKey < $1.recordKey }
        c.plan.sort { $0.recordKey < $1.recordKey }
        c.series.sort { $0.recordKey < $1.recordKey }
        c.sessions.sort { $0.recordKey < $1.recordKey }
        c.reflections.sort { $0.recordKey < $1.recordKey }
        c.suggestions.sort { $0.recordKey < $1.recordKey }
        c.experiments.sort { $0.recordKey < $1.recordKey }
        c.assignments.sort { $0.recordKey < $1.recordKey }
        c.observations.sort { $0.recordKey < $1.recordKey }
        c.memories.sort { $0.recordKey < $1.recordKey }
        c.assets.sort { $0.recordKey < $1.recordKey }
        c.capsules.sort { $0.recordKey < $1.recordKey }
        c.weekNotes.sort { $0.recordKey < $1.recordKey }
        c.milestones.sort { $0.recordKey < $1.recordKey }
        c.scenarios.sort { $0.recordKey < $1.recordKey }
        c.challenges.sort { $0.recordKey < $1.recordKey }
        c.aliases.sort { $0.recordKey < $1.recordKey }
        c.intents.sort { $0.recordKey < $1.recordKey }
        c.events.sort { $0.recordKey < $1.recordKey }
        c.tasks.sort { $0.recordKey < $1.recordKey }
        c.workBlocks.sort { $0.recordKey < $1.recordKey }
        c.routines.sort { $0.recordKey < $1.recordKey }
        return c
    }

    @Test func everythingSurvivesReopening() async throws {
        let (ws, _, _) = await filled()
        let url = scratchFolder().appending(path: "a.store")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do { let store = try RecordStore.open(at: url); try await store.replaceAll(with: ws) }
        let loaded = try await RecordStore.open(at: url).load()
        #expect(loaded.damaged == 0)
        #expect(sorted(try #require(loaded.workspace)) == sorted(ws))
    }

    /// Builds a store with the first released schema, then opens it with today's.
    @Test func theFirstSchemaMigrates() async throws {
        let (ws, _, _) = await filled()
        let url = scratchFolder().appending(path: "v1.store")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try autoreleasepool {
            let schema = Schema(versionedSchema: AfterlifeSchemaV1.self)
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration("Afterlife", schema: schema, url: url, cloudKitDatabase: .none))
            let context = ModelContext(container)
            let encoder = JSONEncoder()
            context.insert(ProfileRow(key: ws.profile.recordKey, createdAt: ws.profile.createdAt, payload: try encoder.encode(ws.profile)))
            for session in ws.sessions { context.insert(SessionRow(key: session.recordKey, createdAt: session.createdAt, payload: try encoder.encode(session))) }
            for memory in ws.memories { context.insert(MemoryRow(key: memory.recordKey, createdAt: memory.createdAt, payload: try encoder.encode(memory))) }
            try context.save()
        }
        let store = try RecordStore.open(at: url)
        let loaded = try #require(try await store.load().workspace)
        #expect(loaded.sessions.count == ws.sessions.count && loaded.memories.count == ws.memories.count && loaded.profile == ws.profile)
        var changes = ChangeSet()
        changes.weekNotes.upserts = ws.weekNotes
        try await store.apply(changes)
        #expect(try await store.load().workspace?.weekNotes.count == 1)
    }

    @Test func aDamagedRecordIsCountedNotLost() async throws {
        let url = scratchFolder().appending(path: "d.store")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let store = try RecordStore.open(at: url)
        var ws = Workspace(now: .now)
        ws.sessions = [logged(day: fixtureDay)]
        try await store.replaceAll(with: ws)
        try await store.insertDamagedSession()
        let loaded = try await store.load()
        #expect(loaded.damaged == 1 && loaded.workspace?.sessions.count == 1)
        #expect(try await RecordStore.open(at: url).load().damaged == 1)
    }

    @Test func savingTheSameSessionTwiceKeepsOne() async throws {
        let store = try RecordStore.open(at: nil)
        let session = logged(day: fixtureDay)
        var changes = ChangeSet()
        changes.profile.upserts = [Profile(now: .now)]
        changes.sessions.upserts = [session]
        try await store.apply(changes)
        try await store.apply(changes)
        #expect(try await store.load().workspace?.sessions.count == 1)
    }

    // MARK: Backup

    @Test func backupsRoundTrip() async throws {
        let (ws, media, time) = await filled()
        let files = await photos(ws, media)
        #expect(files.count == ws.assets.count * 2 && !files.isEmpty)
        let file = try BackupCodec.decode(BackupCodec.encode(ws, photos: files, includePhotos: true, reading: time.now))
        #expect(file.workspace == ws)
        #expect(Dictionary(uniqueKeysWithValues: file.attachments.map { ($0.name, $0.data) }) == files)
        let light = try BackupCodec.decode(BackupCodec.encode(ws, photos: files, includePhotos: false, reading: time.now))
        #expect(light.attachments.isEmpty && light.workspace.assets.isEmpty && light.workspace.memories.count == ws.memories.count)
        #expect(BackupCodec.preview(file, current: ws).alreadyHere == ws.goals.count + ws.sessions.count + ws.memories.count + ws.experiments.count)
    }

    @Test func badBackupsAreRefused() async throws {
        let (ws, media, time) = await filled()
        let files = await photos(ws, media)
        func fails(_ error: BackupError, _ change: (inout BackupFile) -> Void) throws {
            var file = try BackupCodec.decode(BackupCodec.encode(ws, photos: files, includePhotos: true, reading: time.now))
            change(&file)
            let data = try JSONEncoder().encode(file)
            #expect(throws: error) { try BackupCodec.decode(data) }
        }
        #expect(throws: BackupError.notABackup) { try BackupCodec.decode(Data("{}".utf8)) }
        #expect(throws: BackupError.tooLarge) { try BackupCodec.decode(Data(count: BackupCodec.maxBytes + 1)) }
        #expect(throws: BackupError.damaged) { try BackupCodec.decode(Data(#"{"format":"afterlife.backup","version":1}"#.utf8)) }
        try fails(.newerVersion(9)) { $0.version = 9 }
        try fails(.duplicates(2)) { $0.workspace.sessions.append($0.workspace.sessions[0]) }
        try fails(.invalidValues) { $0.workspace.sessions[0].confirmedSeconds = -5 }
        try fails(.invalidValues) { $0.workspace.goals[0].minutes = 99_999 }
        try fails(.invalidValues) { $0.workspace.memories[0].note = String(repeating: "x", count: 30_000) }
        try fails(.unsafeFile) { $0.workspace.assets[0].fileName = "../../Library/evil.jpg" }
        try fails(.unsafeFile) { $0.attachments[0].name = "../x.jpg" }
        try fails(.unsafeFile) { $0.attachments[0].data = Data("tampered".utf8) }
    }

    @Test @MainActor func restoringReplacesEverythingAndRelaunchAgrees() async throws {
        let (ws, media, time) = await filled()
        let file = try BackupCodec.decode(BackupCodec.encode(ws, photos: await photos(ws, media), includePhotos: true, reading: time.now))
        let folder = scratchFolder(), model = await makeModel(time, folder: folder)
        model.logManually(activity("Replaced"), day: fixtureDay, minuteOfDay: nil, seconds: 60, outcome: .done, rating: nil, note: "")
        try await model.restore(file)
        await model.flush()
        #expect(!model.workspace.sessions.contains { $0.activity.title == "Replaced" })
        #expect(await model.media.fileNames().count == ws.assets.count * 2)
        let back = await makeModel(time, folder: folder)
        #expect(Set(back.workspace.sessions.map(\.id)) == Set(ws.sessions.map(\.id)) && back.workspace.memories.count == ws.memories.count)
    }

    @Test @MainActor func aFailedRestoreChangesNothing() async throws {
        let (ws, media, time) = await filled()
        let file = try BackupCodec.decode(BackupCodec.encode(ws, photos: await photos(ws, media), includePhotos: true, reading: time.now))
        let box = StoreBox()
        let folder = scratchFolder()
        let model = await makeModel(time, folder: folder, open: { let store = FragileStore(try RecordStore.open(at: $0)); box.store = store; return store })
        _ = await model.saveMemory(nil, day: fixtureDay, title: "Mine", note: "", photo: .replace(taggedPhoto(width: 300, height: 200)), goalID: nil, sessionID: nil)
        await model.flush()
        let before = model.workspace, names = await model.media.fileNames()
        await box.store?.breakReplace(true)
        await #expect(throws: FragileStore.Broken.self) { try await model.restore(file) }
        #expect(model.workspace == before)
        let after = await model.media.fileNames()
        #expect(after == names && names.count == 2)
        #expect(try await box.store?.load().workspace?.memories.map(\.title) == ["Mine"])
        let siblings = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(!siblings.contains { $0.hasPrefix("Media-") })
    }

    @Test @MainActor func aFailedSaveReturnsToWhatIsStored() async throws {
        let box = StoreBox()
        let model = await makeModel(TestClock(), folder: scratchFolder(), open: { let store = FragileStore(try RecordStore.open(at: $0)); box.store = store; return store })
        model.updateProfile { $0.displayName = "Saved" }
        await model.flush()
        await box.store?.breakApply(true)
        model.updateProfile { $0.displayName = "Lost" }
        await model.flush()
        #expect(model.workspace.profile.displayName == "Saved" && model.problem != nil)
    }

    @Test @MainActor func anUnreadableStoreIsReportedNotDeleted() async throws {
        let folder = scratchFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "Afterlife.store")
        try Data("this is not a database, but it might matter".utf8).write(to: file)
        let model = await makeModel(TestClock(), folder: folder)
        #expect(model.phase == .failed)
        #expect(try Data(contentsOf: file) == Data("this is not a database, but it might matter".utf8))
    }

    @Test @MainActor func eraseLeavesNothingBehind() async throws {
        let time = TestClock(), folder = scratchFolder(), notes = FakeNotifications(), widget = SpyWidget()
        let model = await makeModel(time, folder: folder, notifications: notes, widget: widget)
        let marker = "ZEBRA-MARKER-7731"
        model.saveGoal(Goal(title: marker, area: .create, firstAction: marker + " first", now: time.now.wall))
        for offset in 0..<40 { model.logManually(activity(marker + "\(offset)"), day: fixtureDay - offset, minuteOfDay: 900, seconds: 900, outcome: .done, rating: .yes, note: marker) }
        _ = await model.saveMemory(nil, day: fixtureDay, title: marker, note: marker, photo: .replace(taggedPhoto(width: 300, height: 200)), goalID: nil, sessionID: nil)
        model.updateProfile { $0.reminders.dailyPlanning = true; $0.widgetShowsPlan = true }
        await model.flush()
        #expect(await model.eraseEverything())
        #expect(await notes.scheduled.isEmpty)
        #expect(widget.snapshot?.nextTitle == nil)
        #expect(await model.media.fileNames().isEmpty)
        #expect(model.workspace.sessions.isEmpty && model.workspace.goals.isEmpty && model.workspace.profile.onboarding == .welcome)
        // Look at the raw bytes too: deleted rows can linger inside a database file.
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        for url in files { if let data = try? Data(contentsOf: url) { #expect(data.range(of: Data(marker.utf8)) == nil, "Found in \(url.lastPathComponent)") } }
        let back = await makeModel(time, folder: folder)
        #expect(back.workspace.sessions.isEmpty && back.workspace.profile.onboarding == .welcome)
    }
}

final class StoreBox: @unchecked Sendable { var store: FragileStore? }

extension RecordStore {
    func insertDamagedSession() throws {
        modelContext.insert(SessionRow(key: "broken", createdAt: .now, payload: Data("{".utf8)))
        try modelContext.save()
    }
}
