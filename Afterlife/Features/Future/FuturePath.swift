import SwiftUI

/// The plan as a path toward morning. Stars behind "Today" were logged. Rings ahead of it are only
/// arithmetic: one for each session the plan would hold. The two never share a mark.
struct FuturePath: View {
    var plan: ScenarioPlan
    var projection: Projection
    /// Days before today for each logged session, up to four weeks back.
    var logged: [Int]
    var tint: StarCategory
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize = 58.0
    @State private var week: Int?
    @State private var drawn = 0.0

    var body: some View {
        let last = max(1, projection.points.count - 1), shown = min(week ?? last, last), minutes = projection.points[min(shown, projection.points.count - 1)].minutes
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Phrase.hours(minutes: minutes)).font(.numeral(heroSize)).minimumScaleFactor(0.4).lineLimit(1)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: minutes)).animation(Motion.quick, value: minutes)
                Text(shown == last ? String(localized: "possible by \(Phrase.fullDate(projection.lastDay)) if this plan happened") : String(localized: "possible after \(Phrase.weeks(shown)) if this plan happened"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine).accessibilityIdentifier("projectedHours")
            .padding(.horizontal, 22).padding(.top, 20)
            GeometryReader { space in
                let size = space.size
                ZStack {
                    PathLights(plan: plan, logged: logged, tint: tint, weeks: Double(last), mark: Double(shown), drawn: reduceMotion ? 1 : drawn)
                    handle(shown, last, size)
                }
                .coordinateSpace(.named("path")).contentShape(.rect)
                .onTapGesture { move(to: $0, last, size) }
            }
            .frame(height: 270)
            FlowLayout(spacing: 14) {
                HStack(spacing: 6) { Circle().fill(Palette.category(tint)).frame(width: 9, height: 9); Text("Logged") }
                HStack(spacing: 6) { Circle().strokeBorder(Palette.aurora, lineWidth: 1.5).frame(width: 9, height: 9); Text("Projected") }
                if plan.followThrough < 1 { HStack(spacing: 6) { Circle().fill(Palette.ink.opacity(0.4)).frame(width: 4, height: 4); Text("Missed at this follow-through") } }
            }
            .font(.footnote).foregroundStyle(Palette.ink.opacity(0.85)).padding(.horizontal, 22).padding(.bottom, 18).accessibilityHidden(true)
        }
        .background {
            SkyStill(phase: .dawn, waterline: 0.40)
            // Holds under the words at the top, then lets the sunrise through.
            let night = Color(uiColor: UIColor(hex: 0x070B14))
            LinearGradient(stops: [.init(color: night.opacity(0.66), location: 0), .init(color: night.opacity(0.58), location: 0.26), .init(color: night.opacity(0.18), location: 0.5), .init(color: night.opacity(0.6), location: 1)], startPoint: .top, endPoint: .bottom)
        }
        .clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous)).foregroundStyle(Palette.ink)
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(Touch.snap, trigger: week)
        .onChange(of: last) { week = nil }
        .onAppear { withAnimation(.easeOut(duration: 1.3).delay(0.15)) { drawn = 1 } }
    }

    private func handle(_ shown: Int, _ last: Int, _ size: CGSize) -> some View {
        let spot = PathShape.point(PathShape.share(Double(shown), of: Double(last)), size)
        return Circle().fill(.white).frame(width: 20, height: 20).shadow(color: Palette.aurora, radius: 9)
            .frame(width: 64, height: 64).contentShape(.circle)
            .position(spot).animation(reduceMotion ? nil : Motion.quick, value: shown)
            .highPriorityGesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("path")).onChanged { move(to: $0.location, last, size) })
            .accessibilityElement().accessibilityLabel("Look along the path").accessibilityValue("\(Phrase.weeks(shown)), \(Phrase.hours(minutes: projection.points[min(shown, projection.points.count - 1)].minutes))")
            .accessibilityAdjustableAction { direction in week = min(last, max(0, shown + (direction == .increment ? 1 : -1))) }
            .accessibilityIdentifier("scrubFuture")
    }

    private func move(to point: CGPoint, _ last: Int, _ size: CGSize) {
        let near = (0...last).min { a, b in PathShape.gap(point, Double(a), of: Double(last), size) < PathShape.gap(point, Double(b), of: Double(last), size) }
        if near != week { week = near }
    }
}

/// Where a week sits on the path. Distance along it is time; nothing else is read from its shape.
enum PathShape {
    static let before = 0.2

    static func share(_ week: Double, of weeks: Double) -> Double {
        week < 0 ? before * max(0, 1 + week / 4) : before + (1 - before) * min(1, week / max(1, weeks))
    }

    static func point(_ t: Double, _ size: CGSize) -> CGPoint {
        let w = Double(size.width), h = Double(size.height), u = 1 - t
        let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
        let x = a * 0.05 + b * 0.46 + c * 0.40 + d * 0.90, y = a * 0.80 + b * 1.02 + c * 0.30 + d * 0.22
        return CGPoint(x: x * w, y: y * h)
    }

    static func gap(_ point: CGPoint, _ week: Double, of weeks: Double, _ size: CGSize) -> Double {
        let spot = self.point(share(week, of: weeks), size)
        return hypot(spot.x - point.x, spot.y - point.y)
    }

    /// Whether session number `index` is drawn as kept, spread evenly so the share is right at any length.
    static func isKept(_ index: Int, share: Double) -> Bool { (Double(index + 1) * share).rounded(.down) > (Double(index) * share).rounded(.down) }
}

private struct PathLights: View, Animatable {
    var plan: ScenarioPlan
    var logged: [Int]
    var tint: StarCategory
    var weeks: Double
    var mark: Double
    var drawn: Double
    nonisolated var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(weeks, AnimatablePair(mark, drawn)) }
        set { weeks = newValue.first; mark = newValue.second.first; drawn = newValue.second.second }
    }

    var body: some View { Canvas { context, size in draw(context, size) }.accessibilityHidden(true) }

    private func line(_ from: Double, _ to: Double, _ size: CGSize) -> Path {
        Path { path in
            guard to > from else { return }
            path.move(to: PathShape.point(from, size))
            for step in 1...40 { path.addLine(to: PathShape.point(from + (to - from) * Double(step) / 40, size)) }
        }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let today = PathShape.before, end = today + (1 - today) * drawn, marked = min(end, PathShape.share(mark, of: weeks))
        context.stroke(line(0, today, size), with: .color(.white.opacity(0.55)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        context.stroke(line(today, end, size), with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1.5, 6]))
        var glow = context
        glow.addFilter(.blur(radius: 8))
        glow.stroke(line(today, marked, size), with: .color(Palette.aurora.opacity(0.75)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
        rings(context, size, end: end, marked: marked)
        for days in logged {
            let spot = PathShape.point(PathShape.share(-Double(days) / 7, of: weeks), size)
            glow.fill(Path(ellipseIn: CGRect(x: spot.x - 6, y: spot.y - 6, width: 12, height: 12)), with: .color(Palette.category(tint).opacity(0.5)))
            context.fill(Path(ellipseIn: CGRect(x: spot.x - 5, y: spot.y - 5, width: 10, height: 10)), with: .color(Palette.category(tint)))
            context.stroke(Path(ellipseIn: CGRect(x: spot.x - 5, y: spot.y - 5, width: 10, height: 10)), with: .color(.white.opacity(0.7)), lineWidth: 1)
        }
        post(today, String(localized: "Today"), isStrong: true, context, size)
        // Quarter marks, so distance reads as time.
        for quarter in 1...4 {
            let week = weeks * Double(quarter) / 4, share = PathShape.share(week, of: weeks)
            if share <= end + 0.001 { post(share, String(localized: "\(Int(week.rounded())) wk"), isStrong: false, context, size) }
        }
    }

    private func rings(_ context: GraphicsContext, _ size: CGSize, end: Double, marked: Double) {
        let each = plan.weekdays.isEmpty ? plan.sessionsPerWeek : plan.weekdays.count, count = Int((Double(each) * weeks).rounded())
        guard count > 0 else { return }
        // Rings shrink when there are many, so they stay apart.
        let room = Double(size.width) * 1.05 / Double(count)
        for index in 0..<count {
            let share = PathShape.share((Double(index) + 0.5) / Double(each), of: weeks)
            guard share <= end else { return }
            let spot = PathShape.point(share, size), far = 1 - 0.35 * share, isKept = PathShape.isKept(index, share: plan.followThrough), isPassed = share <= marked
            let radius = min(5.5, max(1.3, room * 0.42)) * far
            if isKept {
                let ring = Path(ellipseIn: CGRect(x: spot.x - radius, y: spot.y - radius, width: radius * 2, height: radius * 2))
                if radius > 2.4 { context.fill(ring, with: .color(Color(uiColor: UIColor(hex: 0x070B14)).opacity(0.5))) }
                context.stroke(ring, with: .color(isPassed ? Palette.aurora : .white.opacity(0.7)), lineWidth: radius > 2.4 ? 1.6 : 1)
            } else {
                context.fill(Path(ellipseIn: CGRect(x: spot.x - 1.5, y: spot.y - 1.5, width: 3, height: 3)), with: .color(.white.opacity(0.4)))
            }
        }
    }

    private func post(_ share: Double, _ title: String, isStrong: Bool, _ context: GraphicsContext, _ size: CGSize) {
        let spot = PathShape.point(share, size)
        let text = context.resolve(Text(title).font(.system(size: 12, weight: isStrong ? .semibold : .medium)).monospacedDigit().foregroundStyle(.white.opacity(isStrong ? 1 : 0.85)))
        if isStrong {
            var stem = Path()
            stem.move(to: CGPoint(x: spot.x, y: spot.y - 24))
            stem.addLine(to: spot)
            context.stroke(stem, with: .color(.white), lineWidth: 1.5)
            context.draw(text, at: CGPoint(x: spot.x, y: spot.y - 34))
        } else { context.draw(text, at: CGPoint(x: min(spot.x + 24, size.width - 26), y: spot.y + 20)) }
    }
}

/// All four distances at once, so they can be compared before one is chosen.
struct HorizonPicker: View {
    var plan: ScenarioPlan
    var choose: (Int) -> Void

    var body: some View {
        AdaptiveRow(spacing: 8) {
            ForEach(FutureEngine.horizons, id: \.self) { weeks in
                let isSelected = plan.weeks == weeks, hours = Phrase.hours(minutes: at(weeks))
                Button { choose(weeks) } label: {
                    VStack(spacing: 2) {
                        Text(hours).font(.time(.body, weight: .semibold)).contentTransition(.numericText())
                        Text("\(weeks) wk").font(.footnote).foregroundStyle(isSelected ? Palette.onPrimary.opacity(0.85) : Palette.secondary)
                    }
                    .lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(isSelected ? Palette.onPrimary : Palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 58).padding(.horizontal, 4)
                    .background(isSelected ? Palette.primary : Palette.control, in: .rect(cornerRadius: Metrics.smallCorner, style: .continuous)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityLabel(Phrase.weeks(weeks)).accessibilityValue(hours).accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                .accessibilityIdentifier("horizon.\(weeks)")
            }
        }
        .animation(Motion.quick, value: plan).sensoryFeedback(Touch.choose, trigger: plan.weeks)
    }

    private func at(_ weeks: Int) -> Double {
        var other = plan
        other.weeks = weeks
        return FutureEngine.project(other).adjustedMinutes
    }
}
