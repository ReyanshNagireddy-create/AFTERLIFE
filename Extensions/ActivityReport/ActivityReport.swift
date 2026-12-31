import DeviceActivity
import SwiftUI
import _DeviceActivity_SwiftUI

/// Draws Screen Time figures inside Apple's sandbox. This target has no App Group and no
/// network use, so nothing it reads can reach the app.
@main
struct AfterlifeActivityReport: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        UsageScene(context: .today)
        UsageScene(context: .pastWeek)
    }
}

extension DeviceActivityReport.Context {
    static let today = Self("today")
    static let pastWeek = Self("pastWeek")
}

struct UsageScene: DeviceActivityReportScene {
    nonisolated let context: DeviceActivityReport.Context
    nonisolated var content: (UsageSummary) -> UsageView { return { UsageView(summary: $0) } }

    nonisolated func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> UsageSummary {
        var days: [Date: TimeInterval] = [:]
        var categories: [String: TimeInterval] = [:]
        for await device in data {
            for await segment in device.activitySegments {
                days[segment.dateInterval.start, default: 0] += segment.totalActivityDuration
                for await category in segment.categories {
                    categories[category.category.localizedDisplayName ?? String(localized: "Other"), default: 0] += category.totalActivityDuration
                }
            }
        }
        return UsageSummary(days: days.map { .init(start: $0.key, seconds: $0.value) }.sorted { $0.start < $1.start },
                            categories: categories.map { .init(name: $0.key, seconds: $0.value) }.sorted { ($1.seconds, $0.name) < ($0.seconds, $1.name) })
    }
}

struct UsageSummary: Equatable, Sendable {
    struct Day: Identifiable, Equatable, Sendable { var start: Date; var seconds: TimeInterval; var id: Date { start } }
    struct Category: Identifiable, Equatable, Sendable { var name: String; var seconds: TimeInterval; var id: String { name } }
    var days: [Day]
    var categories: [Category]
    /// No segments means iOS gave no measurement, which is different from zero minutes.
    var hasMeasurement: Bool { !days.isEmpty }
    var total: TimeInterval { days.reduce(0) { $0 + $1.seconds } }
}
