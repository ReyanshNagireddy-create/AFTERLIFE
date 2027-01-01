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
        var random = SeededGenerator(seed: 2026), names = SeededGenerator(seed: 77)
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
        ws.milestones[0].confirmedDay = today - days + 3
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
                // Fixed, so the sample's sky is the same sky every time.
                session.id = UUID(seededBy: &names)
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
        await addMemories(to: &ws, today: today, now: now, media: media, photo: photo, zone: zone, withArt: withArt)
        addAttention(to: &ws, today: today, now: now, zone: zone, days: days)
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

    private static func addMemories(to ws: inout Workspace, today: LocalDay, now: Date, media: MediaStore, photo: Goal, zone: TimeZone, withArt: Bool) async {
        let entries: [(offset: Int, title: String, note: String, art: Art?)] = [
            (3, String(localized: "The lake before anyone was up"), String(localized: "Waited for the wind to stop. The whole ridge was in the water."), Art(phase: .dawn, width: 1500, height: 1125, waterline: 0.40)),
            (8, String(localized: "First frame I’d print"), "", Art(phase: .golden, width: 1080, height: 1440, waterline: 0.34)),
            (12, String(localized: "Talked the whole way home with Ana"), String(localized: "Took the long route on purpose."), nil),
            (16, String(localized: "Moon over the far shore"), "", Art(phase: .midnight, width: 1200, height: 1200, waterline: 0.30)),
            (19, String(localized: "Last light on the ridge"), String(localized: "Ten minutes later it was gone."), Art(phase: .twilight, width: 1600, height: 900, waterline: 0.36))]
        for (offset, title, note, art) in entries {
            var asset: MediaAsset?
            if withArt, let art, let data = await artwork(art) { asset = try? await media.importPhoto(data, now: now) }
            if let asset { ws.assets.append(asset) }
            var memory = Memory(day: today - offset, title: title, note: note, assetID: asset?.id, goalID: art == nil ? nil : photo.id, now: now)
            memory.createdAt = (today - offset).date(minuteOfDay: art?.phase.minute ?? 16 * 60 + 40, in: zone)
            // Tied to something finished that day, when there was something of the same kind.
            memory.sessionID = ws.sessions.last { $0.isMoment && $0.day == today - offset && $0.activity.area == (art == nil ? .friends : .create) }?.id
            ws.memories.append(memory)
        }
        ws.capsules = [TimeCapsule(title: String(localized: "For the end of the project"), note: String(localized: "Look at the first ten photos before you decide it wasn’t worth it."), revealDay: today + 12, now: now)]
    }

    struct Art { var phase: SkyPhase; var width: Int; var height: Int; var waterline: Float }

    /// A picture drawn by the app's own landscape, so no real photo is needed.
    static func artwork(_ art: Art) async -> Data? {
        let renderer = await SkyRenderer.load(), size = CGSize(width: art.width, height: art.height)
        if let picture = renderer?.still(SkyShot(configuration: .pure(art.phase), waterline: art.waterline, seconds: Double(art.width)), width: art.width, height: art.height) { return UIImage(cgImage: picture).jpegData(compressionQuality: 0.9) }
        return RecapRenderer.image(size) { RecapRenderer.land(nil, light: .pure(art.phase), waterline: art.waterline, seconds: 20, in: CGRect(origin: .zero, size: size), $0) }.jpegData(compressionQuality: 0.9)
    }
}

private extension UUID {
    init(seededBy random: inout SeededGenerator) {
        let a = random.next(), b = random.next()
        func byte(_ value: UInt64, _ index: Int) -> UInt8 { UInt8(truncatingIfNeeded: value >> (UInt64(index) * 8)) }
        self.init(uuid: (byte(a, 0), byte(a, 1), byte(a, 2), byte(a, 3), byte(a, 4), byte(a, 5), byte(a, 6), byte(a, 7), byte(b, 0), byte(b, 1), byte(b, 2), byte(b, 3), byte(b, 4), byte(b, 5), byte(b, 6), byte(b, 7)))
    }
}
