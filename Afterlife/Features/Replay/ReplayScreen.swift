import SwiftUI

/// Weekly Replay: seven days as seven lines of light, then the numbers behind them, then every record.
struct ReplayScreen: View {
    enum Page: String, CaseIterable, Identifiable { case week, numbers, records; var id: String { rawValue } }

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = Page.week
    @State private var range: DayRange?
    @State private var openDay: LocalDay?
    @State private var filter = ReplayFilter()
    @State private var showsExport = false
    @State private var flat = 0.0
    @Namespace private var space

    var body: some View {
        let zone = model.clock.timeZone(), current = ReportEngine.week(containing: model.today, model.workspace), shown = range ?? current
        NavigationStack {
            Group {
                if let day = openDay, page == .week {
                    ReplayDayPage(day: day, filter: filter, space: space, close: { withAnimation(reduceMotion ? nil : Motion.screen) { openDay = nil } }, move: { openDay = $0 }).transition(.opacity)
                } else {
                    VStack(spacing: 0) {
                        weekBar(shown, current)
                        Picker("Show", selection: $page) { Text("Week").tag(Page.week); Text("Numbers").tag(Page.numbers); Text("Records").tag(Page.records) }.pickerStyle(.segmented).padding(.horizontal, Metrics.margin).padding(.bottom, 10)
                        switch page {
                        case .week: WeekPage(range: shown, filter: filter, zone: zone, flat: flat, space: space) { day in withAnimation(reduceMotion ? nil : Motion.screen) { openDay = day } }
                        case .numbers: ReportPage(range: shown, filter: filter, zone: zone)
                        case .records: LedgerPage(range: shown, zone: zone)
                        }
                    }
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.canvas.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { model.replayDay = nil }.accessibilityIdentifier("closeReplay") }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    FilterMenu(filter: $filter)
                    Button("Export", systemImage: "square.and.arrow.up") { showsExport = true }.accessibilityIdentifier("exportReplay")
                }
            }
            .navigationTitle(openDay == nil ? "Weekly Replay" : "").navigationBarTitleDisplayMode(.inline)
        }
        .foregroundStyle(Palette.ink).tint(Palette.action)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showsExport) { ExportSheet(range: shown, zone: zone).foregroundStyle(Palette.ink).presentationBackground(Palette.canvas).preferredColorScheme(.dark) }
        .onAppear {
            if let day = model.replayDay { range = ReportEngine.week(containing: day, model.workspace) }
            // Today's arc arrives curled, then lies down as a line of the week.
            if reduceMotion { flat = 1 } else { withAnimation(.spring(duration: 0.75, bounce: 0.08).delay(0.18)) { flat = 1 } }
        }
        .accessibilityIdentifier("replay")
    }

    private func weekBar(_ shown: DayRange, _ current: DayRange) -> some View {
        HStack {
            Button("Previous week", systemImage: "chevron.left") { range = DayRange(shown.first - 7, shown.last - 7) }.buttonStyle(IconButtonStyle(tint: Palette.action))
            Spacer()
            Text(shown == current ? String(localized: "This week") : Phrase.range(shown)).font(.headline).contentTransition(.opacity)
            Spacer()
            Button("Next week", systemImage: "chevron.right") { range = DayRange(shown.first + 7, shown.last + 7) }.buttonStyle(IconButtonStyle(tint: Palette.action)).disabled(shown == current)
        }
        .padding(.horizontal, 12)
    }
}

// MARK: - The week

private struct WeekPage: View {
    @Environment(AppModel.self) private var model
    var range: DayRange
    var filter: ReplayFilter
    var zone: TimeZone
    var flat: Double
    var space: Namespace.ID
    var open: (LocalDay) -> Void

    var body: some View {
        let now = model.clock.read(), week = ReplayEngine.week(model.workspace, range: range, zone: zone, now: now.wall, filter: filter)
        let report = ReportEngine.make(model.workspace, range: range, zone: zone, now: now, filter: filter)
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(report.headline).font(.title.weight(.semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader).accessibilityIdentifier("replayHeadline")
                    Text(report.detail).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 10)
                VStack(spacing: 0) {
                    let from = RibbonHours.first(week)
                    ForEach(Array(week.days.enumerated()), id: \.element.id) { index, day in
                        Button { open(day.day) } label: { RibbonRow(day: day, today: model.today, index: index, from: from, flat: flat).matchedGeometryEffect(id: day.id, in: space) }.buttonStyle(.plain).disabled(day.coverage == .upcoming).accessibilityIdentifier("ribbon")
                    }
                    HourAxis(from: from).padding(.leading, RibbonRow.label).padding(.top, 2)
                }
                ReplayKey()
                TraceCard(range: range, zone: zone)
                NextWeekCard(report: report)
            }
            .padding(.horizontal, Metrics.margin).padding(.bottom, 40)
        }
    }
}

/// The hours a week is drawn over. Early morning is left out when nothing at all happened then.
enum RibbonHours {
    static func first(_ week: ReplayWeek) -> Double {
        let starts = week.days.flatMap { day in day.spans.map { max(0, $0.start.timeIntervalSince(day.start)) / 3600 } + day.marks.filter { $0.precision != .day }.map { max(0, $0.at.timeIntervalSince(day.start)) / 3600 } }
        return min(6, ((starts.min() ?? 6) / 3).rounded(.down) * 3)
    }
    static func window(_ day: ReplayDay, from first: Double) -> Range<Date> { day.start.addingTimeInterval(first * 3600)..<day.end }
}

struct HourAxis: View {
    var from: Double
    var body: some View {
        GeometryReader { space in
            let hours = stride(from: (from / 6).rounded(.up) * 6, to: 24, by: 6).map { $0 }
            ForEach(hours, id: \.self) { hour in
                let x = space.size.width * CGFloat((hour - from) / (24 - from))
                Text(Phrase.time(minuteOfDay: Int(hour) * 60).replacingOccurrences(of: ":00", with: "")).fixedSize().frame(width: 0, alignment: hour == from ? .leading : .center).position(x: hour == from ? x : x, y: 8)
            }
        }
        .frame(height: 16).font(.caption2.monospacedDigit()).foregroundStyle(Palette.secondary).dynamicTypeSize(...DynamicTypeSize.xLarge).accessibilityHidden(true)
    }
}

/// One day as one line. Unknown stretches stay a neutral dotted line rather than empty space.
struct RibbonRow: View, Animatable {
    static let label: CGFloat = 50
    var day: ReplayDay
    var today: LocalDay
    var index: Int
    /// The hour the line begins at.
    var from = 0.0
    /// 0 is curled like Today's arc, 1 lies flat.
    var flat: Double
    nonisolated var animatableData: Double { get { flat } set { flat = newValue } }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Phrase.date(day.day, .dateTime.weekday(.abbreviated))).font(.subheadline.weight(day.day == today ? .bold : .medium)).foregroundStyle(day.coverage == .upcoming ? Palette.secondary.opacity(0.6) : Palette.ink)
                Text(Phrase.date(day.day, .dateTime.day())).font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.7).frame(width: Self.label, alignment: .leading)
            Canvas { context, size in draw(context, size) }
            .frame(height: 50)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore).accessibilityLabel(Phrase.mediumDate(day.day)).accessibilityValue(summary).accessibilityHint("Opens the day")
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let curl: CGFloat = CGFloat(1 - flat) * (34 + CGFloat(index) * 5), width = size.width
        RibbonLight.draw(day, from: from, y: size.height / 2, thick: 14, width: width, in: context) { x in -curl * sin(.pi * x / max(1, width)) }
    }

    private var summary: String {
        if day.coverage == .upcoming { return String(localized: "Not yet") }
        let phone = ReplayEngine.total(ReplayEngine.phone(day.spans)), work = ReplayEngine.total(day.spans.filter { $0.lane == .work && $0.evidence == .recorded }.map { ($0.start, $0.end) })
        var parts: [String] = []
        if phone > 0 { parts.append(String(localized: "about \(Phrase.spokenLength(phone)) on the phone")) }
        if work > 0 { parts.append(String(localized: "\(Phrase.spokenLength(work)) working")) }
        let done = day.marks.filter { $0.kind == .turnedIn }.count
        if done > 0 { parts.append(String(localized: "\(done) turned in")) }
        return parts.isEmpty ? String(localized: "Nothing recorded") : parts.formatted(.list(type: .and))
    }
}

/// The light itself: a dim band for the day, brighter where something is known.
enum RibbonLight {
    static func draw(_ day: ReplayDay, from first: Double, y: CGFloat, thick: CGFloat, width: CGFloat, showsPlans: Bool = true, in context: GraphicsContext, lift: (CGFloat) -> CGFloat = { _ in 0 }) {
        let window = RibbonHours.window(day, from: first), lens = ReplayLens(window), length = window.upperBound.timeIntervalSince(window.lowerBound)
        let isSure = day.coverage == .confirmed, isAhead = day.coverage == .upcoming
        var base = Path()
        for step in 0...48 {
            let x: CGFloat = width * CGFloat(step) / 48, point = CGPoint(x: x, y: y + lift(x))
            if step == 0 { base.move(to: point) } else { base.addLine(to: point) }
        }
        // Days nobody confirmed are only a dotted line: unknown, not empty.
        if isSure { context.stroke(base, with: .linearGradient(Gradient(colors: [.white.opacity(0.03), .white.opacity(0.10), .white.opacity(0.03)]), startPoint: .zero, endPoint: CGPoint(x: width, y: 0)), style: StrokeStyle(lineWidth: thick, lineCap: .round)) }
        context.stroke(base, with: .color(Palette.secondary.opacity(isAhead ? 0.16 : isSure ? 0.45 : 0.4)), style: StrokeStyle(lineWidth: 1, dash: isSure ? [] : [1.5, 4]))
        let pieces = ReplaySampler.pieces(day.spans, lens: lens, width: width)
        for piece in pieces where piece.span.lane == .routine {
            let from = max(0, piece.from), to = min(width, piece.to)
            context.fill(Path(roundedRect: CGRect(x: from, y: y - thick / 2 + lift((from + to) / 2), width: max(1, to - from), height: thick), cornerRadius: thick / 3, style: .continuous), with: .color(Palette.secondary.opacity(isAhead ? 0.05 : 0.13)))
        }
        // Work lies under phone time, so an overlap shows both.
        let lit = pieces.filter { $0.span.lane != .routine && $0.span.evidence != .planned }.sorted { ($0.span.lane == .work ? 0 : 1, $0.from) < ($1.span.lane == .work ? 0 : 1, $1.from) }
        func edges(_ piece: ReplaySampler.Piece) -> (CGFloat, CGFloat) { let grow = max(0, 4 - (piece.to - piece.from)) / 2; return (piece.from - grow, piece.to + grow) }
        var glow = context
        glow.addFilter(.blur(radius: thick * 0.7))
        for piece in lit { let (from, to) = edges(piece); ReplayInk.draw(piece.span, from: from - 3, to: to + 3, y: y, height: thick * 1.25, in: glow, lift: lift) }
        if showsPlans { for piece in pieces where piece.span.evidence == .planned && piece.span.lane != .routine { let (from, to) = edges(piece); ReplayInk.draw(piece.span, from: from - 1, to: to + 1, y: y, height: thick + 6, in: context, lift: lift) } }
        for piece in lit { let (from, to) = edges(piece); ReplayInk.draw(piece.span, from: from, to: to, y: y, height: piece.span.lane == .work ? thick : thick * 0.8, in: context, lift: lift) }
        for mark in day.marks where mark.precision != .day && mark.kind != .answered && mark.at >= window.lowerBound {
            let x = CGFloat(mark.at.timeIntervalSince(window.lowerBound) / length) * width
            ReplayInk.draw(mark, at: x, y: y - thick * 0.5 - 7 + lift(x), size: min(10, thick * 0.75), in: context)
        }
    }
}

/// The way from a late start in the week to the records around it.
private struct TraceCard: View {
    @Environment(AppModel.self) private var model
    var range: DayRange
    var zone: TimeZone
    var body: some View {
        let task = model.workspace.tasks.filter { task in task.plannedStart.map { range.contains(LocalDay($0, in: zone)) } ?? false }
            .compactMap { task in SchoolEngine.startSlip(task, blocks: model.workspace.workBlocks).map { (task, $0) } }.filter { $0.1 > 300 }.max { $0.1 < $1.1 }
        VStack(alignment: .leading, spacing: 4) {
            if let (task, slip) = task {
                NavigationLink { StoryView(taskID: task.id) } label: { link(String(localized: "“\(task.title)” began \(Phrase.clockLength(slip)) after its plan"), String(localized: "See what was recorded around it")) }.accessibilityIdentifier("traceStart")
                Divider()
            }
            NavigationLink { ButterflyView() } label: { link(String(localized: "Butterfly Effect"), String(localized: "Compare similar days")) }.accessibilityIdentifier("replayButterfly")
        }
        .buttonStyle(.plain).surface(padding: 16)
    }
    private func link(_ title: String, _ detail: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) { Text(title).font(.body.weight(.medium)); Text(detail).font(.subheadline).foregroundStyle(Palette.secondary) }.multilineTextAlignment(.leading)
            Spacer(minLength: 8); Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Palette.secondary).accessibilityHidden(true)
        }
        .frame(minHeight: 52).contentShape(.rect)
    }
}

/// The last card. One thing to try, ready to change before it starts.
private struct NextWeekCard: View {
    @Environment(AppModel.self) private var model
    var report: AttentionReport
    @State private var choice: String?

    var body: some View {
        let late = report.metrics.first { $0.id == "slip" }?.value ?? 0
        let suggested = late > 600 ? ExperimentTemplate.replyFirst : ExperimentTemplate.cueTrial
        let ids = [ExperimentTemplate.replyFirst, ExperimentTemplate.cueTrial, "short"], picked = choice ?? suggested
        VStack(alignment: .leading, spacing: 14) {
            Text("What would you change next week?").font(.title3.weight(.semibold))
            Menu {
                ForEach(ids, id: \.self) { id in if let template = ExperimentTemplate.all.first(where: { $0.id == id }) { Button(template.question) { choice = id } } }
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(ExperimentTemplate.all.first { $0.id == picked }?.question ?? "").multilineTextAlignment(.leading).foregroundStyle(Palette.ink)
                    Spacer(minLength: 8); Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(Palette.secondary)
                }
                .padding(16).background(Palette.control, in: .rect(cornerRadius: 18, style: .continuous))
            }
            .accessibilityLabel("Something to try").accessibilityValue(ExperimentTemplate.all.first { $0.id == picked }?.question ?? "")
            Button("Edit and start") { model.go(to: .experimentSetup(picked), tab: .experiments) }.buttonStyle(PrimaryButtonStyle()).disabled(model.workspace.currentExperiment != nil).accessibilityIdentifier("nextWeek")
            Text(model.workspace.currentExperiment != nil ? "You already have an experiment running. Finish it first." : "You can change every part of it before it begins.").font(.footnote).foregroundStyle(Palette.secondary)
        }
        .surface()
    }
}

struct FilterMenu: View {
    @Environment(AppModel.self) private var model
    @Binding var filter: ReplayFilter
    var body: some View {
        let ws = model.workspace, settings = model.attention, courses = Array(Set(ws.tasks.map(\.course))).filter { !$0.isEmpty }.sorted()
        Menu {
            if !filter.isEmpty { Button("Clear filters", systemImage: "xmark.circle") { filter = ReplayFilter() }; Divider() }
            Picker("Reason", selection: $filter.purposeID) { Text("Any reason").tag(String?.none); ForEach(settings.purposes) { Text($0.title).tag(String?.some($0.id)) } }.pickerStyle(.menu)
            if !ws.aliases.isEmpty { Picker("App", selection: $filter.aliasID) { Text("Any app").tag(UUID?.none); ForEach(ws.aliases) { Text($0.name).tag(UUID?.some($0.id)) } }.pickerStyle(.menu) }
            if !courses.isEmpty { Picker("Class", selection: $filter.course) { Text("Any class").tag(String?.none); ForEach(courses, id: \.self) { Text($0).tag(String?.some($0)) } }.pickerStyle(.menu) }
            Picker("Days", selection: $filter.schoolDays) { Text("Every day").tag(Bool?.none); Text("School days").tag(Bool?.some(true)); Text("Other days").tag(Bool?.some(false)) }.pickerStyle(.menu)
            Picker("Routine", selection: $filter.routine) { Text("Any routine").tag(RoutineKind?.none); ForEach(RoutineKind.allCases) { Text($0.title).tag(RoutineKind?.some($0)) } }.pickerStyle(.menu)
            Picker("How sure", selection: $filter.evidence) { Text("Any").tag(Evidence?.none); ForEach([Evidence.recorded, .estimated, .openEnded], id: \.self) { Text($0.title).tag(Evidence?.some($0)) } }.pickerStyle(.menu)
            Picker("Reminder", selection: $filter.cue) { Text("Any reminder").tag(CueKind?.none); ForEach(CueKind.allCases) { Text($0.title).tag(CueKind?.some($0)) } }.pickerStyle(.menu)
        } label: { Image(systemName: filter.isEmpty ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") }
        .accessibilityLabel(filter.isEmpty ? "Filter" : "Filter, on").accessibilityIdentifier("filter")
    }
}
