import CryptoKit
import Foundation
import ImageIO

/// The documented backup format: one JSON file, optional photos inside it, no external service.
struct BackupFile: Codable, Sendable {
    struct Attachment: Codable, Sendable {
        var name: String
        var sha256: String
        var data: Data
    }
    var format = BackupFile.formatName
    var version = BackupFile.currentVersion
    var exportedAt: Date
    var includesPhotos: Bool
    var workspace: Workspace
    var attachments: [Attachment] = []

    static let formatName = "afterlife.backup"
    /// 2 adds screen-use plans, the timeline and school work. Version 1 files still open.
    static let currentVersion = 2
}

enum BackupError: Error, Equatable {
    case tooLarge
    case notABackup
    case newerVersion(Int)
    case damaged
    case duplicates(Int)
    case invalidValues
    case unsafeFile
    case tooManyRecords
}

struct BackupPreview: Equatable, Sendable {
    var exportedAt: Date
    var goals: Int
    var sessions: Int
    var memories: Int
    var experiments: Int
    var photos: Int
    /// Records that already exist here. Replacing keeps one copy of each.
    var alreadyHere: Int
}

enum BackupCodec {
    static let maxBytes = 400 * 1024 * 1024
    static let maxAttachmentBytes = 12 * 1024 * 1024
    static let maxRecordsPerKind = 100_000
    static let maxText = 20_000

    static func encode(_ workspace: Workspace, photos: [String: Data], includePhotos: Bool, reading: ClockReading) throws -> Data {
        var copy = workspace
        // A running timer means nothing on another phone, so it travels as paused.
        copy.sessions = copy.sessions.map { $0.status == .running ? SessionEngine.pause($0, at: reading) : $0 }
        // The widget choice is a permission on this phone, not a memory.
        copy.profile.widgetShowsPlan = false
        if includePhotos {
            // A photo whose file is missing cannot be carried.
            copy = copy.droppingAssets { photos[$0.fileName] == nil }
        } else {
            copy = copy.droppingAssets { _ in true }
        }
        var file = BackupFile(exportedAt: reading.wall, includesPhotos: includePhotos, workspace: copy)
        let names = Set(copy.assets.flatMap { [$0.fileName, $0.thumbnailName] })
        file.attachments = photos.filter { names.contains($0.key) }.sorted { $0.key < $1.key }
            .map { .init(name: $0.key, sha256: digest($0.value), data: $0.value) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(file)
        guard data.count <= maxBytes else { throw BackupError.tooLarge }
        return data
    }

    static func decode(_ data: Data) throws -> BackupFile {
        guard data.count <= maxBytes else { throw BackupError.tooLarge }
        struct Header: Decodable { var format: String; var version: Int }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.format == BackupFile.formatName else { throw BackupError.notABackup }
        guard header.version <= BackupFile.currentVersion else { throw BackupError.newerVersion(header.version) }
        guard header.version >= 1, let file = try? decoder.decode(BackupFile.self, from: data) else { throw BackupError.damaged }
        try validate(file)
        return file
    }

    static func validate(_ file: BackupFile) throws {
        let w = file.workspace
        let keys: [[String]] = [
            w.goals.map(\.recordKey), w.activities.map(\.recordKey), w.plan.map(\.recordKey), w.series.map(\.recordKey),
            w.sessions.map(\.recordKey), w.sessions.map(\.completionID.uuidString), w.reflections.map(\.recordKey),
            w.suggestions.map(\.recordKey), w.experiments.map(\.recordKey), w.assignments.map(\.recordKey),
            w.observations.map(\.recordKey), w.memories.map(\.recordKey), w.assets.map(\.recordKey), w.capsules.map(\.recordKey),
            w.weekNotes.map(\.recordKey), w.milestones.map(\.recordKey), w.scenarios.map(\.recordKey), w.challenges.map(\.recordKey),
            w.aliases.map(\.recordKey), w.intents.map(\.recordKey), w.events.map(\.recordKey), w.tasks.map(\.recordKey),
            w.workBlocks.map(\.recordKey), w.routines.map(\.recordKey)]
        guard keys.allSatisfy({ $0.count <= maxRecordsPerKind }) else { throw BackupError.tooManyRecords }
        let repeated = keys.reduce(0) { $0 + $1.count - Set($1).count }
        guard repeated == 0 else { throw BackupError.duplicates(repeated) }

        let dayLimit = 1_000_000
        func ok(_ day: LocalDay) -> Bool { abs(day.number) < dayLimit }
        let day = 0...86_400
        let numbersAreSane =
            w.sessions.allSatisfy { s in
                day.contains(s.confirmedSeconds ?? 0) && (0...86_400).contains(s.plannedSeconds) && s.accumulated.isFinite
                    && s.accumulated >= 0 && s.accumulated <= 86_400 && abs(s.extraSeconds) <= 86_400 && ok(s.day)
            }
            && w.reflections.allSatisfy { day.contains($0.seconds) && ok($0.day) && (0..<1440).contains($0.minuteOfDay ?? 0) }
            && w.observations.allSatisfy { ($0.value ?? 0).isFinite && ok($0.day) }
            && w.assignments.allSatisfy { ok($0.day) && ok($0.originalDay) && (0..<1440).contains($0.plannedMinute ?? 0) }
            && w.experiments.allSatisfy { (1...366).contains($0.plannedCount) && $0.usefulDifference.isFinite && ok($0.startDay) && !$0.weekdays.isEmpty
                && (1...1_440).contains($0.minutes(for: .a)) && (1...1_440).contains($0.minutes(for: .b)) }
            && w.scenarios.allSatisfy { (0...1).contains($0.plan.followThrough) && (1...520).contains($0.plan.weeks) && (0...1440).contains($0.plan.minutes) && (0...50).contains($0.plan.sessionsPerWeek) && ok($0.plan.startDay) }
            && w.plan.allSatisfy { ok($0.day) && (0..<1440).contains($0.minuteOfDay ?? 0) && (0...1440).contains($0.activity.minutes) }
            && w.series.allSatisfy { ok($0.firstDay) && ok($0.lastDay ?? $0.firstDay) && (0..<1440).contains($0.minuteOfDay ?? 0) }
            && w.activities.allSatisfy { (1...1440).contains($0.minMinutes) && (1...1440).contains($0.suggestedMinutes) }
            && w.goals.allSatisfy { (1...1440).contains($0.minutes) && (0...50).contains($0.sessionsPerWeek) }
            && w.memories.allSatisfy { ok($0.day) } && w.capsules.allSatisfy { ok($0.revealDay) } && w.weekNotes.allSatisfy { ok($0.weekStart) }
            && w.challenges.allSatisfy { ok($0.firstDay) && ok($0.lastDay) && $0.firstDay <= $0.lastDay }
            && (0..<1440).contains(w.profile.reminders.quietStart) && (0..<1440).contains(w.profile.reminders.quietEnd)
            && (0..<1440).contains(w.profile.reminders.dailyPlanningMinute) && (0...10).contains(w.profile.reminders.dailyCap)
        guard numbersAreSane else { throw BackupError.invalidValues }
        func sane(_ due: DueMoment?) -> Bool { due.map { ok($0.day) && (0..<1440).contains($0.minute ?? 0) } ?? true }
        let settings = w.profile.attention
        let plansAreSane = w.intents.allSatisfy { p -> Bool in
            guard (1...10_800).contains(p.originalSeconds), p.extensions.count <= 200, ok(p.day), p.cue.probability.isFinite, (0...1).contains(p.cue.probability) else { return false }
            guard p.extensions.allSatisfy({ (1...3_600).contains($0.seconds) && $0.gap.isFinite && $0.gap >= 0 }) else { return false }
            return p.elapsedSeconds.map { $0.isFinite && $0 >= 0 } ?? true
        }
        let eventsAreSane = w.events.allSatisfy { ok($0.day) && ($0.value ?? 0).isFinite && ($0.uncertainty ?? 0).isFinite }
        let tasksAreSane = w.tasks.allSatisfy { task -> Bool in
            sane(task.due) && task.dueHistory.allSatisfy { sane($0.due) } && (0...1440).contains(task.effortMinutes ?? 0) && task.changes.count <= 1_000
        }
        let blocksAreSane = w.workBlocks.allSatisfy { !$0.segments.isEmpty && $0.segments.count <= 1_000 }
        let routinesAreSane = w.routines.allSatisfy { r -> Bool in
            (0..<1440).contains(r.startMinute) && r.endMinute > r.startMinute && r.endMinute <= r.startMinute + 1440 && ok(r.firstDay)
        }
        let minutesAreSane = [settings.afterSchoolStart, settings.bedtimeStart ?? 0, settings.bedtimeEnd ?? 0].allSatisfy((0..<1440).contains) && (0...1440).contains(settings.afterSchoolEnd)
        let listsAreSane = !settings.purposes.isEmpty && settings.purposes.count <= 50 && settings.durations.count <= 24 && settings.durations.allSatisfy(AttentionSettings.durationRange.contains)
        let attentionIsSane = plansAreSane && eventsAreSane && tasksAreSane && blocksAreSane && routinesAreSane && minutesAreSane && listsAreSane && (30...365).contains(settings.retentionDays)
        guard attentionIsSane else { throw BackupError.invalidValues }

        var texts = w.sessions.map(\.note)
        texts += w.memories.flatMap { [$0.title, $0.note] }
        texts += w.capsules.flatMap { [$0.title, $0.note] }
        texts += w.goals.map(\.title)
        texts += w.reflections.map(\.note)
        texts += w.weekNotes.flatMap { [$0.highlightText, $0.intention] }
        texts += w.tasks.flatMap { [$0.title, $0.course] }
        texts += w.intents.map(\.purposeNote)
        guard texts.allSatisfy({ $0.count <= maxText }) else { throw BackupError.invalidValues }

        let names = Set(w.assets.flatMap { [$0.fileName, $0.thumbnailName] })
        guard names.allSatisfy(MediaStore.isSafeName), Set(file.attachments.map(\.name)).count == file.attachments.count else { throw BackupError.unsafeFile }
        for attachment in file.attachments {
            guard MediaStore.isSafeName(attachment.name), names.contains(attachment.name),
                  attachment.data.count <= maxAttachmentBytes, digest(attachment.data) == attachment.sha256,
                  let source = CGImageSourceCreateWithData(attachment.data as CFData, nil), CGImageSourceGetCount(source) > 0
            else { throw BackupError.unsafeFile }
        }
    }

    static func preview(_ file: BackupFile, current: Workspace) -> BackupPreview {
        let w = file.workspace
        func shared<T: Record>(_ a: [T], _ b: [T]) -> Int { Set(a.map(\.recordKey)).intersection(b.map(\.recordKey)).count }
        let already = shared(w.goals, current.goals) + shared(w.sessions, current.sessions) + shared(w.memories, current.memories)
            + shared(w.experiments, current.experiments)
        return BackupPreview(exportedAt: file.exportedAt, goals: w.goals.count, sessions: w.confirmedSessions.count,
                             memories: w.memories.count, experiments: w.experiments.count, photos: w.assets.count, alreadyHere: already)
    }

    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}

extension Workspace {
    /// Removes photos matching `drop` and every reference to them. Text stays.
    func droppingAssets(where drop: (MediaAsset) -> Bool) -> Workspace {
        var copy = self
        let gone = Set(assets.filter(drop).map(\.id))
        guard !gone.isEmpty else { return copy }
        copy.assets.removeAll { gone.contains($0.id) }
        for index in copy.memories.indices where copy.memories[index].assetID.map(gone.contains) == true { copy.memories[index].assetID = nil }
        for index in copy.capsules.indices where copy.capsules[index].assetID.map(gone.contains) == true { copy.capsules[index].assetID = nil }
        return copy
    }
}
