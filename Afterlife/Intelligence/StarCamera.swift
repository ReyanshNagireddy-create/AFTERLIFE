import CoreGraphics
import Foundation

/// Where someone is looking in the constellation. Plain math, so panning and zooming can be tested.
struct StarCamera: Equatable, Sendable {
    /// The spot in the sky at the middle of the screen.
    var center: CGPoint
    var zoom: Double

    static let zooms = 0.32...3.0
    enum Level: Equatable, Sendable { case months, weeks, stars }

    /// What is worth naming at this distance.
    var level: Level { zoom < 0.62 ? .months : zoom < 1.45 ? .weeks : .stars }

    /// Near stars slide a little faster than far ones, but every star sits exactly in place when its own week is centered.
    func screen(_ place: CGPoint, depth: Double = 0.5, in size: CGSize) -> CGPoint {
        let week = ConstellationEngine.center(ofWeek: Int((place.y / ConstellationEngine.week.height).rounded()))
        let near = (depth - 0.5) * 0.10
        let x: Double = place.x - center.x + (week.x - center.x) * near
        let y: Double = place.y - center.y + (week.y - center.y) * near
        return CGPoint(x: size.width / 2 + x * zoom, y: size.height / 2 + y * zoom)
    }

    /// The other way round, for a star of middling depth.
    func world(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: center.x + (point.x - size.width / 2) / zoom, y: center.y + (point.y - size.height / 2) / zoom)
    }

    func panned(by distance: CGSize) -> StarCamera {
        StarCamera(center: CGPoint(x: center.x - distance.width / zoom, y: center.y - distance.height / zoom), zoom: zoom)
    }

    /// Keeps whatever is under the fingers under the fingers.
    func zoomed(to value: Double, around point: CGPoint, in size: CGSize) -> StarCamera {
        let next = min(Self.zooms.upperBound, max(Self.zooms.lowerBound, value)), held = world(point, in: size)
        return StarCamera(center: CGPoint(x: held.x - (point.x - size.width / 2) / next, y: held.y - (point.y - size.height / 2) / next), zoom: next)
    }

    /// Stays near the weeks that have stars, so nobody gets lost in the dark.
    func kept(inside weeks: ClosedRange<Int>) -> StarCamera {
        let first = ConstellationEngine.center(ofWeek: weeks.lowerBound), last = ConstellationEngine.center(ofWeek: weeks.upperBound), side = 190.0
        return StarCamera(center: CGPoint(x: min(side, max(-side, center.x)), y: min(last.y + 90, max(first.y - 90, center.y))), zoom: zoom)
    }

    /// Where the sky opens: the newest week with a star in it. After time away, that's where someone's stars are.
    static func home(_ weeks: [Constellation.Week], thisWeek: Int, startingOn first: Weekday) -> Int {
        weeks.last.map { min(thisWeek, ConstellationEngine.weekNumber($0.range.first, startingOn: first)) } ?? thisWeek
    }

    /// One week, filling the width with a little room around it.
    static func week(_ number: Int, in size: CGSize) -> StarCamera {
        let fit = Double(size.width) / (ConstellationEngine.week.width + 44)
        return StarCamera(center: ConstellationEngine.center(ofWeek: number), zoom: min(1.4, max(0.7, fit)))
    }

    /// The star a finger meant. Small stars still get a full-size target.
    func star(at point: CGPoint, from stars: [Star], in size: CGSize) -> Star? {
        var best: (star: Star, distance: Double)?
        for star in stars {
            let place = screen(star.place, depth: star.depth, in: size), distance = Double(hypot(place.x - point.x, place.y - point.y))
            if distance < 30, distance < best?.distance ?? .infinity { best = (star, distance) }
        }
        return best?.star
    }
}

/// The stars of any stretch of time laid out left to right, for recaps, lists and shared pictures.
struct StarSpread: Equatable, Sendable {
    struct Mark: Equatable, Sendable, Identifiable {
        var id: UUID
        var category: StarCategory
        /// From 0 to 1 across and down.
        var place: CGPoint
        var size: CGFloat
        var hasPhoto = false
    }
    var marks: [Mark]
    /// Pairs of positions in `marks`.
    var lines: [Line]
    struct Line: Equatable, Sendable { var from: Int; var to: Int }
    static let empty = StarSpread(marks: [], lines: [])
}

extension ConstellationEngine {
    static func spread(_ ws: Workspace, over range: DayRange) -> StarSpread {
        let sky = make(ws, filter: StarFilter(range: range)), days = Double(max(1, range.last - range.first + 1))
        let marks = sky.stars.map { star in
            var random = SeededGenerator(seed: star.id.seed ^ 0x9E37_79B9)
            func unit() -> Double { Double(random.next() >> 11) / Double(1 << 53) }
            let x = (Double(star.day - range.first) + 0.2 + 0.6 * unit()) / days, y = 0.08 + 0.84 * unit()
            return StarSpread.Mark(id: star.id, category: star.category, place: CGPoint(x: 0.07 + 0.86 * x, y: y), size: 5 + min(3.5, sqrt(CGFloat(max(1, star.minutes))) * 0.45), hasPhoto: star.hasPhoto)
        }
        // A year has too many stars for lines to mean anything.
        guard days <= 31 else { return StarSpread(marks: marks, lines: []) }
        let index = Dictionary(uniqueKeysWithValues: marks.enumerated().map { ($1.id, $0) })
        return StarSpread(marks: marks, lines: sky.links.compactMap { link in index[link.from].flatMap { a in index[link.to].map { StarSpread.Line(from: a, to: $0) } } })
    }
}
