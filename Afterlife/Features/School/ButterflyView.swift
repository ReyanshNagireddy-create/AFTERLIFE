import SwiftUI

/// "Butterfly Effect": what was recorded around planned starts. Two wings of the same days: phone
/// time before the plan on the left, how late work began on the right. It shows what happened
/// together, never what caused what.
struct ButterflyView: View {
    @Environment(AppModel.self) private var model
    @State private var showsOpposite = false
    @State private var showsTable = false
    @State private var showsSchool = false

    var body: some View {
        let comparison = SlipEngine.compare(model.workspace, zone: model.clock.timeZone(), now: model.clock.read())
        let recent = model.workspace.tasks.filter { $0.plannedStart != nil && ($0.plannedStart ?? .distantFuture) <= model.clock.now }.sorted { ($1.plannedStart ?? .distantPast) < ($0.plannedStart ?? .distantPast) }
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header(comparison)
                if !comparison.pairs.isEmpty || !comparison.unmatched.isEmpty || !comparison.between.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        ButterflyChart(comparison: comparison, highlightsOpposite: showsOpposite)
                        Toggle("Show me the opposite", isOn: $showsOpposite.animation(Motion.quick)).accessibilityIdentifier("opposite")
                        if showsOpposite {
                            Text(comparison.opposites.isEmpty ? "No pair went the other way." : "On \(comparison.opposites.count) of \(comparison.pairs.count) pairs, the day with more phone time started just as early or earlier.").font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Button(showsTable ? "Hide the numbers" : "Show the numbers") { withAnimation(Motion.quick) { showsTable.toggle() } }.buttonStyle(TextButtonStyle())
                        if showsTable { PairTable(comparison: comparison) }
                    }
                    .surface()
                }
                if comparison.isReady { test }
                if !recent.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionTitle(title: "One evening at a time").padding(.bottom, 6)
                        ForEach(recent.prefix(8)) { task in StoryRow(task: task); if task.id != recent.prefix(8).last?.id { Divider() } }
                    }
                } else {
                    EmptyNote(title: "Plan when to start something", message: "Give an assignment a planned start, then tap Start work when you begin. That’s all it needs.") { Button("Open schoolwork") { showsSchool = true }.buttonStyle(QuietButtonStyle(fills: false)).padding(.top, 6) }.surface()
                }
                limits(comparison)
            }
            .padding(Metrics.margin).padding(.bottom, 24)
        }
        .pageBackground().navigationTitle("Butterfly Effect").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Schoolwork", systemImage: "graduationcap") { showsSchool = true }.accessibilityIdentifier("openSchool") } }
        .sheet(isPresented: $showsSchool) { SheetContent(route: .school) }
    }

    private func header(_ c: SlipEngine.Comparison) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if c.isReady, let with = c.medianExposed, let without = c.medianClear {
                Text(c.pointsOneWay ? "Starts were usually later on days with more phone time first" : "The two kinds of days look much alike").font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader).accessibilityIdentifier("butterflyHeadline")
                Text("Typical start: \(Phrase.signedLength(with)) after plan with 10 minutes or more on the phone in the half hour before, and \(Phrase.signedLength(without)) with 2 minutes or less. From \(c.pairs.count) pairs of similar days over \(Phrase.weeks(c.weeks)).").foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Not enough similar days to compare yet").font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader).accessibilityIdentifier("butterflyHeadline")
                Text("\(c.pairs.count) pairs so far. A comparison needs \(SlipEngine.minimumPairs), spread over \(SlipEngine.minimumWeeks) different weeks. Each pair is a day with more phone time before a planned start, and a similar day with almost none.").foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var test: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Find out if it matters for you").font(.headline)
            Text("Try your usual routine on some days and a five-minute reply plan before homework on others, picked at random. The result is whether you began within 10 minutes of your plan.").foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Test this next week") { model.go(to: .experimentSetup(ExperimentTemplate.replyFirst), tab: .experiments) }.buttonStyle(PrimaryButtonStyle()).disabled(model.workspace.currentExperiment != nil).accessibilityIdentifier("testThis")
            if model.workspace.currentExperiment != nil { Text("Finish your current experiment first.").font(.footnote).foregroundStyle(Palette.secondary) }
        }
        .surface()
    }

    private func limits(_ c: SlipEngine.Comparison) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What this can’t tell you").font(.headline)
            Group {
                Text("Why. A hard assignment, a late practice or a bad day could lead to both more phone time and a later start.")
                if c.daysWithoutCoverage > 0 { Text("\(Phrase.days(c.daysWithoutCoverage)) left out, because nobody confirmed that all the phone time was recorded.") }
                if c.daysWithoutStart > 0 { Text("\(Phrase.days(c.daysWithoutStart)) left out, because no start was recorded.") }
                if !c.unmatched.isEmpty { Text("\(Phrase.days(c.unmatched.count)) had no similar day to pair with.") }
                if !c.between.isEmpty { Text("\(Phrase.days(c.between.count)) fell between 2 and 10 minutes: drawn as dashes, but not compared.") }
            }
            .font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - The wings

/// Every filament is one day. Its left end is minutes on the phone before the planned start and
/// its right end is minutes from the plan to the first recorded start, on one shared scale.
struct ButterflyChart: View {
    var comparison: SlipEngine.Comparison
    var highlightsOpposite: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opened = 0.0
    @State private var selected: SlipEngine.Observation?

    private var days: [SlipEngine.Observation] {
        // Most phone time at the top, almost none at the bottom: the upper and lower wings.
        (comparison.pairs.flatMap { [$0.exposed, $0.clear] } + comparison.unmatched + comparison.between).sorted { ($1.exposure, $0.day) < ($0.exposure, $1.day) }
    }

    var body: some View {
        let days = days, opposite = Set(comparison.opposites.flatMap { [$0.exposed.id, $0.clear.id] }), paired = Set(comparison.pairs.flatMap { [$0.exposed.id, $0.clear.id] })
        let limit = Self.limit(days)
        VStack(alignment: .leading, spacing: 10) {
            AdaptiveRow(alignment: .firstTextBaseline) {
                Label { Text("On the phone before") } icon: { Circle().fill(Palette.aurora).frame(width: 9, height: 9) }
                Spacer(minLength: 8)
                Label { Text("Started after plan") } icon: { Circle().fill(Palette.solar).frame(width: 9, height: 9) }
            }
            .font(.subheadline.weight(.medium))
            Wings(days: days, limit: limit, opposite: highlightsOpposite ? opposite : nil, paired: paired, selected: selected?.id, opened: opened)
                .frame(height: 300)
                .contentShape(.rect)
                .overlay { GeometryReader { space in Color.clear.contentShape(.rect).onTapGesture { point in select(at: point, in: space.size, days) } } }
            HStack { Text("\(Int(limit)) min"); Spacer(); Text("0"); Spacer(); Text("\(Int(limit)) min") }.font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary).accessibilityHidden(true)
            if let selected {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Phrase.mediumDate(selected.day)).font(.subheadline.weight(.semibold))
                    Text("≈ \(Phrase.clockLength(selected.exposure)) on the phone, started \(Phrase.signedLength(selected.slip)) from plan").font(.time(.subheadline, weight: .regular)).foregroundStyle(Palette.secondary)
                }
                .transition(.opacity)
            } else { Text("Upper wings: 10 minutes or more on the phone first. Lower wings: 2 minutes or less. Each line is one day, so tap one to see it.").font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chart of \(days.count) days").accessibilityValue("Phone minutes before a planned start on the left, minutes from plan to start on the right. Use Show the numbers for each day.")
        .onAppear { if reduceMotion { opened = 1 } else { withAnimation(.spring(duration: 1.0, bounce: 0.12)) { opened = 1 } } }
    }

    /// One scale for both wings, in whole quarter hours, so the two sides can be compared by eye.
    static func limit(_ days: [SlipEngine.Observation]) -> Double {
        let longest = days.map { $0.slip / 60 }.max() ?? 0
        return max(30, (longest / 15).rounded(.up) * 15)
    }

    private func select(at point: CGPoint, in size: CGSize, _ days: [SlipEngine.Observation]) {
        let limit = Self.limit(days)
        let near = zip(days, WingShape.places(days)).min { a, b in WingShape.distance(point, a.1, a.0, limit, size) < WingShape.distance(point, b.1, b.0, limit, size) }?.0
        withAnimation(Motion.quick) { selected = near == selected ? nil : near }
    }
}

private enum WingShape {
    enum Wing: Int { case upper, middle, lower }
    static func wing(_ day: SlipEngine.Observation) -> Wing { day.exposure >= SlipEngine.exposedFrom ? .upper : day.exposure <= SlipEngine.clearUpTo ? .lower : .middle }

    /// Where each day sits from top (-1) to bottom (1), with a gap between the wings.
    static func places(_ days: [SlipEngine.Observation]) -> [Double] {
        var spots: [Double] = [], at = 0.0
        for (index, day) in days.enumerated() {
            if index > 0 { at += wing(day) == wing(days[index - 1]) ? 1 : 2.2 }
            spots.append(at)
        }
        return at == 0 ? spots.map { _ in 0 } : spots.map { $0 / at * 2 - 1 }
    }

    /// Upper filaments lift and lower ones fall, so the ends fan out like wings.
    static func end(_ t: Double, _ share: Double, left: Bool, _ size: CGSize) -> (root: CGPoint, bend: CGPoint, tip: CGPoint) {
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        let reach = (size.width / 2 - 14) * share, side: Double = left ? -1 : 1
        let root = CGPoint(x: middle.x, y: middle.y + t * size.height * 0.15)
        let tip = CGPoint(x: middle.x + side * reach, y: middle.y + t * size.height * 0.45)
        return (root, CGPoint(x: middle.x + side * reach * 0.5, y: root.y + t * size.height * 0.06), tip)
    }

    static func distance(_ point: CGPoint, _ place: Double, _ day: SlipEngine.Observation, _ limit: Double, _ size: CGSize) -> Double {
        let left = end(place, min(1, day.exposure / 60 / limit), left: true, size), right = end(place, min(1, max(0, day.slip) / 60 / limit), left: false, size)
        let arm = point.x < size.width / 2 ? left : right
        var best = Double.infinity
        for step in 0...12 {
            let t = Double(step) / 12, a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, c = t * t
            best = min(best, hypot(point.x - (a * arm.root.x + b * arm.bend.x + c * arm.tip.x), point.y - (a * arm.root.y + b * arm.bend.y + c * arm.tip.y)))
        }
        return best
    }
}

private struct Wings: View, Animatable {
    var days: [SlipEngine.Observation]
    var limit: Double
    var opposite: Set<Int>?
    var paired: Set<Int>
    var selected: Int?
    var opened: Double
    nonisolated var animatableData: Double { get { opened } set { opened = newValue } }

    var body: some View { Canvas { context, size in draw(context, size) } }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let middle: CGFloat = size.width / 2, reach: CGFloat = size.width / 2 - 14
        let marks: [CGFloat] = [-1, -0.6667, -0.3333, 0.3333, 0.6667, 1]
        for share in marks {
            var line = Path()
            let x: CGFloat = middle + reach * share
            line.move(to: CGPoint(x: x, y: 4))
            line.addLine(to: CGPoint(x: x, y: size.height - 4))
            context.stroke(line, with: .color(Palette.hairline.opacity(0.6)), lineWidth: 1)
        }
        let places = WingShape.places(days)
        for wing in [WingShape.Wing.upper, .lower] { membrane(wing, places, in: context, size) }
        for (index, day) in days.enumerated() {
            let isOutside = opposite.map { !$0.contains(day.id) } ?? false
            let isOther = selected.map { $0 != day.id } ?? false
            var layer = context
            layer.opacity = isOutside || isOther ? 0.16 : 1
            arm(places[index], day, left: true, in: layer, size)
            arm(places[index], day, left: false, in: layer, size)
        }
        var spine = Path()
        spine.move(to: CGPoint(x: middle, y: size.height * 0.33))
        spine.addLine(to: CGPoint(x: middle, y: size.height * 0.67))
        context.stroke(spine, with: .color(Palette.ink), style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }

    /// A thin tint through the ends of one kind of day, so the two kinds can be told apart at a glance.
    private func membrane(_ wing: WingShape.Wing, _ places: [Double], in context: GraphicsContext, _ size: CGSize) {
        let members = zip(days, places).filter { WingShape.wing($0.0) == wing }
        guard members.count > 1 else { return }
        for left in [true, false] {
            let color: Color = left ? Palette.aurora : Palette.solar
            let arms = members.map { day, place -> (root: CGPoint, bend: CGPoint, tip: CGPoint) in
                let minutes: Double = left ? day.exposure / 60 : max(0, day.slip) / 60
                return WingShape.end(place, min(1, minutes / limit) * opened, left: left, size)
            }
            guard let first = arms.first, let last = arms.last else { continue }
            var shape = Path()
            shape.move(to: first.root)
            shape.addQuadCurve(to: first.tip, control: first.bend)
            // Through the middles between ends, so the edge is a soft curve and never a claim about a value.
            for (now, next) in zip(arms, arms.dropFirst()) { shape.addQuadCurve(to: CGPoint(x: (now.tip.x + next.tip.x) / 2, y: (now.tip.y + next.tip.y) / 2), control: now.tip) }
            shape.addLine(to: last.tip)
            shape.addQuadCurve(to: last.root, control: last.bend)
            shape.closeSubpath()
            let far = CGPoint(x: left ? 14 : size.width - 14, y: size.height / 2)
            context.fill(shape, with: .linearGradient(Gradient(colors: [color.opacity(0.03), color.opacity(0.20)]), startPoint: CGPoint(x: size.width / 2, y: size.height / 2), endPoint: far))
        }
    }

    private func arm(_ place: Double, _ day: SlipEngine.Observation, left: Bool, in layer: GraphicsContext, _ size: CGSize) {
        let minutes: Double = left ? day.exposure / 60 : max(0, day.slip) / 60
        let color: Color = left ? Palette.aurora : Palette.solar
        let line = WingShape.end(place, min(1, minutes / limit) * opened, left: left, size)
        var path = Path()
        path.move(to: line.root)
        path.addQuadCurve(to: line.tip, control: line.bend)
        let isStrong = selected == day.id, radius: CGFloat = isStrong ? 5.5 : 4
        let style = StrokeStyle(lineWidth: isStrong ? 3 : 2, lineCap: .round, dash: paired.contains(day.id) ? [] : [3, 5])
        layer.stroke(path, with: .linearGradient(Gradient(colors: [color.opacity(0.18), color]), startPoint: line.root, endPoint: line.tip), style: style)
        let dot = Path(ellipseIn: CGRect(x: line.tip.x - radius, y: line.tip.y - radius, width: radius * 2, height: radius * 2))
        // An early start has no length to draw, so it's an open dot on the spine.
        if !left && day.slip < 0 {
            layer.fill(dot, with: .color(Palette.surface))
            layer.stroke(dot, with: .color(color), lineWidth: 2)
        } else { layer.fill(dot, with: .color(color)) }
    }
}

private struct PairTable: View {
    var comparison: SlipEngine.Comparison
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(comparison.pairs) { pair in
                VStack(alignment: .leading, spacing: 4) {
                    line(pair.exposed); line(pair.clear)
                    Text("Difference \(Phrase.signedLength(pair.difference)). Alike: \(pair.shared.formatted(.list(type: .and, width: .narrow)))").font(.footnote).foregroundStyle(Palette.secondary)
                }
            }
        }
    }
    private func line(_ day: SlipEngine.Observation) -> some View {
        AdaptiveRow(alignment: .firstTextBaseline) {
            Text(Phrase.shortDate(day.day)); Spacer(minLength: 0)
            Text("≈ \(Phrase.clockLength(day.exposure)) phone, \(Phrase.signedLength(day.slip)) start").font(.time(.subheadline, weight: .regular))
        }
        .font(.subheadline).accessibilityElement(children: .combine)
    }
}

private struct StoryRow: View {
    @Environment(AppModel.self) private var model
    var task: SchoolTask
    var body: some View {
        let slip = SchoolEngine.startSlip(task, blocks: model.workspace.workBlocks)
        NavigationLink { StoryView(taskID: task.id) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.title).foregroundStyle(Palette.ink)
                    Text(task.plannedStart.map { Phrase.mediumDate(LocalDay($0, in: model.clock.timeZone())) } ?? "").font(.subheadline).foregroundStyle(Palette.secondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(slip.map(Phrase.signedLength) ?? String(localized: "No start")).font(.time(.subheadline)).foregroundStyle(Palette.secondary)
                Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Palette.secondary).accessibilityHidden(true)
            }
            .frame(minHeight: 60).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityIdentifier("storyRow")
    }
}

// MARK: - One evening

/// The records around one planned start, in order, with a question where something is missing.
struct StoryView: View {
    @Environment(AppModel.self) private var model
    var taskID: UUID
    @State private var elsewhere = Date.now
    @State private var asksTime = false

    var body: some View {
        if let task = model.workspace.tasks[id: taskID] {
            let zone = model.clock.timeZone(), story = SlipEngine.story(task, model.workspace, zone: zone, now: model.clock.read())
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(task.title).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Text([task.course, story.plannedStart.map { Phrase.mediumDate(LocalDay($0, in: zone)) } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")).foregroundStyle(Palette.secondary)
                    }
                    StoryStrip(story: story, zone: zone).surface(padding: 16)
                    if story.asksAboutElsewhere { question(task) }
                    steps(story, zone)
                    Text("These happened near each other in time. That doesn’t show that one led to the other.").font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(Metrics.margin).padding(.bottom, 24)
            }
            .pageBackground().navigationTitle("Around the start").navigationBarTitleDisplayMode(.inline)
        } else { EmptyNote(title: "This assignment was deleted", message: "Its records went with it.").padding(Metrics.margin) }
    }

    private func question(_ task: SchoolTask) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Did you start earlier somewhere else?").font(.headline)
            Text("On paper, or on another device. Afterlife only knows about Start work.").font(.subheadline).foregroundStyle(Palette.secondary)
            if asksTime {
                DatePicker("Started", selection: $elsewhere, in: ...model.clock.now)
                Button("Save") { model.answerElsewhere(task.id, start: elsewhere) }.buttonStyle(PrimaryButtonStyle())
            } else {
                AdaptiveRow(spacing: 10) {
                    Button("Yes") { elsewhere = task.plannedStart ?? model.clock.now; withAnimation(Motion.quick) { asksTime = true } }.buttonStyle(QuietButtonStyle())
                    Button("No") { model.answerElsewhere(task.id, start: nil) }.buttonStyle(QuietButtonStyle())
                }
            }
        }
        .surface()
    }

    private func steps(_ story: SlipEngine.Story, _ zone: TimeZone) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            fact("Planned start", story.plannedStart.map { Phrase.moment($0, .minute, zone: zone) } ?? String(localized: "None"), nil)
            fact("Phone time in the 30 minutes before", exposure(story.before), story.before == .unknown ? String(localized: "Nothing was seen, but that isn’t proof. Confirm the day in Weekly Replay to count it as none.") : String(localized: "Plans and signals not marked as school."))
            fact("First recorded start", story.firstStart.map { Phrase.moment($0, .second, zone: zone) } ?? String(localized: "None recorded"), story.slip.map { $0 > 0 ? String(localized: "\(Phrase.clockLength($0)) after the plan") : $0 < 0 ? String(localized: "\(Phrase.clockLength(-$0)) before the plan") : String(localized: "Right on time") })
            if story.slip ?? 0 > 0 { fact("Phone time between plan and start", exposure(story.during), nil) }
            fact("Time working", story.worked > 0 ? Phrase.clockLength(story.worked) : String(localized: "None recorded"), String(localized: "Between Start and Pause only."))
            fact("First turned in", SchoolText.margin(story.firstMargin) ?? String(localized: "Not recorded"), nil)
            if story.currentMargin != story.firstMargin { fact("Turned in most recently", SchoolText.margin(story.currentMargin) ?? String(localized: "Not recorded"), nil) }
        }
    }

    private func exposure(_ value: SlipEngine.Exposure) -> String { value.known.map { "≈ " + Phrase.clockLength($0) } ?? String(localized: "Unknown") }

    private func fact(_ title: LocalizedStringKey, _ value: String, _ note: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            AdaptiveRow(alignment: .firstTextBaseline) { Text(title); Spacer(minLength: 8); Text(value).font(.time(.body)).multilineTextAlignment(.trailing) }
            if let note { Text(note).font(.footnote).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}

/// The same evening as a line: when it was planned, when it began, and the gap between them.
private struct StoryStrip: View {
    var story: SlipEngine.Story
    var zone: TimeZone

    var body: some View {
        let anchor = story.plannedStart ?? story.firstStart ?? .now, last = max(story.firstStart ?? anchor, anchor)
        let from = anchor.addingTimeInterval(-45 * 60), until = last.addingTimeInterval(45 * 60)
        VStack(alignment: .leading, spacing: 10) {
            Canvas { context, size in draw(context, size, anchor: anchor, from: from, until: until) }
            .frame(height: 104)
            AdaptiveRow { Text("Phone above, work below"); Spacer(minLength: 0); Text("Dashed line: your plan") }.font(.caption).foregroundStyle(Palette.secondary)
        }
        .accessibilityHidden(true)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, anchor: Date, from: Date, until: Date) {
        let whole = until.timeIntervalSince(from)
        func x(_ date: Date) -> CGFloat { CGFloat(min(1, max(0, date.timeIntervalSince(from) / whole))) * size.width }
        let phone: CGFloat = size.height * 0.30, work: CGFloat = size.height * 0.70
        if let start = story.firstStart, start > anchor {
            let drift = CGRect(x: x(anchor), y: 6, width: x(start) - x(anchor), height: size.height - 12)
            let shade = Gradient(colors: [Palette.solar.opacity(0.05), Palette.solar.opacity(0.28)])
            context.fill(Path(drift), with: .linearGradient(shade, startPoint: CGPoint(x: drift.minX, y: 0), endPoint: CGPoint(x: drift.maxX, y: 0)))
        }
        for y in [phone, work] {
            var axis = Path()
            axis.move(to: CGPoint(x: 0, y: y))
            axis.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(axis, with: .color(Palette.hairline), lineWidth: 1)
        }
        for span in story.spans where span.end > from && span.start < until {
            if span.lane == .routine || (span.lane == .phone && span.evidence == .planned) { continue }
            ReplayInk.draw(span, from: x(span.start), to: x(span.end), y: span.lane == .phone ? phone : work, height: 12, in: context)
        }
        var plan = Path()
        plan.move(to: CGPoint(x: x(anchor), y: 4))
        plan.addLine(to: CGPoint(x: x(anchor), y: size.height - 4))
        context.stroke(plan, with: .color(Palette.ink.opacity(0.7)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
    }
}
