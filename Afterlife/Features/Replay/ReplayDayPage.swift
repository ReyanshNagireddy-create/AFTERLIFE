import SwiftUI

/// One day opened up: lanes, a crosshair that lands on real records, and a player that skips the
/// empty hours.
struct ReplayDayPage: View {
    enum Alignment: String, CaseIterable, Identifiable {
        case clock, planned, deadline
        var id: String { rawValue }
        var title: String { switch self { case .clock: String(localized: "Same clock time"); case .planned: String(localized: "Planned start"); case .deadline: String(localized: "Deadline") } }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var day: LocalDay
    var filter: ReplayFilter
    var space: Namespace.ID
    var close: () -> Void
    var move: (LocalDay) -> Void

    @State private var lens: ReplayLens?
    @State private var cursor: Date?
    @State private var isSnapped = false
    @State private var snaps = 0
    @State private var isPlaying = false
    @State private var speed = 1.0
    @State private var other: LocalDay?
    @State private var alignment = Alignment.clock
    @State private var selected: String?

    var body: some View {
        let zone = model.clock.timeZone(), now = model.clock.now, shown = ReplayEngine.day(day, model.workspace, zone: zone, now: now, filter: filter)
        let second = other.map { ReplayEngine.day($0, model.workspace, zone: zone, now: now, filter: filter) }
        let view = lens ?? ReplayLens(shown.start..<shown.end)
        VStack(spacing: 0) {
            header(shown)
            ReplayTimeline(day: shown, other: second, shift: second.flatMap { shift(shown, $0, zone) } ?? 0, zone: zone, lens: Binding(get: { view }, set: { lens = $0 }), cursor: cursor, onScrub: { scrub($0, shown, view, width: $1) }, onPinchOut: close)
                .matchedGeometryEffect(id: shown.id, in: space)
            readout(shown, zone, view)
            transport(shown, view)
            Divider().overlay(Palette.hairline)
            records(shown, zone)
        }
        .onAppear { if cursor == nil { cursor = shown.stops.first } }
        .onChange(of: day) { lens = nil; cursor = nil; isPlaying = false; selected = nil; if other == day { other = nil } }
        .sensoryFeedback(Touch.snap, trigger: snaps)
        .task(id: PlayKey(isPlaying: isPlaying, speed: speed)) { if isPlaying { await play(shown) } }
    }

    private struct PlayKey: Equatable { var isPlaying: Bool; var speed: Double }

    // MARK: Parts

    private func header(_ shown: ReplayDay) -> some View {
        HStack(spacing: 4) {
            Button(action: close) { Label("Week", systemImage: "chevron.left").font(.body.weight(.medium)).frame(minHeight: 44) }.accessibilityIdentifier("backToWeek")
            Spacer()
            Text(Phrase.mediumDate(day)).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            Menu {
                Button(shown.coverage == .confirmed ? "Unmark as complete" : "This day is complete", systemImage: shown.coverage == .confirmed ? "checkmark.seal.fill" : "checkmark.seal") { model.confirmDay(day, shown.coverage != .confirmed) }
                Menu("Compare with") {
                    Button("No other day") { other = nil }
                    ForEach(1...14, id: \.self) { back in let item = day - back; Button(Phrase.mediumDate(item)) { other = item } }
                }
                if other != nil { Picker("Line up by", selection: $alignment) { ForEach(Alignment.allCases) { Text($0.title).tag($0) } } }
            } label: { Image(systemName: shown.coverage == .confirmed ? "checkmark.seal.fill" : "ellipsis.circle").frame(width: 44, height: 44) }
                .accessibilityLabel("Day options").accessibilityIdentifier("dayOptions")
        }
        .padding(.horizontal, 12)
    }

    private func readout(_ shown: ReplayDay, _ zone: TimeZone, _ view: ReplayLens) -> some View {
        let at = cursor ?? shown.start, exact = isSnapped || view.level == .second || view.level == .minute
        let around = shown.spans.filter { $0.start <= at && ($0.end > at || $0.start == at) }, marks = shown.marks.filter { $0.precision != .day && abs($0.at.timeIntervalSince(at)) < 1 }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(at.formatted(exact ? Date.FormatStyle(timeZone: zone).hour().minute().second() : Date.FormatStyle(timeZone: zone).hour().minute())).font(.numeral(34)).contentTransition(reduceMotion || isPlaying ? .identity : .numericText()).accessibilityIdentifier("replayTime")
                Text(Phrase.zoneName(zone, at: at)).font(.footnote).foregroundStyle(Palette.secondary)
                Spacer()
                Text(shown.coverage.title).font(.footnote).foregroundStyle(Palette.secondary)
            }
            Text(describe(around, marks)).font(.subheadline).foregroundStyle(around.isEmpty && marks.isEmpty ? Palette.secondary : Palette.ink).lineLimit(2, reservesSpace: true)
        }
        .padding(.horizontal, Metrics.margin).padding(.top, 8)
        .accessibilityElement(children: .combine)
    }

    private func describe(_ spans: [ReplaySpan], _ marks: [ReplayMark]) -> String {
        var parts = marks.map { $0.kind.phrase($0.title) }
        // A finished plan already says more than its outline, so the outline isn't repeated.
        let used = Set(spans.filter { $0.evidence != .planned }.compactMap(\.planID))
        parts += spans.filter { $0.evidence != .planned || $0.planID == nil || !used.contains($0.planID ?? UUID()) }.map { $0.evidence == .recorded ? $0.title : "\($0.title) (\($0.evidence.title.lowercased()))" }
        return parts.isEmpty ? String(localized: "Nothing recorded at this moment") : parts.formatted(.list(type: .and, width: .narrow))
    }

    private func transport(_ shown: ReplayDay, _ view: ReplayLens) -> some View {
        HStack(spacing: 2) {
            Button("Previous event", systemImage: "backward.end") { step(-1, shown) }.accessibilityIdentifier("previousEvent")
            Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") { isPlaying.toggle() }.accessibilityIdentifier("playReplay")
            Button("Next event", systemImage: "forward.end") { step(1, shown) }.accessibilityIdentifier("nextEvent")
            Menu { Picker("Speed", selection: $speed) { Text("Half speed").tag(0.5); Text("Normal speed").tag(1.0); Text("Double speed").tag(2.0); Text("Four times").tag(4.0) } } label: { Text("\(speed.formatted())×").font(.time(.subheadline, weight: .semibold)).frame(width: 48, height: 48) }.accessibilityLabel("Speed").accessibilityValue("\(speed.formatted()) times")
            Spacer()
            Button("Zoom out", systemImage: "minus.magnifyingglass") { zoom(view, 3) }.disabled(view.isWhole).accessibilityIdentifier("zoomOut")
            Button("Zoom in", systemImage: "plus.magnifyingglass") { zoom(view, 1.0 / 3) }.disabled(view.length <= ReplayLens.shortest).accessibilityIdentifier("zoomIn")
        }
        .labelStyle(.iconOnly).font(.title3).buttonStyle(IconButtonStyle()).padding(.horizontal, 10).padding(.bottom, 4)
    }

    private func records(_ shown: ReplayDay, _ zone: TimeZone) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                let items = DayItem.all(shown)
                if items.isEmpty { EmptyNote(title: "Nothing recorded", message: "That could mean a quiet day, or a day that wasn’t written down. Mark it complete if you know nothing is missing.").padding(.vertical, 20) }
                ForEach(items) { item in
                    Button { selected = item.id; jump(to: item.start, zoomTo: max(900, item.length * 4)) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text(item.time(zone)).font(.time(.subheadline)).foregroundStyle(Palette.secondary).frame(width: 104, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).foregroundStyle(Palette.ink)
                                Text(item.detail).font(.subheadline).foregroundStyle(Palette.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityElement(children: .combine)
                    if selected == item.id, let task = item.taskID, model.workspace.tasks[id: task]?.plannedStart != nil { NavigationLink("What happened around the start") { StoryView(taskID: task) }.font(.subheadline.weight(.medium)).frame(minHeight: 44).padding(.leading, 118) }
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                }
            }
            .padding(.horizontal, Metrics.margin).padding(.bottom, 40)
        }
    }

    // MARK: Moving

    private func scrub(_ date: Date, _ shown: ReplayDay, _ view: ReplayLens, width: Double) {
        isPlaying = false
        let reach = 12 / max(1, width) * view.length, near = shown.stops.min { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) }
        if let near, abs(near.timeIntervalSince(date)) < reach {
            if cursor != near || !isSnapped { snaps += 1 }
            cursor = near
            isSnapped = true
        } else { cursor = min(max(date, shown.start), shown.end.addingTimeInterval(-1)); isSnapped = false }
    }

    private func step(_ direction: Int, _ shown: ReplayDay) {
        isPlaying = false
        let at = cursor ?? shown.start, stops = shown.stops
        guard let next = direction > 0 ? stops.first(where: { $0 > at.addingTimeInterval(0.5) }) : stops.last(where: { $0 < at.addingTimeInterval(-0.5) }) else { return }
        jump(to: next, zoomTo: nil)
    }

    private func jump(to date: Date, zoomTo length: Double?) {
        snaps += 1
        isSnapped = true
        var next = lens
        if let length, next?.isWhole ?? true { let bounds = day.start(in: model.clock.timeZone())..<(day + 1).start(in: model.clock.timeZone()); var fresh = ReplayLens(bounds); fresh.zoom(to: max(length, 3_600), around: fresh.fraction(date)); next = fresh }
        next?.reveal(date)
        withAnimation(reduceMotion ? nil : Motion.screen) { cursor = date; if let next { lens = next } }
    }

    private func zoom(_ view: ReplayLens, _ factor: Double) {
        var next = view
        let place = cursor.map(view.fraction) ?? 0.5
        next.zoom(to: view.length * factor, around: (0...1).contains(place) ? place : 0.5)
        withAnimation(reduceMotion ? nil : Motion.screen) { lens = next }
    }

    /// Plays through the recorded parts. Long quiet stretches pass in a moment.
    private func play(_ shown: ReplayDay) async {
        let stops = shown.stops
        guard let first = stops.first, let last = stops.last else { isPlaying = false; return }
        if (cursor ?? shown.start) >= last { cursor = first }
        isSnapped = false
        while isPlaying, !Task.isCancelled {
            if reduceMotion {
                try? await Task.sleep(for: .seconds(1.4 / speed))
                guard !Task.isCancelled, let at = cursor, let next = stops.first(where: { $0 > at.addingTimeInterval(0.5) }) else { break }
                cursor = next; isSnapped = true
                continue
            }
            try? await Task.sleep(for: .milliseconds(33))
            guard !Task.isCancelled, let at = cursor else { break }
            let busy = shown.spans.contains { $0.lane != .routine && $0.evidence != .openEnded && $0.start <= at && $0.end > at }
            let next = stops.first { $0 > at } ?? last, gap = next.timeIntervalSince(at)
            let advance = busy ? 240.0 : max(1_200, gap * 2.2)
            let moved = min(next, at.addingTimeInterval(advance * 0.033 * speed))
            cursor = moved
            if moved >= last { break }
            if var view = lens, !view.isWhole { let place = view.fraction(moved); if place > 0.8 || place < 0 { view.pan(to: moved.addingTimeInterval(-view.length * 0.3)); lens = view } }
        }
        if !Task.isCancelled { isPlaying = false }
    }

    /// How far to slide the second day so the chosen moments sit on top of each other.
    private func shift(_ a: ReplayDay, _ b: ReplayDay, _ zone: TimeZone) -> Double? {
        func anchor(_ day: ReplayDay) -> Double? {
            switch alignment {
            case .clock: nil
            case .planned: day.spans.first { $0.lane == .planned }.map { $0.start.timeIntervalSince(day.start) }
            case .deadline: day.marks.first { $0.kind == .due && $0.precision != .day }.map { $0.at.timeIntervalSince(day.start) }
            }
        }
        guard alignment != .clock else { return 0 }
        guard let x = anchor(a), let y = anchor(b) else { return nil }
        return x - y
    }
}

extension DayCoverage {
    var title: String {
        switch self {
        case .confirmed: String(localized: "Complete")
        case .partial: String(localized: "May be missing some")
        case .nothing: String(localized: "Nothing recorded")
        case .upcoming: String(localized: "Not yet")
        }
    }
}

extension ReplayMark.Kind {
    func phrase(_ title: String) -> String {
        switch self {
        case .turnedIn: String(localized: "Turned in “\(title)”")
        case .due: String(localized: "“\(title)” was due")
        case .reclaimed: String(localized: "Took back “\(title)”")
        case .returned: String(localized: "“\(title)” was returned")
        case .answered: String(localized: "Answered the reminder")
        case .started, .signal: title
        }
    }
}

/// A row in the plain list under the timeline: the same records, readable without the picture.
private struct DayItem: Identifiable {
    var id: String
    var start: Date
    var length: Double
    var title: String
    var detail: String
    var precision: TimePrecision
    var isEstimate: Bool
    var taskID: UUID?

    func time(_ zone: TimeZone) -> String { precision == .day ? String(localized: "This day") : Phrase.moment(start, precision, zone: zone, isEstimate: isEstimate) }

    static func all(_ day: ReplayDay) -> [DayItem] {
        let done = Set(day.spans.filter { $0.lane == .phone && $0.evidence != .planned }.compactMap(\.planID))
        let spans = day.spans.filter { !($0.lane == .phone && $0.evidence == .planned && done.contains($0.planID ?? UUID())) }.map { span -> DayItem in
            let planned = day.spans.first { $0.planID == span.planID && $0.planID != nil && $0.evidence == .planned }?.length
            var detail = span.evidence == .openEnded ? span.evidence.title : (span.evidence == .estimated ? "≈ " : "") + Phrase.clockLength(span.length)
            if span.evidence == .recorded, span.lane == .phone, let planned { detail += ", " + String(localized: "planned \(Phrase.clockLength(planned))") }
            if span.lane == .work { detail += ", " + String(localized: "working") }
            if span.lane == .planned { detail += ", " + String(localized: "planned work") }
            if span.lane == .routine { detail += ", " + String(localized: "routine") }
            let precision: TimePrecision = span.evidence == .planned && span.lane != .phone ? .minute : .second
            return DayItem(id: span.id, start: span.start, length: span.length, title: span.title, detail: detail, precision: precision, isEstimate: span.evidence == .estimated || span.id.hasPrefix("signal"), taskID: span.taskID)
        }
        let marks = day.marks.filter { $0.kind != .answered }.map { DayItem(id: $0.id, start: $0.at, length: 0, title: $0.kind.phrase($0.title), detail: $0.precision == .day ? String(localized: "No time given") : $0.precision == .minute ? String(localized: "To the minute") : String(localized: "Exact"), precision: $0.precision, isEstimate: false, taskID: $0.taskID) }
        return (spans + marks).sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
}

// MARK: - The picture

private struct ReplayTimeline: View {
    var day: ReplayDay
    var other: ReplayDay?
    var shift: Double
    var zone: TimeZone
    @Binding var lens: ReplayLens
    var cursor: Date?
    var onScrub: (Date, Double) -> Void
    var onPinchOut: () -> Void
    @State private var pinchStart: Double?
    @State private var panStart: Date?
    @State private var isScrubbing = false

    private static let lanes: [ReplayLane] = [.phone, .routine, .planned, .work, .marks]
    private static let top: CGFloat = 22, lane: CGFloat = 38

    var body: some View {
        GeometryReader { space in
            let width = space.size.width
            LensCanvas(day: day, other: other, shift: shift, zone: zone, bounds: lens.bounds, start: lens.start.timeIntervalSinceReferenceDate, length: lens.length, cursor: cursor?.timeIntervalSinceReferenceDate ?? 0, isScrubbing: isScrubbing)
                .contentShape(.rect)
                .gesture(
                    LongPressGesture(minimumDuration: 0.18, maximumDistance: 12).sequenced(before: DragGesture(minimumDistance: 0))
                        .onChanged { value in if case .second(true, let drag) = value, let drag { isScrubbing = true; onScrub(lens.date(at: drag.location.x / width), width) } }
                        .onEnded { _ in isScrubbing = false }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { value in
                            guard !isScrubbing, pinchStart == nil else { panStart = nil; return }
                            if panStart == nil { panStart = lens.start }
                            if let panStart { lens.pan(to: panStart.addingTimeInterval(-value.translation.width / width * lens.length)) }
                        }
                        .onEnded { value in
                            defer { panStart = nil }
                            guard !isScrubbing, let panStart else { return }
                            // Carries on a little, the way a page does.
                            var next = lens
                            next.pan(to: panStart.addingTimeInterval(-value.predictedEndTranslation.width / width * lens.length))
                            withAnimation(.smooth(duration: 0.5)) { lens = next }
                        }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            if pinchStart == nil { pinchStart = lens.length }
                            lens.zoom(to: (pinchStart ?? lens.length) / value.magnification, around: value.startAnchor.x)
                        }
                        .onEnded { value in
                            // Pinching out past the whole day goes back to the week.
                            if (pinchStart ?? 0) >= day.length - 1, value.magnification < 0.75 { onPinchOut() }
                            pinchStart = nil
                        }
                )
                .simultaneousGesture(SpatialTapGesture().onEnded { onScrub(lens.date(at: $0.location.x / width), width) })
        }
        .frame(height: Self.top + Self.lane * CGFloat(Self.lanes.count) + (other == nil ? 0 : 74))
        .accessibilityElement(children: .ignore).accessibilityLabel("Timeline of the day").accessibilityValue("Use Previous event and Next event, or the list below.").accessibilityIdentifier("timeline")
    }

    private struct LensCanvas: View, Animatable {
        var day: ReplayDay, other: ReplayDay?, shift: Double, zone: TimeZone, bounds: Range<Date>
        var start: Double, length: Double, cursor: Double, isScrubbing: Bool
        nonisolated var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Double> {
            get { .init(.init(start, length), cursor) }
            set { start = newValue.first.first; length = newValue.first.second; cursor = newValue.second }
        }

        var body: some View {
            Canvas { context, size in draw(context, size) }
        }

        private func draw(_ context: GraphicsContext, _ size: CGSize) {
            var lens = ReplayLens(bounds)
            lens.zoom(to: length, around: 0)
            lens.pan(to: Date(timeIntervalSinceReferenceDate: start))
            axis(context, size, lens)
            for (index, lane) in ReplayTimeline.lanes.enumerated() {
                let y: CGFloat = ReplayTimeline.top + ReplayTimeline.lane * (CGFloat(index) + 0.62)
                var base = Path()
                base.move(to: CGPoint(x: 0, y: y))
                base.addLine(to: CGPoint(x: size.width, y: y))
                let isOpen = lane == .phone && day.coverage != .confirmed
                context.stroke(base, with: .color(Palette.secondary.opacity(0.3)), style: StrokeStyle(lineWidth: 1, dash: isOpen ? [1.5, 4] : []))
                paint(day, lane, y, lens, size, context, height: 13)
                context.draw(Text(lane.title).font(.caption2.weight(.medium)).foregroundStyle(Palette.secondary), at: CGPoint(x: 8, y: y - 16), anchor: .leading)
            }
            if let other { compare(other, context, size, lens) }
            if cursor > 0 { crosshair(context, size, lens) }
        }

        private func axis(_ context: GraphicsContext, _ size: CGSize, _ lens: ReplayLens) {
            let plain = Date.FormatStyle(timeZone: zone)
            let style = lens.step < 60 ? plain.minute().second() : lens.step >= 3_600 ? plain.hour() : plain.hour().minute()
            for tick in lens.ticks(zone: zone) {
                let x = CGFloat(lens.fraction(tick)) * size.width
                var line = Path()
                line.move(to: CGPoint(x: x, y: ReplayTimeline.top - 4))
                line.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(line, with: .color(Palette.hairline.opacity(0.7)), lineWidth: 1)
                let anchor: UnitPoint = x < 20 ? .leading : x > size.width - 20 ? .trailing : .center
                context.draw(Text(tick.formatted(style)).font(.caption2.monospacedDigit()).foregroundStyle(Palette.secondary), at: CGPoint(x: min(size.width - 4, max(4, x)), y: 8), anchor: anchor)
            }
        }

        /// The second day, one lane for phone and one for work, slid to match.
        private func compare(_ other: ReplayDay, _ context: GraphicsContext, _ size: CGSize, _ lens: ReplayLens) {
            var moved = other
            let slide: Double = day.start.timeIntervalSince(other.start) + shift
            moved.spans = other.spans.map { span in
                var next = span
                next.start = span.start.addingTimeInterval(slide)
                next.end = span.end.addingTimeInterval(slide)
                next.plannedEnd = span.plannedEnd?.addingTimeInterval(slide)
                return next
            }
            moved.marks = other.marks.map { mark in var next = mark; next.at = mark.at.addingTimeInterval(slide); return next }
            let y: CGFloat = ReplayTimeline.top + ReplayTimeline.lane * CGFloat(ReplayTimeline.lanes.count) + 34
            context.fill(Path(CGRect(x: 0, y: y - 30, width: size.width, height: 70)), with: .color(Palette.surface))
            context.draw(Text(Phrase.mediumDate(other.day)).font(.caption2.weight(.medium)).foregroundStyle(Palette.secondary), at: CGPoint(x: 8, y: y - 20), anchor: .leading)
            paint(moved, .phone, y, lens, size, context, height: 11)
            paint(moved, .planned, y + 18, lens, size, context, height: 11)
            paint(moved, .work, y + 18, lens, size, context, height: 9)
            paint(moved, .marks, y + 18, lens, size, context, height: 9)
        }

        private func crosshair(_ context: GraphicsContext, _ size: CGSize, _ lens: ReplayLens) {
            let x = CGFloat(lens.fraction(Date(timeIntervalSinceReferenceDate: cursor))) * size.width
            var hair = Path()
            hair.move(to: CGPoint(x: x, y: ReplayTimeline.top - 6))
            hair.addLine(to: CGPoint(x: x, y: size.height))
            var glow = context
            glow.addFilter(.blur(radius: 5))
            glow.stroke(hair, with: .color(Palette.ink.opacity(isScrubbing ? 0.9 : 0.45)), lineWidth: 4)
            context.stroke(hair, with: .color(Palette.ink), lineWidth: 1.4)
            context.fill(Path(ellipseIn: CGRect(x: x - 4.5, y: ReplayTimeline.top - 10, width: 9, height: 9)), with: .color(Palette.ink))
        }

        private func paint(_ day: ReplayDay, _ lane: ReplayLane, _ y: CGFloat, _ lens: ReplayLens, _ size: CGSize, _ context: GraphicsContext, height: CGFloat) {
            if lane == .marks {
                for mark in day.marks where mark.kind != .answered {
                    // A date with no time belongs to the whole day, so it sits at the edge without a position.
                    let x = mark.precision == .day ? size.width - 16 : lens.fraction(mark.at) * size.width
                    if x > -10, x < size.width + 10 { ReplayInk.draw(mark, at: x, y: y, size: 13, in: context) }
                }
                return
            }
            let pieces = ReplaySampler.pieces(day.spans.filter { $0.lane == lane }, lens: lens, width: size.width)
            var glow = context; glow.addFilter(.blur(radius: 6)); glow.opacity = 0.5
            for piece in pieces where piece.span.evidence == .recorded { ReplayInk.draw(piece.span, from: piece.from - 1, to: piece.to + 1, y: y, height: height + 2, in: glow) }
            for piece in pieces.sorted(by: { ($0.span.evidence == .planned ? 0 : 1) < ($1.span.evidence == .planned ? 0 : 1) }) { ReplayInk.draw(piece.span, from: piece.from, to: piece.to, y: y, height: piece.span.evidence == .planned ? height + 5 : height, in: context) }
        }
    }
}

extension ReplayLane {
    var title: String {
        switch self {
        case .phone: String(localized: "Phone")
        case .routine: String(localized: "Routine")
        case .planned: String(localized: "Planned work")
        case .work: String(localized: "Work")
        case .marks: String(localized: "Deadlines")
        }
    }
}
