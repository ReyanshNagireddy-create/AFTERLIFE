import Foundation

/// Shared wording for counts, times and dates. Plurals live in Localizable.xcstrings.
enum Phrase {
    static func moments(_ count: Int) -> String { String(localized: "\(count) moments") }
    static func momentsThisWeek(_ count: Int) -> String { String(localized: "\(count) moments this week") }
    static func days(_ count: Int) -> String { String(localized: "\(count) days") }
    static func weeks(_ count: Int) -> String { String(localized: "\(count) weeks") }
    static func sessions(_ count: Int) -> String { String(localized: "\(count) sessions") }
    static func times(_ count: Int) -> String { String(localized: "\(count) times") }
    static func minutes(_ count: Int) -> String { String(localized: "\(count) minutes") }
    static func records(_ count: Int) -> String { String(localized: "\(count) records") }
    static func photos(_ count: Int) -> String { String(localized: "\(count) photos") }

    /// "12 min" or "1 hr, 15 min". Rounds only here, never in storage.
    static func duration(_ seconds: Int) -> String {
        if seconds > 0 && seconds < 60 { return String(localized: "Under 1 min") }
        let rounded = Int((Double(seconds) / 60).rounded()) * 60
        guard rounded > 0 else { return Duration.seconds(0).formatted(.units(allowed: [.minutes], width: .abbreviated)) }
        return Duration.seconds(rounded).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    static func spokenDuration(_ seconds: Int) -> String {
        Duration.seconds(Int((Double(seconds) / 60).rounded()) * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }

    /// "9 hr" or "7.5 hr" for projections.
    static func hours(minutes: Double) -> String {
        let hours = (minutes / 60).formatted(.number.precision(.fractionLength(0...1)))
        return String(localized: "\(hours) hr")
    }

    static func countdown(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    static func points(_ value: Double) -> String {
        let number = value.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))).replacing("-", with: "−")
        return String(localized: "\(number) percentage points")
    }

    static func percent(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0...1))) }

    // MARK: Dates

    // Days carry no time zone, so they are formatted in UTC from a UTC noon.
    private static let utc = TimeZone(identifier: "UTC") ?? .gmt
    private static func noon(_ day: LocalDay) -> Date { day.date(minuteOfDay: 720, in: utc) }
    private static var style: Date.FormatStyle { Date.FormatStyle(timeZone: utc) }

    static func date(_ day: LocalDay, _ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = utc
        return noon(day).formatted(style)
    }

    static func shortDate(_ day: LocalDay) -> String { date(day, .dateTime.day().month(.abbreviated)) }
    static func mediumDate(_ day: LocalDay) -> String { date(day, .dateTime.weekday(.wide).day().month(.wide)) }
    static func fullDate(_ day: LocalDay) -> String { date(day, .dateTime.day().month(.wide).year()) }
    static func weekdayName(_ day: LocalDay) -> String { date(day, .dateTime.weekday(.wide)) }
    static func monthName(_ day: LocalDay) -> String { date(day, .dateTime.month(.wide).year()) }

    static func range(_ range: DayRange) -> String {
        let style = Date.IntervalFormatStyle(date: .omitted, time: .omitted, timeZone: utc).day().month(.abbreviated)
        return (noon(range.first)..<max(noon(range.last), noon(range.first).addingTimeInterval(1))).formatted(style)
    }

    static func relative(_ day: LocalDay, today: LocalDay) -> String {
        switch day - today {
        case 0: String(localized: "Today")
        case -1: String(localized: "Yesterday")
        case 1: String(localized: "Tomorrow")
        case 2...6: weekdayName(day)
        default: shortDate(day)
        }
    }

    static func time(minuteOfDay: Int) -> String {
        LocalDay(number: 0).date(minuteOfDay: minuteOfDay, in: utc)
            .formatted(Date.FormatStyle(timeZone: utc).hour().minute())
    }
}
