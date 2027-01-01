import CoreGraphics
import Foundation
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("Constellation") struct ConstellationTests {
    private func sky(_ sessions: [SessionRecord], filter: StarFilter = StarFilter()) -> Constellation {
        var ws = Workspace(now: moment(8, 0))
        ws.sessions = sessions
        return ConstellationEngine.make(ws, filter: filter)
    }

    /// Three weeks of one or two activities a day, all kinds.
    private func month() -> [SessionRecord] {
        let areas: [Area] = [.study, .create, .move, .friends, .rest, .build]
        return (0..<30).map { logged("Moment \($0)", day: fixtureDay - $0 % 21, minutes: 10 + $0, area: areas[$0 % areas.count]) }
    }

    @Test("The same records give the same sky") func deterministic() {
        let records = month()
        #expect(sky(records) == sky(records.shuffled()))
    }

    @Test("A star keeps its place when others come and go") func stable() throws {
        let records = month(), before = sky(records)
        let fewer = sky(Array(records.dropFirst(7))), more = sky(records + [logged("Older", day: fixtureDay - 400), logged("Newer", day: fixtureDay + 1)])
        for star in fewer.stars { #expect(try #require(before.stars.first { $0.id == star.id }).place == star.place) }
        for star in before.stars { #expect(try #require(more.stars.first { $0.id == star.id }).place == star.place) }
        #expect(more.stars.count == before.stars.count + 2)
    }

    @Test("Editing minutes, notes or ratings never moves a star") func edits() throws {
        var record = logged(day: fixtureDay)
        let before = try #require(sky([record]).stars.first)
        record.confirmedSeconds = 5 * 60
        record.note = "Different"
        record.rating = .no
        let after = try #require(sky([record]).stars.first)
        #expect(after.place == before.place && after.depth == before.depth && after.minutes == 5)
    }

    @Test("Skipped and unfinished activities have no star") func onlyMoments() {
        var open = logged(day: fixtureDay)
        open.status = .awaitingReview
        #expect(sky([logged(day: fixtureDay, outcome: .skipped), open]).stars.isEmpty)
        #expect(sky([logged(day: fixtureDay, outcome: .partly)]).stars.count == 1)
    }

    @Test("Rest shines exactly as much as anything else") func restIsEqual() throws {
        let study = logged("Read", day: fixtureDay, minutes: 20, area: .study), rest = logged("Lie down", day: fixtureDay, minutes: 20, area: .rest)
        var ws = Workspace(now: moment(8, 0))
        ws.sessions = [study, rest]
        let marks = ConstellationEngine.spread(ws, over: DayRange(fixtureDay, fixtureDay)).marks
        #expect(try #require(marks.first).size == #require(marks.last).size && marks.count == 2)
    }

    @Test("Lines stay inside one week and are few") func lines() throws {
        let made = sky(month()), stars = Dictionary(uniqueKeysWithValues: made.stars.map { ($0.id, $0) })
        #expect(made.links.count < made.stars.count && !made.links.isEmpty)
        for link in made.links {
            let from = try #require(stars[link.from]), to = try #require(stars[link.to])
            #expect(from.day.weekStart(startingOn: .monday) == to.day.weekStart(startingOn: .monday))
            #expect(from.id != to.id && from.day <= to.day)
        }
        #expect(Set(made.links.map(\.to)).count == made.links.count, "No star is reached twice")
    }

    @Test("Weeks count their own stars and say where a month begins") func weeks() {
        let made = sky(month())
        #expect(made.weeks.reduce(0) { $0 + $1.count } == made.stars.count)
        #expect(made.weeks.first?.startsMonth == true && made.weeks.map(\.range.first) == made.weeks.map(\.range.first).sorted())
        for week in made.weeks { #expect(made.stars.filter { week.range.contains($0.day) }.count == week.count) }
    }

    @Test("Filters by kind, by date and by words in the note or memory") func filters() {
        var records = month()
        records[4].note = "Saw a heron"
        var ws = Workspace(now: moment(8, 0))
        ws.sessions = records
        ws.memories = [Memory(day: fixtureDay, title: "Heron, twice", sessionID: records[9].id, now: moment(9, 0))]
        #expect(Set(ConstellationEngine.make(ws, filter: StarFilter(words: "heron")).stars.map(\.id)) == [records[4].id, records[9].id])
        #expect(ConstellationEngine.make(ws, filter: StarFilter(categories: [.rest])).stars.allSatisfy { $0.category == .rest })
        let near = ConstellationEngine.make(ws, filter: StarFilter(range: DayRange(fixtureDay - 2, fixtureDay)))
        #expect(!near.stars.isEmpty && near.stars.allSatisfy { fixtureDay - $0.day <= 2 })
        #expect(ConstellationEngine.make(ws, filter: StarFilter(words: "   ")).stars.count == records.count)
    }

    @Test("A milestone star stays on the day it was met, wherever the phone is") func milestoneDay() throws {
        var ws = Workspace(now: moment(8, 0))
        var milestone = Milestone(createdAt: moment(8, 0), modifiedAt: moment(8, 0), goalID: UUID(), title: "First print", order: 0, rule: .personal)
        milestone.confirmedAt = moment(23, 30)
        milestone.confirmedDay = fixtureDay
        ws.milestones = [milestone]
        let star = try #require(ConstellationEngine.make(ws).stars.first)
        #expect(star.day == fixtureDay && star.category == .milestone)
        // Records from before the day was kept still open.
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(milestone)) as? [String: Any])
        old["confirmedDay"] = nil
        #expect(try JSONDecoder().decode(Milestone.self, from: JSONSerialization.data(withJSONObject: old)).confirmedDay == nil)
    }

    @Test("Deleting an activity takes its star and leaves the rest") @MainActor func deletion() async throws {
        let model = await makeModel(TestClock(), folder: scratchFolder())
        for title in ["One", "Two", "Three"] {
            model.logManually(activity(title, id: nil), day: fixtureDay, minuteOfDay: 900, seconds: 900, outcome: .done, rating: nil, note: "")
        }
        let before = ConstellationEngine.make(model.workspace), gone = try #require(before.stars.first)
        #expect(before.stars.count == 3)
        model.deleteSession(gone.id)
        let after = ConstellationEngine.make(model.workspace)
        #expect(after.stars.count == 2 && !after.links.contains { $0.from == gone.id || $0.to == gone.id })
        for star in after.stars { #expect(before.stars.first { $0.id == star.id }?.place == star.place) }
        model.undo()
        #expect(ConstellationEngine.make(model.workspace).stars == before.stars, "Undo puts it back in the same place")
    }
}

@Suite("Looking around the sky") struct StarCameraTests {
    private let size = CGSize(width: 390, height: 640)
    private var start: StarCamera { StarCamera.week(2_930, in: size) }

    @Test("Pinching holds what is under the fingers") func pinch() {
        let finger = CGPoint(x: 90, y: 410), held = start.world(finger, in: size)
        for zoom in [0.4, 0.9, 2.2] {
            let after = start.zoomed(to: zoom, around: finger, in: size).world(finger, in: size)
            #expect(abs(after.x - held.x) < 0.001 && abs(after.y - held.y) < 0.001)
        }
    }

    @Test("Zoom stops at both ends") func limits() {
        #expect(start.zoomed(to: 90, around: .zero, in: size).zoom == StarCamera.zooms.upperBound)
        #expect(start.zoomed(to: 0.001, around: .zero, in: size).zoom == StarCamera.zooms.lowerBound)
        #expect(start.zoomed(to: 0.4, around: .zero, in: size).level == .months && start.zoomed(to: 2, around: .zero, in: size).level == .stars)
    }

    @Test("Dragging moves the sky with the finger") func pan() {
        let place = start.center, moved = start.panned(by: CGSize(width: 40, height: -25)).screen(place, in: size)
        #expect(abs(moved.x - (size.width / 2 + 40)) < 5 && abs(moved.y - (size.height / 2 - 25)) < 5)
    }

    @Test("Nobody can drift away from their own weeks") func bounds() {
        let lost = start.panned(by: CGSize(width: 90_000, height: -90_000)).kept(inside: 2_928...2_930)
        #expect(abs(lost.center.x) <= 190 && lost.center.y <= ConstellationEngine.center(ofWeek: 2_930).y + 90)
    }

    @Test("After time away, the sky opens where the newest stars are") func home() {
        var ws = Workspace(now: moment(8, 0))
        ws.sessions = [logged("Old", day: fixtureDay - 40), logged("Newest", day: fixtureDay)]
        let weeks = ConstellationEngine.make(ws).weeks, then = ConstellationEngine.weekNumber(fixtureDay, startingOn: .monday)
        #expect(StarCamera.home(weeks, thisWeek: then, startingOn: .monday) == then)
        #expect(StarCamera.home(weeks, thisWeek: then + 5, startingOn: .monday) == then, "Not an empty week")
        #expect(StarCamera.home([], thisWeek: then, startingOn: .monday) == then)
    }

    @Test("A tap finds the nearest star, and empty sky finds none") func taps() throws {
        var ws = Workspace(now: moment(8, 0))
        ws.sessions = [logged("Near", day: fixtureDay), logged("Far", day: fixtureDay + 3)]
        let stars = ConstellationEngine.make(ws).stars, camera = StarCamera.week(ConstellationEngine.weekNumber(fixtureDay, startingOn: .monday), in: size)
        for star in stars {
            let spot = camera.screen(star.place, depth: star.depth, in: size)
            #expect(camera.star(at: CGPoint(x: spot.x + 14, y: spot.y - 14), from: stars, in: size)?.id == star.id, "A finger is wider than a star")
        }
        #expect(camera.star(at: CGPoint(x: -400, y: -400), from: stars, in: size) == nil)
    }
}

@Suite("Drawing in steps") struct AnimationStateTests {
    @Test("Stars appear in order, all start hidden and all finish") func share() {
        for count in [1, 2, 9, 60] {
            let start = (0..<count).map { SpreadStars.share($0, of: count, drawn: 0) }, end = (0..<count).map { SpreadStars.share($0, of: count, drawn: 1) }
            let half = (0..<count).map { SpreadStars.share($0, of: count, drawn: 0.5) }
            #expect(start.allSatisfy { $0 == 0 } && end.allSatisfy { $0 == 1 })
            #expect(half == half.sorted(by: >) && half.allSatisfy { (0...1).contains($0) })
        }
    }

    @Test("The path to the future runs one way and ends at the last week") func path() {
        let steps = stride(from: -4.0, through: 26, by: 0.5).map { PathShape.share($0, of: 26) }
        #expect(steps == steps.sorted() && steps.first == 0 && steps.last == 1)
        #expect(PathShape.share(0, of: 4) == PathShape.share(0, of: 52), "Today never moves when the horizon changes")
        #expect(PathShape.share(900, of: 26) == 1)
    }

    @Test("The share of sessions shown as kept matches the plan") func kept() {
        for share in [0.0, 0.25, 0.6, 0.85, 1.0] {
            let kept = (0..<100).filter { PathShape.isKept($0, share: share) }.count
            #expect(abs(Double(kept) - share * 100) <= 1)
        }
    }
}
