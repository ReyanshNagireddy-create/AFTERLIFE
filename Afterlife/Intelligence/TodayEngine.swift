import Foundation

/// The words at the top of Today. Every sentence comes from records; none of them guess at a reason.
enum TodayEngine {
    static func greeting(hour: Int, name: String) -> String {
        let name = name.trimmingCharacters(in: .whitespaces)
        switch hour {
        case 5..<12: return name.isEmpty ? String(localized: "Good morning.") : String(localized: "Good morning, \(name).")
        case 12..<17: return name.isEmpty ? String(localized: "Good afternoon.") : String(localized: "Good afternoon, \(name).")
        case 17..<22: return name.isEmpty ? String(localized: "Good evening.") : String(localized: "Good evening, \(name).")
        default: return name.isEmpty ? String(localized: "Hello.") : String(localized: "Hello, \(name).")
        }
    }

    static func observation(_ ws: Workspace, today: LocalDay) -> String {
        if let last = ws.profile.previousOpenedDay, today - last >= 28 { return String(localized: "It’s good to see you again. Nothing to catch up on.") }
        let week = DayRange.week(containing: today, startingOn: ws.profile.weekStart)
        let moments = ws.moments(in: week)
        guard !moments.isEmpty else {
            return ws.confirmedSessions.isEmpty ? String(localized: "Your sky is empty for now. One small thing puts the first star in it.") : String(localized: "Nothing recorded this week yet.")
        }
        let count = Phrase.momentsThisWeek(moments.count)
        // A pattern needs at least four moments and a clear majority before it's worth saying.
        let parts = Dictionary(grouping: moments, by: \.dayPart).mapValues(\.count)
        if moments.count >= 4, let top = parts.max(by: { ($0.value, $1.key.rawValue) < ($1.value, $0.key.rawValue) }), top.value * 3 >= moments.count * 2 {
            switch top.key {
            case .morning: return String(localized: "\(count), most of them in the morning.")
            case .afternoon: return String(localized: "\(count), most of them in the afternoon.")
            case .evening: return String(localized: "\(count), most of them in the evening.")
            case .night: return String(localized: "\(count), most of them at night.")
            }
        }
        let done = moments.filter { $0.day == today }.count
        if done == moments.count { return String(localized: "\(Phrase.moments(done)) today.") }
        if done > 0 { return String(localized: "\(count), \(done) of them today.") }
        return String(localized: "\(count).")
    }
}
