import CoreGraphics
import Foundation

/// One confirmed activity, or one milestone, with a place of its own in the sky.
struct Star: Identifiable, Equatable, Sendable {
    enum Source: Equatable, Sendable { case session(UUID), milestone(UUID) }
    /// The record's own identifier, so the star is the same star every time.
    var id: UUID
    var source: Source
    var category: StarCategory
    var title: String
    var day: LocalDay
    var minutes: Int
    /// Points from the middle of week zero. Depends only on the record, never on how many others there are.
    var place: CGPoint
    /// 0 is far and 1 is near. Only used for drifting at different speeds.
    var depth: Double
    var memoryID: UUID?
    var hasPhoto = false
}

struct StarLink: Equatable, Sendable, Identifiable {
    var from: UUID
    var to: UUID
    var id: String { from.uuidString + to.uuidString }
}

struct StarFilter: Equatable, Sendable {
    var categories: Set<StarCategory> = []
    var range: DayRange?
    var words = ""
    var isEmpty: Bool { categories.isEmpty && range == nil && words.isEmpty }
}

struct Constellation: Equatable, Sendable {
    struct Week: Identifiable, Equatable, Sendable {
        var range: DayRange
        var center: CGPoint
        var count: Int
        var startsMonth: Bool
        var id: Int { range.first.number }
    }
    var stars: [Star]
    var links: [StarLink]
    var weeks: [Week]
    static let empty = Constellation(stars: [], links: [], weeks: [])
}

/// Turns records into a sky. The same records always give the same sky, on any phone.
enum ConstellationEngine {
    /// One week's patch of sky, in points at normal zoom.
    static let week = CGSize(width: 330, height: 300)

    /// Weeks follow a slow winding path, newest at the bottom.
    static func center(ofWeek number: Int) -> CGPoint {
        CGPoint(x: sin(Double(number) * 0.7) * 34, y: Double(number) * week.height)
    }

    /// Counted from a fixed week in 1970, so deleting an old record never moves the rest.
    static func weekNumber(_ day: LocalDay, startingOn first: Weekday) -> Int {
        let start = day.weekStart(startingOn: first)
        return Int((Double(start.number) / 7).rounded(.down))
    }

    static func place(id: UUID, day: LocalDay, startingOn first: Weekday) -> (CGPoint, Double) {
        var random = SeededGenerator(seed: id.seed)
        func unit() -> Double { Double(random.next() >> 11) / Double(1 << 53) }
        let start = day.weekStart(startingOn: first), column = Double(day - start)
        let middle = center(ofWeek: weekNumber(day, startingOn: first))
        // Days run left to right. Height is the star's own, kept clear of the week's label.
        let x = (column - 3) * week.width / 7.6 + (unit() - 0.5) * 26
        let y = (unit() - 0.5) * (week.height - 92) + 14
        return (CGPoint(x: middle.x + x, y: middle.y + y), unit())
    }

    static func make(_ ws: Workspace, filter: StarFilter = StarFilter()) -> Constellation {
        let first = ws.profile.weekStart
        var memories: [UUID: Memory] = [:]
        for memory in ws.memories { if let session = memory.sessionID, memories[session]?.assetID == nil { memories[session] = memory } }
        var stars: [Star] = ws.sessions.filter(\.isMoment).map { session in
            let (place, depth) = place(id: session.id, day: session.day, startingOn: first)
            let memory = memories[session.id]
            return Star(id: session.id, source: .session(session.id), category: session.activity.area.category, title: session.activity.title, day: session.day,
                        minutes: Int((Double(session.credit) / 60).rounded()), place: place, depth: depth, memoryID: memory?.id, hasPhoto: memory?.assetID != nil)
        }
        for (milestone, day) in reached(ws) {
            let (place, depth) = place(id: milestone.id, day: day, startingOn: first)
            stars.append(Star(id: milestone.id, source: .milestone(milestone.id), category: .milestone, title: milestone.title, day: day, minutes: 0, place: place, depth: depth))
        }
        if !filter.isEmpty {
            let words = filter.words.trimmingCharacters(in: .whitespaces)
            stars = stars.filter { star in
                (filter.categories.isEmpty || filter.categories.contains(star.category)) && (filter.range?.contains(star.day) ?? true)
                    && (words.isEmpty || matches(star, words, ws))
            }
        }
        stars.sort { ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString) }
        return Constellation(stars: stars, links: links(stars, startingOn: first), weeks: weeks(stars, startingOn: first))
    }

    private static func matches(_ star: Star, _ words: String, _ ws: Workspace) -> Bool {
        var texts = [star.title]
        if case .session(let id) = star.source {
            texts.append(ws.sessions[id: id]?.note ?? "")
            for memory in ws.memories where memory.sessionID == id { texts += [memory.title, memory.note] }
        }
        return texts.contains { $0.localizedStandardContains(words) }
    }

    /// Milestones that have been met, with the day it happened.
    static func reached(_ ws: Workspace) -> [(Milestone, LocalDay)] {
        ws.milestones.compactMap { milestone in
            let moments = ws.sessions.filter { $0.isMoment && $0.activity.goalID == milestone.goalID }.sorted { ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString) }
            switch milestone.rule {
            case .personal:
                return milestone.confirmedAt.map { (milestone, milestone.confirmedDay ?? LocalDay($0, in: .current)) }
            case .sessions(let count, let ids):
                let matching = ids.isEmpty ? moments : moments.filter { ids.contains($0.activity.activityID ?? "") }
                return count > 0 && matching.count >= count ? (milestone, matching[count - 1].day) : nil
            case .minutes(let target):
                var total = 0
                for moment in moments { total += moment.confirmedSeconds ?? 0; if total / 60 >= target { return (milestone, moment.day) } }
                return nil
            case .memories(let target):
                let matching = ws.memories.filter { $0.goalID == milestone.goalID }.sorted { ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString) }
                return target > 0 && matching.count >= target ? (milestone, matching[target - 1].day) : nil
            }
        }
    }

    /// Few lines, each with a reason: a star joins the last one of its own kind that week.
    /// The first of each kind joins its nearest earlier neighbor, so a week reads as one figure.
    static func links(_ stars: [Star], startingOn first: Weekday) -> [StarLink] {
        var result: [StarLink] = []
        for (_, week) in Dictionary(grouping: stars, by: { weekNumber($0.day, startingOn: first) }) {
            let ordered = week.sorted { ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString) }
            for (index, star) in ordered.enumerated() where index > 0 {
                let earlier = ordered[..<index]
                if let same = earlier.last(where: { $0.category == star.category }) { result.append(StarLink(from: same.id, to: star.id)); continue }
                let near = earlier.min { gap($0, star) < gap($1, star) }
                if let near, gap(near, star) < 170 { result.append(StarLink(from: near.id, to: star.id)) }
            }
        }
        return result.sorted { $0.id < $1.id }
    }

    private static func gap(_ a: Star, _ b: Star) -> CGFloat { hypot(a.place.x - b.place.x, a.place.y - b.place.y) }

    private static func weeks(_ stars: [Star], startingOn first: Weekday) -> [Constellation.Week] {
        let grouped = Dictionary(grouping: stars) { $0.day.weekStart(startingOn: first) }
        var lastMonth: Int?
        return grouped.keys.sorted().map { start in
            let month = start.components.year * 12 + start.components.month
            defer { lastMonth = month }
            return Constellation.Week(range: DayRange(start, start + 6), center: center(ofWeek: weekNumber(start, startingOn: first)), count: grouped[start]?.count ?? 0, startsMonth: month != lastMonth)
        }
    }
}

extension UUID {
    /// A stable number for drawing. `hashValue` changes on every launch.
    var seed: UInt64 { withUnsafeBytes(of: uuid) { $0.prefix(8).reduce(0) { $0 << 8 | UInt64($1) } } }
}
