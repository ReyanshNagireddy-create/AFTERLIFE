import Foundation
import UIKit

/// A fictional month. Built in memory from a fixed seed, never written to the real store.
enum SampleData {
    static func workspace(clock: AppClock, media: MediaStore) async -> Workspace {
        await build(clock: clock, media: media, days: 28, perDay: 1...2, withArt: true)
    }

    #if DEBUG
    /// Fixtures for UI tests and screenshots.
    static func fixture(named name: String, clock: AppClock, media: MediaStore) async -> Workspace {
        switch name {
        case "year": return await build(clock: clock, media: media, days: 365, perDay: 7...11, withArt: false)
        case "empty":
            var ws = Workspace(now: clock.now)
            ws.profile.onboarding = .finished
            ws.profile.lastOpenedDay = clock.today
            return ws
        default: return await build(clock: clock, media: media, days: 28, perDay: 1...2, withArt: true)
        }
    }
    #endif

    static func build(clock: AppClock, media: MediaStore, days: Int, perDay: ClosedRange<Int>, withArt: Bool) async -> Workspace {
        let now = clock.now, today = clock.today, zone = clock.timeZone()
        var random = SeededGenerator(seed: 2026)
        let began = (today - days).date(minuteOfDay: 600, in: zone)
        var ws = Workspace(now: began)
        ws.profile.onboarding = .finished
        ws.profile.displayName = "Robin"
        ws.profile.windows = [.afternoon, .weekend]
        ws.profile.lastOpenedDay = today - 1

        let photo = Goal(title: String(localized: "Take better photos"), area: .create, firstAction: String(localized: "Photograph a reflection"), priority: .high, now: began)
        var biology = Goal(title: String(localized: "Get comfortable with biology"), area: .study, firstAction: String(localized: "Review five vocabulary words"), minutes: 15, now: began.addingTimeInterval(1))
        biology.preferredDays = [.monday, .wednesday, .thursday]
        let evenings = Goal(title: String(localized: "Slow evenings"), area: .rest, firstAction: String(localized: "Make a warm drink and finish it"), priority: .low, minutes: 10, now: began.addingTimeInterval(2))
        ws.goals = [photo, biology, evenings]
        for goal in ws.goals { AppModel.syncFirstAction(&ws, goal: goal, now: began) }
        ws.milestones = SkillEngine.starterPath(for: photo, now: began) + SkillEngine.starterPath(for: biology, now: began)
        ws.milestones[0].confirmedAt = (today - days + 3).date(minuteOfDay: 900, in: zone)
        ws.profile.chosenMilestoneID = ws.milestones[1].id

        // Activities with a believable lean: short photo work goes well, long evening study less so.
        let menu: [(id: String, minute: Int, yes: Double, energy: EnergyLevel)] = [
            ("catalog.create.photowalk", 16 * 60 + 20, 0.9, .medium), ("catalog.create.reflection", 17 * 60, 0.85, .low),
            ("catalog.study.vocab", 16 * 60, 0.7, .medium), ("catalog.study.deep", 19 * 60 + 30, 0.3, .low),
            ("catalog.rest.tea", 20 * 60 + 40, 0.9, .low), ("catalog.study.summary", 15 * 60 + 40, 0.75, .medium),
            ("catalog.friends.walk", 15 * 60, 0.95, .high), ("catalog.create.choose", 18 * 60 + 10, 0.65, .low)]
        for offset in stride(from: days, through: 1, by: -1) {
            let day = today - offset
            // A few days with nothing written down, as in any real month.
            if Double.random(in: 0..<1, using: &random) < 0.14 { continue }
            for _ in 0..<Int.random(in: perDay, using: &random) {
                let pick = menu[Int.random(in: 0..<menu.count, using: &random)]
                guard let activity = Catalog.byID[pick.id] else { continue }
                let start = day.date(minuteOfDay: pick.minute + Int.random(in: -25...25, using: &random), in: zone)
                let seconds = activity.suggestedMinutes * 60 + Int.random(in: -150...90, using: &random)
                let roll = Double.random(in: 0..<1, using: &random)
                let outcome: Outcome = roll < 0.84 ? .done : roll < 0.94 ? .partly : .skipped
                let rating: WorthRating? = Double.random(in: 0..<1, using: &random) < 0.15 ? nil
                    : Double.random(in: 0..<1, using: &random) < pick.yes ? .yes : Double.random(in: 0..<1, using: &random) < 0.4 ? .unsure : .no
                let goal = Recommender.goalMatch(activity, goals: ws.goals).goal
                var session = SessionRecord(createdAt: start, modifiedAt: start,
                                            activity: ActivitySnapshot(activityID: activity.id, title: activity.title, minutes: activity.suggestedMinutes, area: activity.area,
                                                                       goalID: goal?.area == activity.area ? goal?.id : nil, steps: activity.steps, doneWhen: activity.doneWhen),
                                            startedAt: start, timeZoneID: zone.identifier, day: day, dayPart: DayPart(start, in: zone), plannedSeconds: activity.suggestedMinutes * 60)
                session.status = .awaitingReview
                session.accumulated = Double(seconds)
                session.endedAt = start.addingTimeInterval(Double(seconds))
                ws.sessions.append(SessionEngine.confirm(session, outcome: outcome, seconds: seconds, rating: outcome == .skipped ? nil : rating, note: ""))
                ws.suggestions.append(SuggestionEvent(createdAt: start, modifiedAt: start, day: day, dayPart: session.dayPart, minutes: activity.suggestedMinutes, energy: pick.energy,
                                                      place: .anywhere, candidateIDs: [activity.id], shownID: activity.id, strongestFactors: [.goal], modelVersion: Recommender.version, feedback: .accepted))
            }
        }

        for (offset, minutes, category, purpose) in [(2, 22, UsageCategory.video, UsagePurpose.unplanned), (3, 35, .messages, .connecting), (6, 40, .video, .entertainment),
                                                     (9, 15, .reading, .learning), (12, 18, .social, .unplanned), (17, 30, .games, .rest)] {
            var entry = UsageReflection(day: today - offset, minuteOfDay: 21 * 60 - 40, seconds: minutes * 60, category: category, purpose: purpose, now: now)
            entry.createdAt = (today - offset).date(minuteOfDay: 21 * 60, in: zone)
            ws.reflections.append(entry)
        }

        addExperiment(to: &ws, today: today, zone: zone)
        addPlan(to: &ws, today: today, now: now, photo: photo, biology: biology)
        await addMemories(to: &ws, today: today, now: now, media: media, photo: photo, withArt: withArt)
        return ws
    }

    /// Fourteen weekdays, thirteen recorded: 3 of 6 for A, 5 of 7 for B, one missing A day.
    static func addExperiment(to ws: inout Workspace, today: LocalDay, zone: TimeZone) {
        guard let template = ExperimentTemplate.all.first else { return }
        let start = today - 23
        let created = start.date(minuteOfDay: 480, in: zone)
        let days = ExperimentEngine.eligibleDays(from: start, weekdays: Weekday.weekdays, count: 14)
        var experiment = Experiment(createdAt: created, modifiedAt: created, templateID: template.id, question: template.question, routineA: template.routineA,
                                    routineB: template.routineB, metric: template.metric, outcomeQuestion: template.outcomeQuestion, weekdays: Weekday.weekdays, startDay: start,
                                    plannedCount: 14, usefulDifference: template.usefulDifference, seed: 11)
        experiment.status = .ended
        experiment.endedDay = days.last
        let slots = ExperimentEngine.schedule(experimentID: experiment.id, days: days, design: .randomizedPairs, seed: 11, now: created)
        var answers: [TrialCondition: [Double?]] = [.a: [1, 0, 1, nil, 0, 1, 0], .b: [1, 1, 0, 1, 1, 0, 1]]
        for slot in slots {
            var planned = slot
            planned.plannedMinute = 16 * 60
            ws.assignments.append(planned)
            guard let answer = answers[slot.condition]?.first else { continue }
            answers[slot.condition]?.removeFirst()
            guard let answer else { continue }
            let at = slot.day.date(minuteOfDay: 17 * 60, in: zone)
            ws.observations.append(TrialObservation(createdAt: at, modifiedAt: at, experimentID: experiment.id, assignmentID: slot.id, day: slot.day, value: answer,
                                                    adherence: slot.index == 5 ? .partly : .followed))
        }
        ws.experiments = [experiment]
    }

    private static func addPlan(to ws: inout Workspace, today: LocalDay, now: Date, photo: Goal, biology: Goal) {
        func snapshot(_ id: String, _ goal: Goal) -> ActivitySnapshot {
            let item = Catalog.byID[id]
            return ActivitySnapshot(activityID: id, title: item?.title ?? "", minutes: item?.suggestedMinutes ?? 10, area: goal.area, goalID: goal.id, steps: item?.steps ?? [], doneWhen: item?.doneWhen ?? "")
        }
        ws.plan = [PlanItem(day: today, minuteOfDay: 16 * 60, activity: snapshot("catalog.study.vocab", biology), order: 0, now: now),
                   PlanItem(day: today, activity: snapshot("catalog.create.choose", photo), order: 1, now: now)]
    }

    private static func addMemories(to ws: inout Workspace, today: LocalDay, now: Date, media: MediaStore, photo: Goal, withArt: Bool) async {
        let entries: [(Int, String, String, UInt64?)] = [
            (3, String(localized: "The puddle outside the library"), String(localized: "Waited for the ripples to stop. The whole building was in it."), 31),
            (8, String(localized: "First frame I’d print"), "", 57),
            (12, String(localized: "Talked the whole way home with Ana"), String(localized: "Took the long route on purpose."), nil),
            (19, String(localized: "Rooftop light"), String(localized: "Ten minutes later it was gone."), 83)]
        for (offset, title, note, art) in entries {
            var asset: MediaAsset?
            if withArt, let art, let data = artwork(seed: art, night: art == 83) { asset = try? await media.importPhoto(data, now: now) }
            if let asset { ws.assets.append(asset) }
            var memory = Memory(day: today - offset, title: title, note: note, assetID: asset?.id, goalID: art == nil ? nil : photo.id, now: now)
            memory.createdAt = now.addingTimeInterval(-Double(offset) * 86_400)
            ws.memories.append(memory)
        }
        ws.capsules = [TimeCapsule(title: String(localized: "For the end of the project"), note: String(localized: "Look at the first ten photos before you decide it wasn’t worth it."), revealDay: today + 12, now: now)]
    }

    /// Procedural picture in the horizon's own language, so no real photo is needed.
    static func artwork(seed: UInt64, night: Bool) -> Data? {
        let size = CGSize(width: 1200, height: 1500)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { context in
            var ink = night ? HorizonInk.night : .day
            ink.sky = night ? 0x1B2440 : 0xF6D9C0
            ink.ground = night ? 0x101728 : 0xEBC7A6
            HorizonPainter.paint(HorizonGeometry(size: size, lines: 14, progress: Double(seed % 10) / 10, seed: seed), ink: ink, in: context.cgContext, paintsSky: true)
        }
    }
}
