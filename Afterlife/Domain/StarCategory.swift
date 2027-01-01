import Foundation

/// The six kinds of light in the constellation. Every activity area belongs to one.
enum StarCategory: String, CaseIterable, Codable, Sendable, Identifiable, Comparable {
    // In the order their colors were checked, so neighbors in a chart always stay apart.
    case learning, creativity, growth, rest, relationships, milestone
    var id: String { rawValue }
    static func < (a: Self, b: Self) -> Bool { a.order < b.order }
    private var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    var title: String {
        switch self {
        case .learning: String(localized: "Learning")
        case .creativity: String(localized: "Creativity")
        case .growth: String(localized: "Personal growth")
        case .rest: String(localized: "Rest")
        case .relationships: String(localized: "Relationships")
        case .milestone: String(localized: "Milestones")
        }
    }

    /// The same shape the star has, so color is never the only clue.
    var symbol: String {
        switch self {
        case .learning: "diamond.fill"
        case .creativity: "sparkle"
        case .growth: "triangle.fill"
        case .rest: "moon.fill"
        case .relationships: "circle.fill"
        case .milestone: "star.fill"
        }
    }
}

extension Area {
    var category: StarCategory {
        switch self {
        case .study: .learning
        case .create: .creativity
        case .move, .build, .custom: .growth
        case .friends: .relationships
        case .rest: .rest
        }
    }
}
