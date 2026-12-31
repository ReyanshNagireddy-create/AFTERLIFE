import Foundation

enum PhotoChange: Sendable { case keep, remove, replace(Data) }

extension AppModel {
    @discardableResult
    func saveMemory(_ id: UUID?, day: LocalDay, title: String, note: String, photo: PhotoChange, goalID: UUID?, sessionID: UUID?) async -> Bool {
        let now = clock.now
        let existing = workspace.memories[id: id]
        guard let assets = await resolve(photo, current: existing?.assetID) else { return false }
        commit { ws in
            var memory = existing ?? Memory(day: day, title: title, now: now)
            memory.day = day
            memory.title = title
            memory.note = note
            memory.goalID = goalID
            memory.sessionID = sessionID
            memory.assetID = assets.id
            if let added = assets.added { ws.assets.append(added) }
            if let removed = assets.removed { ws.assets.removeAll { $0.id == removed.id } }
            ws.memories.upsert(memory)
        }
        if let removed = assets.removed { await media.remove([removed]) }
        return true
    }

    private struct AssetChange { var id: UUID?; var added: MediaAsset?; var removed: MediaAsset? }

    /// Copies a new photo in before any record points at it. `nil` means it failed and was explained.
    private func resolve(_ change: PhotoChange, current: UUID?) async -> AssetChange? {
        let old = workspace.assets[id: current]
        switch change {
        case .keep: return AssetChange(id: current)
        case .remove: return AssetChange(id: nil, removed: old)
        case .replace(let data):
            do {
                let asset = try await media.importPhoto(data, now: clock.now)
                return AssetChange(id: asset.id, added: asset, removed: old)
            } catch {
                problem = Problem(title: String(localized: "The photo wasn’t added"), message: Self.explain(error))
                return nil
            }
        }
    }

    static func explain(_ error: Error) -> String {
        switch error as? MediaError {
        case .tooLarge: String(localized: "It’s larger than 80 MB. Try a smaller copy.")
        case .lowSpace: String(localized: "Your phone is almost full. Free up some space and try again.")
        case .unreadable: String(localized: "The file isn’t a photo Afterlife can read.")
        case .missing: String(localized: "The photo couldn’t be downloaded. Check your connection to iCloud Photos, or choose another.")
        case .none: String(localized: "Something went wrong while copying it. Your text is still here, so you can try again.")
        }
    }

    func deleteMemory(_ id: UUID) async {
        guard let memory = workspace.memories[id: id] else { return }
        let asset = workspace.assets[id: memory.assetID]
        commit { ws in
            ws.memories.removeAll { $0.id == id }
            if let asset { ws.assets.removeAll { $0.id == asset.id } }
            for index in ws.weekNotes.indices where ws.weekNotes[index].highlightMemoryID == id { ws.weekNotes[index].highlightMemoryID = nil }
        }
        if let asset { await media.remove([asset]) }
        ExportFolder.clear()
        say(String(localized: "Memory deleted."))
    }

    @discardableResult
    func saveCapsule(_ id: UUID?, title: String, note: String, revealDay: LocalDay, photo: PhotoChange) async -> Bool {
        let now = clock.now
        let existing = workspace.capsules[id: id]
        guard let assets = await resolve(photo, current: existing?.assetID) else { return false }
        commit { ws in
            var capsule = existing ?? TimeCapsule(title: title, note: note, revealDay: revealDay, now: now)
            capsule.title = title
            capsule.note = note
            capsule.revealDay = revealDay
            capsule.assetID = assets.id
            if let added = assets.added { ws.assets.append(added) }
            if let removed = assets.removed { ws.assets.removeAll { $0.id == removed.id } }
            ws.capsules.upsert(capsule)
        }
        if let removed = assets.removed { await media.remove([removed]) }
        return true
    }

    func openCapsule(_ id: UUID) {
        let now = clock.now, today = today
        commit { $0.capsules.update(id) { if $0.revealDay <= today && $0.openedAt == nil { $0.openedAt = now } } }
    }

    func deleteCapsule(_ id: UUID) async {
        guard let capsule = workspace.capsules[id: id] else { return }
        let asset = workspace.assets[id: capsule.assetID]
        commit { ws in
            ws.capsules.removeAll { $0.id == id }
            if let asset { ws.assets.removeAll { $0.id == asset.id } }
        }
        if let asset { await media.remove([asset]) }
        say(String(localized: "Note deleted."))
    }

    // MARK: Recaps

    var weekStart: Weekday { workspace.profile.weekStart }

    /// Last week's recap, until it has been opened or set aside once.
    var offeredRecap: Recap? {
        let last = DayRange.week(containing: today - 7, startingOn: weekStart)
        guard workspace.profile.lastRecapOffered.map({ $0 < last.first }) ?? true else { return nil }
        return RecapEngine.make(workspace, span: .week, range: last)
    }

    func markRecapSeen(_ range: DayRange) {
        updateProfile { $0.lastRecapOffered = max($0.lastRecapOffered ?? range.first, range.first) }
    }

    func updateWeekNote(_ start: LocalDay, _ change: (inout WeekNote) -> Void) {
        let now = clock.now
        commit { ws in
            var note = ws.weekNotes.first { $0.weekStart == start } ?? WeekNote(weekStart: start, now: now)
            change(&note)
            ws.weekNotes.upsert(note)
        }
    }

    // MARK: Challenges

    func saveChallenge(_ challenge: Challenge) { commit { $0.challenges.upsert(challenge) } }

    func toggleChallengeDay(_ id: UUID, _ day: LocalDay) {
        commit { $0.challenges.update(id) { if $0.checkedDays.contains(day) { $0.checkedDays.remove(day) } else { $0.checkedDays.insert(day) } } }
    }

    func deleteChallenge(_ id: UUID) { commit(undo: String(localized: "Challenge deleted.")) { $0.challenges.removeAll { $0.id == id } } }
}
