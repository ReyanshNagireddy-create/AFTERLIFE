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

    /// The same number of days just before, when something was being recorded for all of them.
    private var earlier: InsightsSummary? {
        let before = DayRange(range.first - range.count, range.first - 1)
        guard let first = model.workspace.firstRecordedDay, first <= before.first else { return nil }
        return InsightsEngine.summarize(model.workspace, range: before, today: model.today)
    }

    var body: some View {
        let summary = InsightsEngine.summarize(model.workspace, range: range, today: model.today)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 34) {
                    rangePicker
                    Text(summary.headline).font(.title.weight(.semibold)).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity).accessibilityIdentifier("headline")
                    MinutesChart(summary: summary, earlier: earlier, selected: $selected)
                    ReplayCard()
                    if summary.moments > 0 { DayRhythm(summary: summary) }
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

/// Confirmed minutes by day, stacked by kind. Unknown days are marked, never drawn as zero.
private struct MinutesChart: View {
    var summary: InsightsSummary
    var earlier: InsightsSummary?
    @Binding var selected: LocalDay?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var touched: Int?
    @State private var showsTable = false
    @State private var compares = false

    private struct Slice: Identifiable { var day: LocalDay; var kind: StarCategory; var from: Double; var to: Double; var id: String { "\(day.number)\(kind.rawValue)" } }

    private var tallest: Double { Double(max(60, (summary.days + (compares ? earlier?.days ?? [] : [])).map(\.seconds).max() ?? 0)) / 60 }

    /// Built from the bottom in one fixed order, with a sliver of background between kinds.
    private var slices: [Slice] {
        let gap = tallest / 105
        return summary.days.flatMap { day in
            var kinds: [StarCategory: Double] = [:], top = 0.0
            for (area, seconds) in day.secondsByArea { kinds[area.category, default: 0] += Double(seconds) / 60 }
            return kinds.keys.sorted().map { kind in
                let from = top == 0 ? 0 : top + min(gap, (kinds[kind] ?? 0) / 2)
                top += kinds[kind] ?? 0
                return Slice(day: day.day, kind: kind, from: from, to: top)
            }
        }
    }

    var body: some View {
        let slices = slices, kinds = Set(slices.map(\.kind)).sorted()
        let focus = summary.days.first { $0.day.number == touched }, shown = focus?.seconds ?? summary.seconds
        VStack(alignment: .leading, spacing: 14) {
            AdaptiveRow(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(focus.map { Phrase.mediumDate($0.day) } ?? Phrase.range(summary.range)).font(.subheadline).foregroundStyle(Palette.secondary)
                    Text(Phrase.duration(shown)).font(.system(.largeTitle, weight: .light)).monospacedDigit()
                        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(shown))).animation(Motion.quick, value: shown).accessibilityIdentifier("totalTime")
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
                if let focus { RuleMark(x: .value("Day", focus.day.number)).foregroundStyle(Palette.hairline).lineStyle(StrokeStyle(lineWidth: 1)) }
                ForEach(slices) { slice in
                    BarMark(x: .value("Day", slice.day.number), yStart: .value("Minutes", slice.from), yEnd: .value("Minutes", slice.to), width: .fixed(barWidth))
                        .foregroundStyle(Palette.category(slice.kind))
                        .opacity(touched == nil || touched == slice.day.number ? 1 : 0.35)
                        .cornerRadius(3)
                }
                if compares, let earlier {
                    ForEach(earlier.days.filter { $0.seconds > 0 }) { day in
                        PointMark(x: .value("Day", day.day.number + summary.range.count), y: .value("Minutes", Double(day.seconds) / 60)).symbol { Capsule().fill(Palette.ink).frame(width: barWidth + 6, height: 2.5) }
                    }
                }
                ForEach(summary.days.filter { $0.state == .noRecords }) { day in
                    PointMark(x: .value("Day", day.day.number), y: .value("Minutes", 0)).symbol { Text(verbatim: "?").font(.caption2.weight(.semibold)).foregroundStyle(Palette.secondary).offset(y: -8) }
                }
            }
            .chartYScale(domain: 0...(tallest * 1.06))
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
            .frame(height: 220)
            .animation(reduceMotion ? nil : Motion.settle, value: summary).animation(reduceMotion ? nil : Motion.settle, value: compares)
            .sensoryFeedback(Touch.snap, trigger: touched)
            .onChange(of: summary.range) { touched = nil }
            // Seven day names stop fitting above this size. The table below grows all the way.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .modifier(DaySteps(value: spokenNow) { step($0) })
            .accessibilityIdentifier("minutesChart")

            if !kinds.isEmpty {
                FlowLayout(spacing: 14) {
                    ForEach(kinds) { kind in
                        HStack(spacing: 6) { StarMark(category: kind); Text(kind.title) }.font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                }
            }
            if let earlier, summary.seconds > 0 || earlier.seconds > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Compare with the \(Phrase.days(summary.range.count)) before", isOn: $compares).frame(minHeight: 44).accessibilityIdentifier("compare")
                    if compares {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Capsule().fill(Palette.ink).frame(width: 18, height: 2.5).offset(y: -5).accessibilityHidden(true)
                            Text("\(Phrase.range(earlier.range)): \(Phrase.duration(earlier.seconds)), \(Phrase.moments(earlier.moments)). \(difference(earlier))").font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .transition(.opacity)
                    }
                }
            }
            notes
            Button(showsTable ? "Hide table" : "Show as a table") { withAnimation(Motion.settle) { showsTable.toggle() } }.buttonStyle(TextButtonStyle()).accessibilityIdentifier("toggleTable")
            if showsTable { table }
        }
    }

    /// The difference as plain arithmetic. More isn't called better, and less isn't called worse.
    private func difference(_ earlier: InsightsSummary) -> String {
        let gap = summary.seconds - earlier.seconds
        if abs(gap) < 60 { return String(localized: "About the same in total.") }
        return gap > 0 ? String(localized: "This range has \(Phrase.duration(gap)) more.") : String(localized: "This range has \(Phrase.duration(-gap)) less.")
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

    private var spokenNow: String {
        if let day = summary.days.first(where: { $0.day.number == touched }) { return spoken(day) }
        return spoken
    }

    private func step(_ direction: AccessibilityAdjustmentDirection) {
        let first = summary.range.first.number, last = summary.range.last.number
        switch direction {
        case .increment: touched = touched.map { min(last, $0 + 1) } ?? first
        case .decrement: touched = touched.map { max(first, $0 - 1) } ?? last
        @unknown default: break
        }
    }

    /// One day, with what it was made of.
    private func spoken(_ day: DaySummary) -> String {
        let date = Phrase.date(day.day, .dateTime.weekday(.wide).month(.wide).day())
        if day.state == .noRecords { return String(localized: "\(date). Nothing recorded.") }
        var kinds: [StarCategory: Int] = [:]
        for (area, seconds) in day.secondsByArea { kinds[area.category, default: 0] += seconds }
        let parts = kinds.keys.sorted().map { "\($0.title) \(Phrase.spokenDuration(kinds[$0] ?? 0))" }
        return ([date, Phrase.spokenDuration(day.seconds)] + (parts.count > 1 ? parts : parts.isEmpty ? [] : [kinds.keys.first?.title ?? ""])).joined(separator: ". ")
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

/// Each day as a line from midnight to midnight, with every activity where it happened.
private struct DayRhythm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var summary: InsightsSummary
    @State private var picked: UUID?
    @State private var drawn = 0.0

    private struct Mark: Identifiable { var id: UUID; var day: LocalDay; var minute: Double; var length: Double; var kind: StarCategory; var title: String }
    private static let most = 28

    var body: some View {
        let days = Array(summary.range.days.filter { $0 <= model.today }.suffix(Self.most)), marks = marks(days)
        let row: CGFloat = days.count <= 7 ? 26 : 13, chosen = marks.first { $0.id == picked }
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(title: "When it happened")
                Text(chosen.map { "\($0.title), \(Phrase.shortDate($0.day)) at \(Phrase.time(minuteOfDay: Int($0.minute)))" } ?? (summary.range.count > Self.most ? String(localized: "The last 28 days of this range. Tap a mark to see what it was.") : String(localized: "Tap a mark to see what it was.")))
                    .font(.subheadline).foregroundStyle(Palette.secondary).contentTransition(.opacity).animation(Motion.quick, value: picked)
            }
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(days.enumerated()), id: \.element) { index, day in
                        Text(days.count <= 7 ? day.weekday.shortName : index % 7 == 0 ? Phrase.shortDate(day) : "").font(.caption).monospacedDigit().foregroundStyle(Palette.secondary).lineLimit(1).minimumScaleFactor(0.7).frame(width: 44, height: row, alignment: .leading)
                    }
                }
                VStack(spacing: 4) {
                    Canvas { context, size in draw(context, size, days, marks, row) }.frame(height: row * CGFloat(days.count))
                        .mask(alignment: .leading) { Rectangle().scaleEffect(x: drawn, anchor: .leading) }
                        .contentShape(.rect)
                        .overlay { GeometryReader { space in Color.clear.contentShape(.rect).onTapGesture { picked = nearest($0, space.size, days, marks, row) } } }
                    HStack(spacing: 0) {
                        ForEach([0, 6, 12, 18], id: \.self) { hour in Text(Phrase.time(minuteOfDay: hour * 60).replacingOccurrences(of: ":00", with: "")).frame(maxWidth: .infinity, alignment: .leading) }
                    }
                    .font(.caption2).foregroundStyle(Palette.secondary).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .accessibilityElement(children: .ignore).accessibilityLabel("When it happened").accessibilityValue(spoken(marks))
        }
        .sensoryFeedback(Touch.choose, trigger: picked)
        .onAppear { if reduceMotion { drawn = 1 } else { withAnimation(.easeOut(duration: 0.8)) { drawn = 1 } } }
    }

    private func marks(_ days: [LocalDay]) -> [Mark] {
        let shown = Set(days)
        return model.workspace.sessions.filter { $0.isMoment && shown.contains($0.day) }.map { session in
            let zone = TimeZone(identifier: session.timeZoneID) ?? model.clock.timeZone(), start = session.day.start(in: zone)
            return Mark(id: session.id, day: session.day, minute: min(1439, max(0, session.startedAt.timeIntervalSince(start) / 60)), length: Double(session.credit) / 60, kind: session.activity.area.category, title: session.activity.title)
        }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ days: [LocalDay], _ marks: [Mark], _ row: CGFloat) {
        for quarter in 0...4 {
            let x = min(size.width - 0.5, max(0.5, size.width * CGFloat(quarter) / 4))
            context.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: size.height)), with: .color(Palette.hairline))
        }
        let rows = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($1, $0) }), thick: CGFloat = row > 20 ? 10 : 7
        for mark in marks {
            guard let index = rows[mark.day] else { continue }
            let x: CGFloat = size.width * mark.minute / 1440, width: CGFloat = max(thick, size.width * mark.length / 1440)
            let frame = CGRect(x: x, y: row * (CGFloat(index) + 0.5) - thick / 2, width: width, height: thick), isPicked = mark.id == picked
            context.fill(Path(roundedRect: frame, cornerRadius: thick / 2, style: .continuous), with: .color(Palette.category(mark.kind).opacity(picked == nil || isPicked ? 1 : 0.4)))
            if isPicked { context.stroke(Path(roundedRect: frame.insetBy(dx: -3, dy: -3), cornerRadius: thick, style: .continuous), with: .color(Palette.ink), lineWidth: 1.5) }
        }
    }

    private func nearest(_ point: CGPoint, _ size: CGSize, _ days: [LocalDay], _ marks: [Mark], _ row: CGFloat) -> UUID? {
        var best: (id: UUID, gap: Double)?
        for mark in marks {
            guard let index = days.firstIndex(of: mark.day) else { continue }
            let x = Double(size.width) * (mark.minute + mark.length / 2) / 1440, y = Double(row) * (Double(index) + 0.5), gap = hypot(x - point.x, y - point.y)
            if gap < 32, gap < best?.gap ?? .infinity { best = (mark.id, gap) }
        }
        return best?.id == picked ? nil : best?.id
    }

    private func spoken(_ marks: [Mark]) -> String {
        let parts = Dictionary(grouping: marks) { DayPart(hour: Int($0.minute) / 60) }
        guard let top = parts.max(by: { ($0.value.count, $1.key.rawValue) < ($1.value.count, $0.key.rawValue) }) else { return "" }
        return String(localized: "\(top.value.count) of \(Phrase.moments(marks.count)) began in the \(top.key.title.lowercased()).")
    }
}

private struct GoalBreakdown: View {
    var summary: InsightsSummary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let longest = max(1, summary.goals.map(\.seconds).max() ?? 1)
        VStack(alignment: .leading, spacing: 18) {
            SectionTitle(title: "Where it went")
            ForEach(summary.goals) { goal in
                VStack(alignment: .leading, spacing: 7) {
                    AdaptiveRow(alignment: .firstTextBaseline) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) { StarMark(category: goal.area.category); Text(goal.title) }
                        Spacer(minLength: 0)
                        Text(Phrase.duration(goal.seconds)).font(.time(.body))
                    }
                    GeometryReader { proxy in
                        Capsule().fill(Palette.area(goal.area)).frame(width: max(8, proxy.size.width * CGFloat(goal.seconds) / CGFloat(longest)))
                    }
                    .frame(height: 8).accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue("\(Phrase.spokenDuration(goal.seconds)), \(Phrase.moments(goal.moments))")
            }
        }
        .animation(reduceMotion ? nil : Motion.settle, value: summary.goals)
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
struct ScreenTimeSection: View {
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

/// Makes a chart one control instead of a dozen slivers. Swiping up or down steps through the days, like dragging does.
private struct DaySteps: ViewModifier {
    var value: String
    var step: (AccessibilityAdjustmentDirection) -> Void
    func body(content: Content) -> some View {
        content.accessibilityElement(children: .ignore).accessibilityLabel("Confirmed minutes by day").accessibilityValue(value)
            .accessibilityHint("Swipe up or down for each day").accessibilityAdjustableAction(step)
    }
}
