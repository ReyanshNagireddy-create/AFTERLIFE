import SwiftUI

/// Every number for one week, each with what it means, what it's built from and what it leaves out.
struct ReportPage: View {
    @Environment(AppModel.self) private var model
    var range: DayRange
    var filter: ReplayFilter
    var zone: TimeZone
    @State private var section = ReportSection.intent
    @State private var opened: ReportMetric?

    var body: some View {
        let report = ReportEngine.make(model.workspace, range: range, zone: zone, now: model.clock.read(), filter: filter)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { ForEach(ReportSection.allCases) { item in ChoiceChip(title: item.title, symbol: item.symbol, isSelected: section == item) { section = item } } }.padding(.horizontal, Metrics.margin)
                }
                .padding(.horizontal, -Metrics.margin)
                if report.isPartial { Text("The week isn’t over, so earlier weeks are cut at the same day and time.").font(.subheadline).foregroundStyle(Palette.secondary) }
                if section == .timing { HeatMap(heat: report.heat, range: range).surface(padding: 16) }
                VStack(spacing: 0) {
                    ForEach(report.metrics(section)) { metric in
                        Button { opened = metric } label: { MetricRow(metric: metric) }.buttonStyle(.plain).accessibilityIdentifier("metric")
                        Rectangle().fill(Palette.hairline).frame(height: 1)
                    }
                }
                ForEach(report.breakdowns.filter { $0.section == section }) { BreakdownBars(breakdown: $0, isDifference: $0.id == "overBy").surface(padding: 18) }
                // Drawn by iOS in its own process. Afterlife can show it here but never read it.
                if section == .coverage, model.screenTime.status != .notInBuild { ScreenTimeSection() }
            }
            .padding(.horizontal, Metrics.margin).padding(.bottom, 40)
        }
        .sheet(item: $opened) { MetricDetail(metric: $0, zone: zone).foregroundStyle(Palette.ink).presentationBackground(Palette.canvas).preferredColorScheme(.dark).presentationDetents([.medium, .large]) }
    }
}

private struct MetricRow: View {
    var metric: ReportMetric
    var body: some View {
        AdaptiveRow(alignment: .firstTextBaseline) {
            Text(metric.title).foregroundStyle(Palette.ink).multilineTextAlignment(.leading)
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 2) {
                Text(metric.text ?? String(localized: "Not enough")).font(.time(metric.text == nil ? .subheadline : .title3, weight: .medium)).foregroundStyle(metric.text == nil ? Palette.secondary : Palette.ink)
                if let change = metric.change, metric.value != nil { Text(metric.isSame(change) ? String(localized: "Same as last week") : String(localized: "\(metric.showChange(change)) from last week")).font(.time(.caption, weight: .regular)).foregroundStyle(Palette.secondary).multilineTextAlignment(.trailing) }
            }
        }
        .padding(.vertical, 12).frame(minHeight: 56).contentShape(.rect).accessibilityElement(children: .combine).accessibilityHint("Shows what it’s based on")
    }
}

private struct MetricDetail: View {
    @Environment(AppModel.self) private var model
    var metric: ReportMetric
    var zone: TimeZone
    var body: some View {
        NavigationStack {
            JournalList {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(metric.text ?? String(localized: "Not enough to work out")).font(.numeral(metric.text == nil ? 22 : 40)).minimumScaleFactor(0.6)
                        Text(metric.definition).foregroundStyle(Palette.secondary)
                    }
                    .padding(.vertical, 6)
                }
                Section {
                    LabeledContent("Based on") { Text("\(metric.base) \(metric.baseName)") }
                    LabeledContent("From") { Text(metric.source) }
                    if metric.isEstimate { LabeledContent("How sure") { Text("≈ Uses signals, which are close but not exact") } }
                    ForEach(metric.excluded, id: \.self) { item in LabeledContent("Left out") { Text(item) } }
                    if let previous = metric.previous { LabeledContent("Last week") { Text(metric.show(previous)).font(.time(.body)) } }
                    if let baseline = metric.baseline { LabeledContent("Average of the last 4 weeks") { Text(metric.show(baseline)).font(.time(.body)) } }
                }
                if !metric.records.isEmpty { Section("Records behind it") { ForEach(metric.records.prefix(100), id: \.self) { RecordLine(record: $0, zone: zone) } } }
            }
            .journalList().navigationTitle(metric.title).navigationBarTitleDisplayMode(.inline).toolbar { CloseButton() }
        }
    }
}

private struct RecordLine: View {
    @Environment(AppModel.self) private var model
    var record: ReportMetric.Record
    var zone: TimeZone
    var body: some View {
        switch record {
        case .plan(let id):
            if let plan = model.workspace.intents[id: id] { line(model.attention.purposeTitle(plan.purposeID), "\(Phrase.shortDate(plan.day)), \(Phrase.moment(plan.startedAt, .second, zone: zone))", plan.elapsedSeconds.map(Phrase.clockLength) ?? String(localized: "Unknown end")) }
        case .task(let id):
            if let task = model.workspace.tasks[id: id] { line(task.title, task.due.map { SchoolText.due($0, today: model.today) } ?? String(localized: "No due date"), SchoolEngine.state(task, now: model.clock.now, today: model.today).title) }
        case .event(let id):
            if let event = model.workspace.events.first(where: { $0.id == id }) { line(event.kind.title, "\(Phrase.shortDate(event.day)), \(Phrase.moment(event.occurredAt, event.precision, zone: zone, isEstimate: event.source == .automation))", event.source.title) }
        }
    }
    private func line(_ title: String, _ detail: String, _ value: String) -> some View {
        AdaptiveRow(alignment: .firstTextBaseline) { VStack(alignment: .leading, spacing: 2) { Text(title); Text(detail).font(.subheadline).foregroundStyle(Palette.secondary) }; Spacer(minLength: 8); Text(value).font(.time(.subheadline)).foregroundStyle(Palette.secondary) }.accessibilityElement(children: .combine)
    }
}

/// Lengths side by side. Over and under share one middle line, so the direction is a place and not only a color.
private struct BreakdownBars: View {
    var breakdown: ReportBreakdown
    var isDifference: Bool
    var body: some View {
        let most = breakdown.rows.map { abs(isDifference ? $0.seconds ?? 0 : $0.seconds ?? Double($0.count)) }.max() ?? 1
        VStack(alignment: .leading, spacing: 14) {
            Text(breakdown.title).font(.headline)
            ForEach(breakdown.rows) { row in
                let value = isDifference ? row.seconds ?? 0 : row.seconds ?? Double(row.count), share = most == 0 ? 0 : abs(value) / most
                VStack(alignment: .leading, spacing: 6) {
                    AdaptiveRow(alignment: .firstTextBaseline) { Text(row.title).font(.subheadline); Spacer(minLength: 8); Text(row.seconds.map { isDifference ? Phrase.signedLength($0) : Phrase.clockLength($0) + ", " + Phrase.times(row.count) } ?? Phrase.times(row.count)).font(.time(.subheadline, weight: .regular)).foregroundStyle(Palette.secondary) }
                    GeometryReader { space in
                        let half = space.size.width / 2
                        if isDifference {
                            Rectangle().fill(Palette.secondary.opacity(0.6)).frame(width: 1, height: 12).position(x: half, y: 4)
                            Capsule().fill(value > 0 ? Palette.solar : Palette.aurora).frame(width: max(3, half * share), height: 8).position(x: value > 0 ? half + max(3, half * share) / 2 : half - max(3, half * share) / 2, y: 4)
                        } else { Capsule().fill(Palette.aurora).frame(width: max(3, space.size.width * share), height: 8) }
                    }
                    .frame(height: 8)
                }
                .accessibilityElement(children: .combine)
            }
            if isDifference { HStack { Text("Shorter than planned"); Spacer(); Text("Longer") }.font(.caption).foregroundStyle(Palette.secondary).accessibilityHidden(true) }
        }
    }
}

private struct HeatMap: View {
    var heat: [[Double]]
    var range: DayRange
    var body: some View {
        let most = max(1, heat.joined().max() ?? 1)
        VStack(alignment: .leading, spacing: 10) {
            Text("When you were on your phone").font(.headline)
            Text("≈ Minutes in each hour, from plans and signals. An empty square means nothing was recorded.").font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            Grid(horizontalSpacing: 2, verticalSpacing: 3) {
                ForEach(Array(zip(range.days, heat)), id: \.0) { day, hours in
                    GridRow {
                        Text(Phrase.date(day, .dateTime.weekday(.narrow))).font(.caption).foregroundStyle(Palette.secondary).frame(width: 18, alignment: .leading)
                        ForEach(hours.indices, id: \.self) { hour in RoundedRectangle(cornerRadius: 3).fill(hours[hour] == 0 ? Palette.control.opacity(0.55) : Palette.aurora.opacity(0.22 + 0.78 * hours[hour] / most)).frame(height: 22) }
                    }
                    .accessibilityElement(children: .ignore).accessibilityLabel(Phrase.weekdayName(day)).accessibilityValue(hours.reduce(0, +) == 0 ? String(localized: "Nothing recorded") : String(localized: "About \(Phrase.spokenLength(hours.reduce(0, +))), most around \(Phrase.time(minuteOfDay: (hours.firstIndex(of: hours.max() ?? 0) ?? 0) * 60))"))
                }
            }
            HStack { Text("12 AM"); Spacer(); Text("6 AM"); Spacer(); Text("12 PM"); Spacer(); Text("6 PM"); Spacer(); Text("12 AM") }.font(.caption2).foregroundStyle(Palette.secondary).padding(.leading, 20).accessibilityHidden(true)
        }
    }
}
