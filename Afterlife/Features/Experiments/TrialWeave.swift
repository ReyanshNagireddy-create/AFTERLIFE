import SwiftUI

/// The mark of one routine: a circle for A, a rounded square for B. Shape carries the letter, color repeats it.
struct TrialMark: View {
    var condition: TrialCondition
    var size: CGFloat = 30
    var body: some View {
        RoundedRectangle(cornerRadius: condition == .a ? size / 2 : size * 0.26, style: .continuous).fill(condition.color)
            .frame(width: size, height: size)
            .overlay { Text(condition.letter).font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(.white) }
            .accessibilityLabel("Routine \(condition.letter)")
    }
}

extension TrialCondition { var color: Color { self == .a ? Palette.violet : Palette.teal } }

/// Every day of an experiment as one thread. It rises to A and dips to B once a day has come.
/// Days ahead stay on the middle line, so where they sit can't give the order away.
struct TrialTimeline: View {
    var assignments: [TrialAssignment]
    var observations: [TrialObservation]
    var today: LocalDay
    var metric: TrialMetric
    var showsValues: Bool
    @State private var picked: UUID?
    @State private var drawn = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated static let step: CGFloat = 44
    static let height: CGFloat = 148

    var body: some View {
        let byID = Dictionary(observations.map { ($0.assignmentID, $0) }, uniquingKeysWith: { $1 })
        let chosen = assignments.first { $0.id == picked }
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                ZStack(alignment: .topLeading) {
                    Thread(places: assignments.map { place($0) }, known: assignments.filter { $0.day <= today }.count, drawn: reduceMotion ? 1 : drawn)
                    HStack(spacing: 0) {
                        ForEach(assignments) { slot in
                            VStack(spacing: 0) {
                                ZStack {
                                    marker(slot, byID[slot.id]?.value).overlay { if picked == slot.id { shape(slot, 34).strokeBorder(Palette.ink, lineWidth: 2).padding(-5) } }.position(x: Self.step / 2, y: place(slot))
                                }
                                .frame(width: Self.step, height: 118)
                                Text(slot.day.components.day, format: .number).font(.caption.monospacedDigit()).fontWeight(slot.day == today ? .bold : .regular).foregroundStyle(slot.day == today ? Palette.ink : Palette.secondary).dynamicTypeSize(...DynamicTypeSize.xLarge)
                            }
                            .frame(height: Self.height, alignment: .top).contentShape(.rect)
                            .onTapGesture { withAnimation(Motion.quick) { picked = picked == slot.id ? nil : slot.id } }
                        }
                    }
                }
                .frame(width: Self.step * CGFloat(assignments.count), height: Self.height)
            }
            .defaultScrollAnchor(assignments.contains { $0.day < today - 5 } ? .trailing : .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Timeline")
            .accessibilityValue(Text("\(observations.filter { $0.value != nil }.count) of \(Phrase.days(assignments.count)) recorded"))
            Text(chosen.map { sentence($0, byID[$0.id]) } ?? String(localized: "A is above the line and B is below. Tap a day to see it.")).font(.subheadline).foregroundStyle(chosen == nil ? Palette.secondary : Palette.ink)
                .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity).accessibilityIdentifier("trialDay")
        }
        .sensoryFeedback(Touch.choose, trigger: picked)
        .onAppear { withAnimation(.easeOut(duration: 0.9).delay(0.1)) { drawn = 1 } }
    }

    private func place(_ slot: TrialAssignment) -> CGFloat { slot.day > today ? 60 : slot.condition == .a ? 28 : 92 }

    private func shape(_ slot: TrialAssignment, _ size: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: slot.day > today || slot.condition == .a ? size / 2 : size * 0.26, style: .continuous)
    }

    @ViewBuilder private func marker(_ slot: TrialAssignment, _ value: Double?) -> some View {
        let isAhead = slot.day > today, color = slot.condition.color
        // Answers stay hidden until the end, so they can't sway the next ones.
        let isNo = showsValues && metric.isBinary && (value ?? 1) < 0.5
        ZStack {
            shape(slot, 34).fill(Palette.canvas)
            if value != nil { shape(slot, 34).fill(isNo ? color.opacity(0.16) : color) }
            if value == nil || isNo { shape(slot, 34).strokeBorder(isNo ? color : Palette.secondary.opacity(isAhead ? 0.55 : 0.9), style: .init(lineWidth: 1.5, dash: isAhead ? [2.5, 3] : [])) }
            Group {
                if showsValues, let value { metric.isBinary ? Text(Image(systemName: value >= 0.5 ? "checkmark" : "minus")) : Text(value, format: .number.precision(.fractionLength(0))) }
                else if !isAhead { Text(value != nil || slot.day == today ? slot.condition.letter : "?") }
            }
            .font(.system(size: 13, weight: .bold)).foregroundStyle(value != nil && !isNo ? Color.white : isNo ? color : Palette.secondary)
        }
        .frame(width: isAhead ? 20 : 34, height: isAhead ? 20 : 34)
    }

    private func sentence(_ slot: TrialAssignment, _ answer: TrialObservation?) -> String {
        let day = Phrase.mediumDate(slot.day)
        if slot.day > today { return String(localized: "\(day). You’ll see the routine that day.") }
        guard let value = answer?.value else { return String(localized: "\(day), routine \(slot.condition.letter). \(slot.day == today ? String(localized: "Not answered yet") : String(localized: "Not recorded")).") }
        guard showsValues else { return String(localized: "\(day), routine \(slot.condition.letter). Answered.") }
        let shown = metric.isBinary ? (value >= 0.5 ? String(localized: "Yes") : String(localized: "No")) : Phrase.duration(Int(value * 60))
        return String(localized: "\(day), routine \(slot.condition.letter). \(shown).")
    }

    /// A smooth line through the days, solid where they've happened and dotted ahead.
    private struct Thread: View, Animatable {
        var places: [CGFloat]
        var known: Int
        var drawn: Double
        nonisolated var animatableData: Double { get { drawn } set { drawn = newValue } }

        var body: some View {
            Canvas { context, size in
                var clip = context
                clip.clip(to: Path(CGRect(x: 0, y: 0, width: size.width * drawn, height: size.height)))
                clip.stroke(path(from: 0, to: max(0, known - 1)), with: .color(Palette.secondary.opacity(0.55)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                clip.stroke(path(from: max(0, known - 1), to: places.count - 1), with: .color(Palette.secondary.opacity(0.4)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 5]))
            }
            .accessibilityHidden(true)
        }

        private func path(from: Int, to: Int) -> Path {
            Path { path in
                guard !places.isEmpty, to > from else { return }
                func spot(_ index: Int) -> CGPoint { CGPoint(x: TrialTimeline.step * (CGFloat(index) + 0.5), y: places[index]) }
                path.move(to: spot(from))
                for index in (from + 1)...to {
                    let a = spot(index - 1), b = spot(index), middle = (a.x + b.x) / 2
                    path.addCurve(to: b, control1: CGPoint(x: middle, y: a.y), control2: CGPoint(x: middle, y: b.y))
                }
            }
        }
    }
}

/// Where an experiment stands. It really is a sequence: a question, then days, then a result.
struct TrialStages: View {
    enum Stage: Int, CaseIterable {
        case question, days, result
        var title: String { switch self { case .question: String(localized: "Question"); case .days: String(localized: "Days"); case .result: String(localized: "Result") } }
    }
    var stage: Stage
    /// How much of the days is behind, 0...1.
    var share: Double
    var note: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { space in
                let reach = space.size.width * (stage == .question ? 0 : stage == .days ? 0.5 * min(1, max(0.04, share)) : 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.hairline).frame(height: 3)
                    Capsule().fill(Palette.ink).frame(width: max(3, reach), height: 3)
                    ForEach(Stage.allCases, id: \.self) { item in
                        let isReached = item.rawValue <= stage.rawValue && !(item == .days && stage == .days && share < 1)
                        Circle().fill(isReached ? Palette.ink : Palette.canvas).overlay { Circle().strokeBorder(isReached ? Palette.ink : Palette.secondary, lineWidth: 2) }.frame(width: 13, height: 13)
                            .position(x: item == .question ? 6.5 : item == .days ? space.size.width / 2 : space.size.width - 6.5, y: space.size.height / 2)
                    }
                }
            }
            .frame(height: 14).animation(reduceMotion ? nil : Motion.settle, value: stage).animation(reduceMotion ? nil : Motion.settle, value: share)
            HStack {
                Text(Stage.question.title).frame(maxWidth: .infinity, alignment: .leading)
                Text(note).foregroundStyle(Palette.ink)
                Text(Stage.result.title).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.footnote.weight(.medium)).foregroundStyle(Palette.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Stage").accessibilityValue("\(stage.title), \(note)")
    }
}

/// One routine's days, each drawn as its own mark, so the number and what it's out of stay together.
struct ArmMarks: View {
    var condition: TrialCondition
    var arm: ExperimentEngine.Arm
    var metric: TrialMetric
    /// The longest value of both routines, so the two share one scale.
    var longest: Double

    var body: some View {
        if metric.isBinary {
            FlowLayout(spacing: 5) {
                ForEach(0..<arm.planned, id: \.self) { index in
                    let isRecorded = index < arm.recorded, isYes = index < arm.successes, shape = RoundedRectangle(cornerRadius: condition == .a ? 9 : 5, style: .continuous)
                    shape.fill(isYes ? condition.color : isRecorded ? condition.color.opacity(0.14) : .clear)
                        .overlay { shape.strokeBorder(isYes ? .clear : isRecorded ? condition.color : Palette.secondary, style: .init(lineWidth: 1.3, dash: isRecorded ? [] : [2.5, 2.5])) }
                        .overlay { if isRecorded { Image(systemName: isYes ? "checkmark" : "minus").font(.system(size: 8, weight: .heavy)).foregroundStyle(isYes ? Color.white : condition.color) } }
                        .frame(width: 18, height: 18)
                }
            }
            .accessibilityHidden(true)
        } else {
            Canvas { context, size in
                let middle = size.height / 2, room = size.width - 14
                context.fill(Path(CGRect(x: 7, y: middle - 0.5, width: room, height: 1)), with: .color(Palette.hairline))
                for (index, value) in arm.values.enumerated() {
                    let x: CGFloat = 7 + room * CGFloat(value / max(1, longest)), y: CGFloat = middle + CGFloat(index % 3 - 1) * 5
                    let dot = CGRect(x: x - 5, y: y - 5, width: 10, height: 10)
                    context.fill(Path(roundedRect: dot, cornerRadius: condition == .a ? 5 : 2.5), with: .color(condition.color.opacity(0.75)))
                }
                if let median = arm.median {
                    let x: CGFloat = 7 + room * CGFloat(median / max(1, longest))
                    context.fill(Path(roundedRect: CGRect(x: x - 1.5, y: 1, width: 3, height: size.height - 2), cornerRadius: 1.5), with: .color(Palette.ink))
                }
            }
            .frame(height: 32).accessibilityHidden(true)
        }
    }
}
