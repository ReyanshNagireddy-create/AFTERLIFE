import Charts
import SwiftUI

enum InsightsRange: Hashable {
    case week, month, custom
}

struct InsightsView: View {
    @Environment(AppModel.self) private var model
    @State private var choice = InsightsRange.week
    @State private var from = Date()
    @State private var to = Date()
    @State private var selected: LocalDay?

    private var range: DayRange {
        switch choice {
        case .week: DayRange(model.today - 6, model.today)
        case .month: DayRange(model.today - 27, model.today)
        case .custom:
            DayRange(max(LocalDay(from, in: model.clock.timeZone()), model.today - 730), min(LocalDay(to, in: model.clock.timeZone()), model.today))
        }
    }

    var body: some View {
        let summary = InsightsEngine.summarize(model.workspace, range: range, today: model.today)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    rangePicker
                    Text(summary.headline).font(.title2.bold()).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("headline")
                    MinutesChart(summary: summary, selected: $selected)
                    if !summary.goals.isEmpty { GoalBreakdown(summary: summary) }
                    WeeklyTotals(summary: summary)
                    PatternsSection()
                    UsageSection(summary: summary)
                    ScreenTimeSection()
                }
                .padding(Metrics.margin).padding(.bottom, 24)
            }
            .pageBackground().navigationTitle("Insights").toolbar { SettingsButton() }
            .navigationDestination(item: $selected) { DayRecords(day: $0) }
        }
        .onAppear {
            guard choice != .custom else { return }
            to = model.clock.now
            from = to.addingTimeInterval(-13 * 86_400)
        }
    }

    private var rangePicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Range", selection: $choice) {
                Text("7 days").tag(InsightsRange.week)
                Text("28 days").tag(InsightsRange.month)
                Text("Custom").tag(InsightsRange.custom)
            }
            .pickerStyle(.segmented)
            if choice == .custom {
                DatePicker("From", selection: $from, in: ...to, displayedComponents: .date)
                DatePicker("To", selection: $to, in: from...max(from, model.clock.now), displayedComponents: .date)
            }
        }
    }
}

extension LocalDay: Identifiable { var id: Int { number } }

/// Confirmed minutes by day, stacked by area. Unknown days are marked, never drawn as zero.
private struct MinutesChart: View {
    var summary: InsightsSummary
    @Binding var selected: LocalDay?
    @State private var touched: Int?
    @State private var showsTable = false

    private struct Slice: Identifiable { var day: LocalDay; var area: Area; var minutes: Double; var id: String { "\(day.number)\(area.rawValue)" } }

    private var slices: [Slice] {
        summary.days.flatMap { day in
            Area.allCases.compactMap { area in day.secondsByArea[area].map { Slice(day: day.day, area: area, minutes: Double($0) / 60) } }
        }
    }

    var body: some View {
        let areas = Area.allCases.filter { area in summary.days.contains { $0.secondsByArea[area] != nil } }
        let focus = summary.days.first { $0.day.number == touched }
        VStack(alignment: .leading, spacing: 14) {
            AdaptiveRow(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(focus.map { Phrase.mediumDate($0.day) } ?? Phrase.range(summary.range)).font(.subheadline).foregroundStyle(Palette.secondary)
                    Text(Phrase.duration(focus?.seconds ?? summary.seconds)).font(.time(.title, weight: .bold)).accessibilityIdentifier("totalTime")
                }
                Spacer(minLength: 0)
                if let focus {
                    Button("See entries") { selected = focus.day }.buttonStyle(TextButtonStyle())
                } else {
                    Text(Phrase.moments(summary.moments)).font(.subheadline).foregroundStyle(Palette.secondary)
                }
            }
            .accessibilityElement(children: .contain)

            Chart {
                ForEach(slices) { slice in
                    BarMark(x: .value("Day", slice.day.number), y: .value("Minutes", slice.minutes), width: .fixed(barWidth))
                        .foregroundStyle(Palette.area(slice.area))
                        .opacity(touched == nil || touched == slice.day.number ? 1 : 0.4)
                        .cornerRadius(3)
                }
                ForEach(summary.days.filter { $0.state == .noRecords }) { day in
                    PointMark(x: .value("Day", day.day.number), y: .value("Minutes", 0)).symbol { Text(verbatim: "?").font(.caption2.weight(.semibold)).foregroundStyle(Palette.secondary).offset(y: -8) }
                }
            }
            .chartXScale(domain: Double(summary.range.first.number) - 0.6...Double(summary.range.last.number) + 0.6)
            .chartXAxis {
                AxisMarks(values: axisDays) { value in
                    AxisValueLabel(anchor: .top, collisionResolution: .disabled) { if let number = value.as(Int.self) { Text(label(LocalDay(number: number))).font(.caption).foregroundStyle(Palette.secondary) } }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(Palette.hairline)
                    AxisValueLabel { if let minutes = value.as(Double.self) { Text(minutes, format: .number.precision(.fractionLength(0))).font(.caption).foregroundStyle(Palette.secondary) } }
                }
            }
            .chartXSelection(value: Binding(get: { touched }, set: { if let day = $0 { touched = min(max(day, summary.range.first.number), summary.range.last.number) } }))
            .frame(height: 210)
            // Seven day names stop fitting above this size. The table below grows all the way.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityLabel("Confirmed minutes by day").accessibilityValue(spoken).accessibilityIdentifier("minutesChart")

            if !areas.isEmpty {
                FlowLayout(spacing: 14) {
                    ForEach(areas) { area in
                        HStack(spacing: 6) {
                            Image(systemName: area.symbol).foregroundStyle(Palette.area(area)).imageScale(.small).accessibilityHidden(true)
                            Text(area.title)
                        }
                        .font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                }
            }
            notes
            Button(showsTable ? "Hide table" : "Show as a table") { withAnimation(Motion.settle) { showsTable.toggle() } }.buttonStyle(TextButtonStyle()).accessibilityIdentifier("toggleTable")
            if showsTable { table }
        }
    }

    private var barWidth: CGFloat { summary.days.count <= 7 ? 24 : summary.days.count <= 31 ? 8 : 3 }

    private var axisDays: [Int] {
        let count = summary.range.count
        let step = count <= 7 ? 1 : count <= 31 ? 7 : max(14, count / 5)
        return stride(from: summary.range.first.number, through: summary.range.last.number, by: step).map { $0 }
    }

    private func label(_ day: LocalDay) -> String { summary.range.count <= 7 ? day.weekday.shortName : Phrase.shortDate(day) }

    @ViewBuilder private var notes: some View {
        VStack(alignment: .leading, spacing: 4) {
            if summary.unknownDays > 0 { Text("? means nothing was written down, which isn’t the same as zero.") }
            if summary.days.contains(where: { $0.state == .inProgress || $0.day == summary.range.last && $0.state == .recorded }) { Text("Today is still in progress.") }
            if summary.moments > 0 { Text("You rated \(summary.rated) of \(Phrase.moments(summary.moments)).") }
        }
        .font(.footnote).foregroundStyle(Palette.secondary)
    }

    private var spoken: String {
        let best = summary.days.max { $0.seconds < $1.seconds }
        guard let best, best.seconds > 0 else { return String(localized: "No confirmed minutes in this range.") }
        return String(localized: "\(Phrase.spokenDuration(summary.seconds)) in total. The most was \(Phrase.spokenDuration(best.seconds)) on \(Phrase.mediumDate(best.day)). Nothing was recorded on \(Phrase.days(summary.unknownDays)).")
    }

    private var table: some View {
        VStack(spacing: 0) {
            ForEach(summary.days.reversed()) { day in
                Button { selected = day.day } label: {
                    AdaptiveRow {
                        Text(Phrase.date(day.day, .dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                        Spacer(minLength: 0)
                        Text(day.state.text(seconds: day.seconds)).font(day.seconds > 0 ? .time(.body) : .body).foregroundStyle(day.seconds > 0 ? Palette.ink : Palette.secondary)
                        Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Palette.secondary).accessibilityHidden(true)
                    }
                    .frame(minHeight: 46).contentShape(.rect)
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
        .padding(.horizontal, 16).background(Palette.surface, in: .rect(cornerRadius: Metrics.smallCorner, style: .continuous))
    }
}

extension DayState {
    func text(seconds: Int) -> String {
        switch self {
        case .beforeStart: String(localized: "Before you started")
        case .noRecords: String(localized: "Not recorded")
        case .zero: String(localized: "0 min")
        case .recorded: Phrase.duration(seconds)
        case .inProgress: String(localized: "In progress")
        case .upcoming: String(localized: "Upcoming")
        }
    }
}

private struct GoalBreakdown: View {
    var summary: InsightsSummary
    var body: some View {
        let longest = max(1, summary.goals.map(\.seconds).max() ?? 1)
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(title: "Where it went")
            ForEach(summary.goals) { goal in
                VStack(alignment: .leading, spacing: 6) {
                    AdaptiveRow(alignment: .firstTextBaseline) {
                        AreaLabel(area: goal.area, title: goal.title)
                        Spacer(minLength: 0)
                        Text(Phrase.duration(goal.seconds)).font(.time(.body))
                    }
                    GeometryReader { proxy in
                        RoundedRectangle(cornerRadius: 4).fill(Palette.area(goal.area)).frame(width: max(4, proxy.size.width * CGFloat(goal.seconds) / CGFloat(longest)))
                    }
                    .frame(height: 8).accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue("\(Phrase.spokenDuration(goal.seconds)), \(Phrase.moments(goal.moments))")
            }
        }
    }
}

private struct WeeklyTotals: View {
    var summary: InsightsSummary
    var body: some View {
        if summary.weeks.count > 1 {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(title: "By week")
                ForEach(summary.weeks.reversed()) { week in
                    AdaptiveRow(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Phrase.range(DayRange(week.weekStart, week.weekStart + 6)))
                            if week.isPartial { Text("\(Phrase.days(week.daysCovered)) in this range").font(.footnote).foregroundStyle(Palette.secondary) }
                        }
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(week.hasRecords ? Phrase.duration(week.seconds) : String(localized: "Not recorded")).font(.time(.body))
                            if week.hasRecords { Text(Phrase.moments(week.moments)).font(.footnote).foregroundStyle(Palette.secondary) }
                        }
                    }
                    .padding(.vertical, 8).accessibilityElement(children: .combine)
                    Divider()
                }
            }
        }
    }
}

private struct PatternsSection: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let findings = PatternEngine.findings(model.workspace, today: model.today)
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "Patterns")
            if findings.isEmpty {
                EmptyNote(title: "Not enough to compare yet", message: "Afterlife compares things only after six days on each side, across three weeks. If you’re curious sooner, an experiment is a fairer test.") {
                    Button("See experiments") { model.tab = .experiments }.buttonStyle(TextButtonStyle())
                }
            }
            ForEach(findings) { finding in
                VStack(alignment: .leading, spacing: 12) {
                    Text(finding.area.map { "Worth your time, \($0.title)" } ?? "Worth your time, all areas").font(.headline)
                    side(finding.first)
                    side(finding.second)
                    Text("Each day counts once. \(Phrase.range(finding.range)). The days, moods and tasks may differ, so this doesn’t show that one caused the other.")
                        .font(.footnote).foregroundStyle(Palette.secondary)
                    HStack {
                        Button("Test it") { model.tab = .experiments; model.sheet = .experimentSetup(finding.kind == .shortLong ? "short" : "setup") }.buttonStyle(TextButtonStyle())
                        Spacer()
                        Button("Dismiss") { model.updateProfile { $0.dismissedPatterns.insert(finding.id) } }.buttonStyle(TextButtonStyle())
                    }
                }
                .surface()
            }
        }
    }

    private func side(_ side: PatternFinding.Side) -> some View {
        AdaptiveRow(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(side.name)
                Text("\(Phrase.days(side.days)) across \(Phrase.weeks(side.weeks))").font(.footnote).foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 0)
            Text(side.share, format: .percent.precision(.fractionLength(0))).font(.time(.title3))
        }
        .accessibilityElement(children: .combine)
    }
}

private struct UsageSection: View {
    @Environment(AppModel.self) private var model
    var summary: InsightsSummary
    @State private var showsEntries = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AdaptiveRow {
                SectionTitle(title: "Phone time")
                Text("Self-reported").font(.subheadline).foregroundStyle(Palette.secondary)
            }
            if summary.usage.isEmpty {
                EmptyNote(title: "Nothing noted", message: "Add an estimate when you want to think about how you use your phone. It never counts toward activity minutes.")
            } else {
                Text("Noted on \(Phrase.days(summary.usageDays)). Other phone time isn’t included.").font(.footnote).foregroundStyle(Palette.secondary)
                ForEach(UsagePurpose.allCases.filter { summary.usage[$0] != nil }) { purpose in
                    LabeledContent(purpose.title) { Text(Phrase.duration(summary.usage[purpose] ?? 0)).font(.time(.body)).foregroundStyle(Palette.ink) }
                }
                if let chance = InsightsEngine.opportunity(model.workspace, range: summary.range) {
                    Text("You marked \(Phrase.duration(chance.unplannedSeconds)) as unplanned. “\(chance.title)” takes about \(Phrase.duration(chance.minutes * 60)), so it would fit \(Phrase.times(chance.times)).")
                        .surface(padding: 16)
                }
                DisclosureGroup("Entries", isExpanded: $showsEntries) {
                    ForEach(model.workspace.reflections.filter { summary.range.contains($0.day) }.sorted { $0.day > $1.day }) { entry in
                        Button { model.sheet = .reflection(entry.id) } label: {
                            HStack { Text(Phrase.shortDate(entry.day)); Text(entry.purpose.title).foregroundStyle(Palette.secondary); Spacer(); Text(Phrase.duration(entry.seconds)).font(.time(.body)) }.frame(minHeight: 44).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .tint(Palette.action)
            }
            Button("Add phone time") { model.sheet = .reflection(nil) }.buttonStyle(QuietButtonStyle())
        }
    }
}

/// The optional system report. Drawn by an extension the app cannot read from.
private struct ScreenTimeSection: View {
    @Environment(AppModel.self) private var model
    @State private var days = 1
    @State private var picksScope = false
    @State private var isWorking = false

    var body: some View {
        let client = model.screenTime
        if client.status != .notInBuild && !model.isSample {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(title: "Screen Time")
                switch client.status {
                case .approved:
                    if client.hasScope, let report = client.report(days: days) {
                        Picker("Show", selection: $days) { Text("Today").tag(1); Text("Past 7 days").tag(7) }.pickerStyle(.segmented)
                        report.id(days).frame(minHeight: days == 1 ? 200 : 340)
                        Text("Drawn by iOS from Screen Time. Afterlife can’t read, save or learn from these numbers.").font(.footnote).foregroundStyle(Palette.secondary)
                    } else {
                        EmptyNote(title: "Choose what to include", message: "Pick the apps or categories you want to see here.")
                    }
                    Button("Choose apps") { picksScope = true }.buttonStyle(QuietButtonStyle())
                case .notAsked:
                    EmptyNote(title: "See your Screen Time here", message: "iOS will ask for permission. You can say no and keep adding estimates by hand.")
                    Button("Connect Screen Time") { isWorking = true; Task { await client.connect(); isWorking = false } }.buttonStyle(QuietButtonStyle()).disabled(isWorking).accessibilityIdentifier("connectScreenTime")
                case .denied:
                    EmptyNote(title: "Screen Time isn’t available here", message: "Permission is off. You can still add a reflection.")
                case .failed(let reason):
                    EmptyNote(title: "Screen Time isn’t available here", message: "\(reason) You can still add a reflection.")
                case .notInBuild: EmptyView()
                }
            }
            .background { client.scopePicker(isPresented: $picksScope) }
        }
    }
}

/// Everything recorded on one day, ready to correct.
struct DayRecords: View {
    @Environment(AppModel.self) private var model
    var day: LocalDay

    var body: some View {
        let sessions = model.workspace.confirmedSessions.filter { $0.day == day }.sorted { $0.startedAt < $1.startedAt }
        let reflections = model.workspace.reflections.filter { $0.day == day }
        JournalList {
            if sessions.isEmpty && reflections.isEmpty {
                EmptyNote(title: "Nothing written down", message: "That isn’t the same as nothing happening. You can still add something.")
            }
            if !sessions.isEmpty {
                Section("Activities") {
                    ForEach(sessions) { session in
                        Button { model.sheet = .editSession(session.id) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(session.activity.title)
                                    HStack(spacing: 10) {
                                        Text(session.outcome?.title ?? "")
                                        if let rating = session.rating { Text("Worth it: \(rating.title)") }
                                    }
                                    .font(.subheadline).foregroundStyle(Palette.secondary)
                                }
                                Spacer()
                                Text(Phrase.duration(session.credit)).font(.time(.body))
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityHint("Edits this entry").accessibilityIdentifier("entry")
                    }
                }
            }
            if !reflections.isEmpty {
                Section("Phone time, self-reported") {
                    ForEach(reflections) { entry in
                        Button { model.sheet = .reflection(entry.id) } label: { LabeledContent(entry.purpose.title, value: Phrase.duration(entry.seconds)) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .journalList().navigationTitle(Phrase.mediumDate(day)).navigationBarTitleDisplayMode(.inline)
    }
}
