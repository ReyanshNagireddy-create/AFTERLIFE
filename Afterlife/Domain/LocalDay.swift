import Foundation

/// A civil calendar day with no time zone attached.
///
/// Stored as a day count so arithmetic never crosses a daylight saving change. A session keeps
/// the day it happened on, even if the person later opens the app in another time zone.
struct LocalDay: Hashable, Comparable, Codable, Sendable {
    /// Days since 1 January 1970 in the proleptic Gregorian calendar.
    let number: Int

    init(number: Int) { self.number = number }

    init(year: Int, month: Int, day: Int) {
        // Howard Hinnant's days-from-civil algorithm.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let shifted = (month + 9) % 12
        let dayOfYear = (153 * shifted + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        number = era * 146_097 + dayOfEra - 719_468
    }

    init(_ date: Date, in timeZone: TimeZone) {
        let parts = Self.calendar(timeZone).dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    init(from decoder: Decoder) throws {
        number = try decoder.singleValueContainer().decode(Int.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(number)
    }

    var components: (year: Int, month: Int, day: Int) {
        let z = number + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let mp = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * mp + 2) / 5 + 1
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }

    var weekday: Weekday {
        // 1 January 1970 was a Thursday.
        Weekday(rawValue: ((number % 7 + 7) % 7 + 4) % 7 + 1) ?? .sunday
    }

    static func < (a: LocalDay, b: LocalDay) -> Bool { a.number < b.number }
    static func + (day: LocalDay, offset: Int) -> LocalDay { LocalDay(number: day.number + offset) }
    static func - (day: LocalDay, offset: Int) -> LocalDay { LocalDay(number: day.number - offset) }
    static func - (a: LocalDay, b: LocalDay) -> Int { a.number - b.number }

    /// The first instant of the day. Uses the calendar, because midnight can be skipped.
    func start(in timeZone: TimeZone) -> Date {
        date(minuteOfDay: 0, in: timeZone)
    }

    /// The instant a wall clock shows `minuteOfDay`. A time skipped by daylight saving resolves
    /// to the next valid one.
    func date(minuteOfDay: Int, in timeZone: TimeZone) -> Date {
        let c = components
        let calendar = Self.calendar(timeZone)
        let parts = DateComponents(year: c.year, month: c.month, day: c.day,
                                   hour: minuteOfDay / 60, minute: minuteOfDay % 60)
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: Double(number) * 86_400)
    }

    /// ISO form used only in shared files, never as an identifier.
    var isoString: String {
        let c = components
        return String(format: "%04d-%02d-%02d", c.year, c.month, c.day)
    }

    init?(isoString: String) {
        let parts = isoString.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1900...2200).contains(y), (1...12).contains(m), (1...31).contains(d) else { return nil }
        self.init(year: y, month: m, day: d)
        let c = components
        guard c.year == y, c.month == m, c.day == d else { return nil }
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

enum Weekday: Int, Codable, CaseIterable, Sendable, Identifiable, Comparable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    var id: Int { rawValue }
    static func < (a: Weekday, b: Weekday) -> Bool { a.rawValue < b.rawValue }
    static let weekdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    static let everyDay = Set(Weekday.allCases)

    /// The seven days in reading order for a chosen first day of the week.
    static func ordered(startingOn first: Weekday) -> [Weekday] {
        (0..<7).compactMap { Weekday(rawValue: (first.rawValue - 1 + $0) % 7 + 1) }
    }
}

extension LocalDay {
    func weekStart(startingOn first: Weekday) -> LocalDay {
        self - (weekday.rawValue - first.rawValue + 7) % 7
    }

    var monthStart: LocalDay {
        let c = components
        return LocalDay(year: c.year, month: c.month, day: 1)
    }

    var yearStart: LocalDay { LocalDay(year: components.year, month: 1, day: 1) }

    func addingMonths(_ count: Int) -> LocalDay {
        let c = components
        let total = c.year * 12 + (c.month - 1) + count
        let year = Int((Double(total) / 12).rounded(.down))
        return LocalDay(year: year, month: total - year * 12 + 1, day: 1)
    }
}

/// An inclusive range of days.
struct DayRange: Hashable, Codable, Sendable {
    var first: LocalDay
    var last: LocalDay

    init(_ a: LocalDay, _ b: LocalDay) {
        first = min(a, b)
        last = max(a, b)
    }

    var count: Int { last - first + 1 }
    var days: [LocalDay] { (first.number...last.number).map(LocalDay.init(number:)) }
    func contains(_ day: LocalDay) -> Bool { day >= first && day <= last }

    static func week(containing day: LocalDay, startingOn first: Weekday) -> DayRange {
        let start = day.weekStart(startingOn: first)
        return DayRange(start, start + 6)
    }
}
