import Foundation

// Names and symbols for the shared vocabulary. Symbols always appear beside text.

extension Area {
    var title: String {
        switch self {
        case .study: String(localized: "Study")
        case .create: String(localized: "Create")
        case .move: String(localized: "Move")
        case .build: String(localized: "Build")
        case .friends: String(localized: "Friends")
        case .rest: String(localized: "Rest")
        case .custom: String(localized: "Something else")
        }
    }

    var symbol: String {
        switch self {
        case .study: "book"
        case .create: "camera"
        case .move: "figure.walk"
        case .build: "hammer"
        case .friends: "person.2"
        case .rest: "leaf"
        case .custom: "sparkle"
        }
    }

    /// Editable examples offered while creating a goal.
    var examples: [(goal: String, action: String)] {
        switch self {
        case .study: [(String(localized: "Get comfortable with biology"), String(localized: "Review five vocabulary words")),
                      (String(localized: "Learn some Spanish"), String(localized: "Explain one idea in three sentences"))]
        case .create: [(String(localized: "Take better photos"), String(localized: "Photograph a reflection")),
                       (String(localized: "Write more"), String(localized: "Write one honest paragraph"))]
        case .move: [(String(localized: "Move most days"), String(localized: "Walk around the block")),
                     (String(localized: "Get better at my sport"), String(localized: "Organize practice clips"))]
        case .build: [(String(localized: "Finish my side project"), String(localized: "Write one small test")),
                      (String(localized: "Learn to make things"), String(localized: "Fix one annoying little thing"))]
        case .friends: [(String(localized: "See people more often"), String(localized: "Suggest a plan with a day and time")),
                        (String(localized: "Keep in touch"), String(localized: "Send someone a specific thank-you"))]
        case .rest: [(String(localized: "Rest without guilt"), String(localized: "Sit outside for a few minutes")),
                     (String(localized: "Slow evenings"), String(localized: "Make a warm drink and finish it"))]
        case .custom: []
        }
    }
}

extension EnergyLevel {
    var title: String {
        switch self {
        case .low: String(localized: "Low")
        case .medium: String(localized: "Medium")
        case .high: String(localized: "High")
        }
    }
}

extension PlaceContext {
    var title: String {
        switch self {
        case .anywhere: String(localized: "Anywhere")
        case .home: String(localized: "Home")
        case .away: String(localized: "Away")
        case .quiet: String(localized: "Somewhere quiet")
        }
    }
}

extension DayPart {
    var title: String {
        switch self {
        case .morning: String(localized: "Morning")
        case .afternoon: String(localized: "Afternoon")
        case .evening: String(localized: "Evening")
        case .night: String(localized: "Night")
        }
    }
}

extension FreeWindow {
    var title: String {
        switch self {
        case .beforeDay: String(localized: "Before school or work")
        case .afternoon: String(localized: "Afternoon")
        case .evening: String(localized: "Evening")
        case .weekend: String(localized: "Weekend")
        case .noSchedule: String(localized: "No fixed schedule")
        }
    }
}

extension GoalPriority {
    var title: String {
        switch self {
        case .low: String(localized: "Low")
        case .normal: String(localized: "Normal")
        case .high: String(localized: "High")
        }
    }
}

extension Outcome {
    var title: String {
        switch self {
        case .done: String(localized: "Done")
        case .partly: String(localized: "Partly")
        case .skipped: String(localized: "Skipped")
        }
    }
    var symbol: String {
        switch self {
        case .done: "checkmark"
        case .partly: "circle.lefthalf.filled"
        case .skipped: "arrow.uturn.right"
        }
    }
}

extension WorthRating {
    var title: String {
        switch self {
        case .yes: String(localized: "Yes")
        case .unsure: String(localized: "Unsure")
        case .no: String(localized: "No")
        }
    }
}

extension UsageCategory {
    var title: String {
        switch self {
        case .social: String(localized: "Social")
        case .video: String(localized: "Video")
        case .games: String(localized: "Games")
        case .messages: String(localized: "Messages")
        case .reading: String(localized: "Reading")
        case .browsing: String(localized: "Browsing")
        case .other: String(localized: "Other")
        }
    }
}

extension UsagePurpose {
    var title: String {
        switch self {
        case .learning: String(localized: "Learning")
        case .creating: String(localized: "Creating")
        case .connecting: String(localized: "Connecting")
        case .entertainment: String(localized: "Entertainment")
        case .rest: String(localized: "Rest")
        case .unplanned: String(localized: "Unplanned")
        case .unsure: String(localized: "Unsure")
        }
    }
}

extension Appearance {
    var title: String {
        switch self {
        case .system: String(localized: "Match phone")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }
}

extension Adherence {
    var title: String {
        switch self {
        case .followed: String(localized: "Yes")
        case .partly: String(localized: "Partly")
        case .notFollowed: String(localized: "No")
        }
    }
}

extension TrialCondition {
    var letter: String { self == .a ? "A" : "B" }
}

extension TrialMetric {
    var title: String {
        switch self {
        case .startedWithin15: String(localized: "Started within 15 minutes")
        case .startedWithin10: String(localized: "Started within 10 minutes")
        case .feltWorthwhile: String(localized: "Felt worth my time")
        case .yesNo: String(localized: "A yes or no question")
        case .minutes: String(localized: "Minutes spent")
        }
    }
}

extension AchievementKind {
    var title: String {
        switch self {
        case .firstReflection: String(localized: "First reflection")
        case .firstExperiment: String(localized: "First finished experiment")
        case .threeActivities: String(localized: "Three different activities in a week")
        case .firstMemory: String(localized: "First saved memory")
        case .chosenMilestone: String(localized: "A milestone you chose")
        }
    }
    var symbol: String {
        switch self {
        case .firstReflection: "text.bubble"
        case .firstExperiment: "arrow.left.arrow.right"
        case .threeActivities: "square.stack.3d.up"
        case .firstMemory: "photo"
        case .chosenMilestone: "flag"
        }
    }
}

extension Weekday {
    var shortName: String {
        let symbols = Calendar.current.shortStandaloneWeekdaySymbols
        return symbols.indices.contains(rawValue - 1) ? symbols[rawValue - 1] : ""
    }
    var name: String {
        let symbols = Calendar.current.standaloneWeekdaySymbols
        return symbols.indices.contains(rawValue - 1) ? symbols[rawValue - 1] : ""
    }
}
