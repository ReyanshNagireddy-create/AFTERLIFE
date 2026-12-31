import Foundation

/// The only data the widget can see. Generic unless the person opts in, and never notes, photos,
/// experiments or phone-use figures.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    var schema = 1
    var updatedAt: Date
    /// The next planned title, present only after opting in.
    var nextTitle: String?
    var nextMinutes: Int?
    var minutesChoice: Int
    /// Day the plan belongs to, as a day count, so yesterday's plan is never shown as today's.
    var dayNumber: Int

    /// Each app has its own address so both can be installed side by side.
    #if CONNECTED
    static let scheme = "afterlife-connected"
    #else
    static let scheme = "afterlife"
    #endif

    /// Whole days since 1 January 1970 on the local calendar. Matches `LocalDay.number`.
    static func dayNumber(_ date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        return Int(((utc.date(from: parts)?.timeIntervalSince1970 ?? 0) / 86_400).rounded())
    }

    static let fileName = "today-widget.json"

    static func location(group: String?) -> URL? {
        guard let group, !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appending(path: fileName)
    }

    static var groupIdentifier: String? { Bundle.main.object(forInfoDictionaryKey: "AfterlifeAppGroup") as? String }

    static func read(from url: URL?) -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url), data.count < 16_384,
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data), snapshot.schema == 1 else { return nil }
        return snapshot
    }
}

/// Decides what the widget says. Kept apart from WidgetKit so it can be tested.
enum TodayTimeline {
    static func isCurrent(_ snapshot: WidgetSnapshot, dayNumber: Int) -> Bool { snapshot.dayNumber == dayNumber && snapshot.nextTitle != nil }
}
