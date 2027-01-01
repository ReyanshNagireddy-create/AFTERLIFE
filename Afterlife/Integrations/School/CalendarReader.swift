import EventKit
import Foundation

struct CalendarChoice: Identifiable, Equatable, Sendable { var id: String; var title: String }

struct CalendarEntry: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var calendar: String
    var due: DueMoment
}

/// Reads events only from calendars the person ticked, and only while they are choosing.
protocol CalendarReading: Sendable {
    func allow() async -> Bool
    func calendars() async -> [CalendarChoice]
    func entries(in ids: Set<String>, from start: Date, to end: Date) async -> [CalendarEntry]
}

actor SystemCalendar: CalendarReading {
    private let store = EKEventStore()

    func allow() async -> Bool { (try? await store.requestFullAccessToEvents()) ?? false }

    func calendars() -> [CalendarChoice] {
        store.calendars(for: .event).map { CalendarChoice(id: $0.calendarIdentifier, title: $0.title) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func entries(in ids: Set<String>, from start: Date, to end: Date) -> [CalendarEntry] {
        let chosen = store.calendars(for: .event).filter { ids.contains($0.calendarIdentifier) }
        guard !chosen.isEmpty else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: chosen)).prefix(500).map { event in
            let zone = event.timeZone ?? .current
            // An all-day event has no time, so it becomes a date-only deadline.
            let due = event.isAllDay ? DueMoment(day: LocalDay(event.startDate, in: .current), minute: nil, timeZoneID: nil)
                : DueMoment(day: LocalDay(event.endDate, in: zone), minute: CueLearner.minuteOfDay(event.endDate, zone), timeZoneID: zone.identifier)
            return CalendarEntry(id: "\(event.eventIdentifier ?? event.title ?? "")|\(event.startDate.timeIntervalSince1970)", title: event.title ?? "", calendar: event.calendar?.title ?? "", due: due)
        }
    }
}

struct NoCalendar: CalendarReading {
    func allow() async -> Bool { false }
    func calendars() async -> [CalendarChoice] { [] }
    func entries(in ids: Set<String>, from start: Date, to end: Date) async -> [CalendarEntry] { [] }
}
