import Charts
import SwiftUI

struct UsageView: View {
    let summary: UsageSummary
    nonisolated init(summary: UsageSummary) { self.summary = summary }
    private var tint: Color { Color(uiColor: Self.accent) }
    private static let accent = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.494, green: 0.851, blue: 0.745, alpha: 1) : UIColor(red: 0.067, green: 0.396, blue: 0.345, alpha: 1) }

    var body: some View {
        if summary.hasMeasurement {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.text(summary.total)).font(.system(.title, design: .rounded, weight: .bold))
                    Text(summary.days.count > 1 ? "in the apps you chose, past 7 days" : "in the apps you chose, today").font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                if summary.days.count > 1 {
                    Chart(summary.days) { day in
                        BarMark(x: .value("Day", day.start, unit: .day), y: .value("Minutes", day.seconds / 60), width: .fixed(18)).foregroundStyle(tint).cornerRadius(4)
                            .accessibilityLabel(day.start.formatted(.dateTime.weekday(.wide))).accessibilityValue(Self.text(day.seconds))
                    }
                    .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true) } }
                    .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
                    .frame(height: 130)
                }
                ForEach(summary.categories.prefix(4)) { category in
                    LabeledContent(category.name, value: Self.text(category.seconds)).font(.subheadline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("No report available").font(.headline)
                Text("iOS hasn’t shared any measurements for these apps. That doesn’t mean zero.").font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private static func text(_ seconds: TimeInterval) -> String {
        Duration.seconds(Int((seconds / 60).rounded()) * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
