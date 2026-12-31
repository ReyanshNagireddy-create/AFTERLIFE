import Foundation

enum Area: String, Codable, CaseIterable, Sendable, Identifiable {
    case study, create, move, build, friends, rest, custom
    var id: String { rawValue }
}

enum EnergyLevel: Int, Codable, CaseIterable, Sendable, Identifiable, Comparable {
    case low = 1, medium, high
    var id: Int { rawValue }
    static func < (a: EnergyLevel, b: EnergyLevel) -> Bool { a.rawValue < b.rawValue }
}

enum PlaceContext: String, Codable, CaseIterable, Sendable, Identifiable {
    case anywhere, home, away, quiet
    var id: String { rawValue }
}

/// The time-of-day groups the learning model compares.
enum DayPart: String, Codable, CaseIterable, Sendable, Identifiable {
    case morning, afternoon, evening, night
    var id: String { rawValue }

    init(hour: Int) {
        switch hour {
        case 5..<12: self = .morning
        case 12..<17: self = .afternoon
        case 17..<22: self = .evening
        default: self = .night
        }
    }

    init(_ date: Date, in timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.init(hour: calendar.component(.hour, from: date))
    }
}

/// When someone usually has a little time.
enum FreeWindow: String, Codable, CaseIterable, Sendable, Identifiable {
    case beforeDay, afternoon, evening, weekend, noSchedule
    var id: String { rawValue }
}

enum GoalPriority: Int, Codable, CaseIterable, Sendable, Identifiable {
    case low = 1, normal, high
    var id: Int { rawValue }
}

enum Outcome: String, Codable, CaseIterable, Sendable, Identifiable {
    case done, partly, skipped
    var id: String { rawValue }
}

enum WorthRating: String, Codable, CaseIterable, Sendable, Identifiable {
    case yes, unsure, no
    var id: String { rawValue }
}

enum SessionStatus: String, Codable, Sendable {
    case planned, running, paused, awaitingReview, finished, canceled
    var isOpen: Bool { self == .running || self == .paused || self == .awaitingReview }
}

enum PlanStatus: String, Codable, Sendable {
    case planned, done, skipped
    /// A repeating item removed for one day. Kept so it is not created again.
    case removed
}

enum UsageCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case social, video, games, messages, reading, browsing, other
    var id: String { rawValue }
}

enum UsagePurpose: String, Codable, CaseIterable, Sendable, Identifiable {
    case learning, creating, connecting, entertainment, rest, unplanned, unsure
    var id: String { rawValue }
}

enum Appearance: String, Codable, CaseIterable, Sendable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
}
