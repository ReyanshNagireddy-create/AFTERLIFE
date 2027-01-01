import Foundation

/// The part of a day that is on screen. Pinching moves from the whole day down to seconds, and the
/// day itself is never made longer or shorter than it really was.
struct ReplayLens: Equatable, Sendable {
    enum Level: Sendable { case day, hour, minute, second }

    static let shortest = 30.0
    private(set) var bounds: Range<Date>
    private(set) var start: Date
    private(set) var length: Double

    init(_ bounds: Range<Date>) {
        self.bounds = bounds
        start = bounds.lowerBound
        length = bounds.upperBound.timeIntervalSince(bounds.lowerBound)
    }

    var end: Date { start.addingTimeInterval(length) }
    var isWhole: Bool { length >= bounds.upperBound.timeIntervalSince(bounds.lowerBound) - 1 }
    var level: Level { length > 6 * 3_600 ? .day : length > 20 * 60 ? .hour : length > 4 * 60 ? .minute : .second }

    func fraction(_ date: Date) -> Double { date.timeIntervalSince(start) / length }
    func date(at fraction: Double) -> Date { start.addingTimeInterval(fraction * length) }

    /// Zooms so the moment under the fingers stays under the fingers.
    mutating func zoom(to next: Double, around fraction: Double) {
        let anchor = date(at: fraction), whole = bounds.upperBound.timeIntervalSince(bounds.lowerBound)
        length = min(whole, max(Self.shortest, next))
        start = anchor.addingTimeInterval(-fraction * length)
        clamp()
    }

    mutating func pan(to next: Date) { start = next; clamp() }

    /// Moves only as far as needed to bring a moment into the middle part of the view.
    mutating func reveal(_ date: Date) {
        let place = fraction(date)
        guard place < 0.12 || place > 0.88 else { return }
        start = date.addingTimeInterval(-length / 2)
        clamp()
    }

    private mutating func clamp() {
        start = max(bounds.lowerBound, min(start, bounds.upperBound.addingTimeInterval(-length)))
    }

    /// Spacing between labels, in seconds. Always a round amount of clock time.
    var step: Double {
        let choices: [Double] = [5, 10, 15, 30, 60, 120, 300, 600, 900, 1_800, 3_600, 7_200, 10_800, 21_600]
        return choices.first { length / $0 <= 5.01 } ?? 21_600
    }

    /// Label positions on the local clock, so they stay on round times when the clock changes.
    func ticks(zone: TimeZone) -> [Date] {
        guard step >= 60 else {
            let first = (start.timeIntervalSinceReferenceDate / step).rounded(.up) * step
            return stride(from: first, through: end.timeIntervalSinceReferenceDate, by: step).map(Date.init(timeIntervalSinceReferenceDate:))
        }
        let day = LocalDay(bounds.lowerBound, in: zone)
        var result: [Date] = []
        for minute in stride(from: 0, through: 1_440, by: Int(step / 60)) {
            let date = minute == 1_440 ? (day + 1).start(in: zone) : day.date(minuteOfDay: minute, in: zone)
            if date >= start, date <= end, result.last.map({ $0 < date }) ?? true { result.append(date) }
        }
        return result
    }
}

/// What gets drawn: never more pieces than there are points across, however much was recorded.
enum ReplaySampler {
    struct Piece: Equatable, Sendable { var from: Double; var to: Double; var span: ReplaySpan }

    static func pieces(_ spans: [ReplaySpan], lens: ReplayLens, width: Double) -> [Piece] {
        var result: [Piece] = []
        for span in spans.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) where span.end >= lens.start && span.start <= lens.end {
            let from = max(-8, lens.fraction(span.start) * width), to = min(width + 8, lens.fraction(span.end) * width)
            // Only pieces too small to tell apart are joined, and only with their own kind.
            if let last = result.last, last.span.evidence == span.evidence, last.span.isSchool == span.isSchool, last.span.lane == span.lane, from - last.to < 0.5, to - last.from < 2 {
                result[result.count - 1].to = max(last.to, to)
            } else { result.append(Piece(from: from, to: to, span: span)) }
        }
        return result
    }
}
