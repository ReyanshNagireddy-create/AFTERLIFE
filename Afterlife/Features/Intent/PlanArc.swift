import SwiftUI

/// The shape of one plan. It begins as a shallow arc and closes into a ring as the time runs out,
/// so how much is left can be felt before it's read. In Weekly Replay the same line lies flat.
struct PlanArcGeometry: Equatable, Sendable {
    /// 0 is a flat line, 1 is a full ring.
    var bend: Double
    var size: CGSize
    var inset: CGFloat = 12

    /// A line of constant length, curled by `bend`. `t` runs from 0 at the start to 1 at the end.
    func point(_ t: Double) -> CGPoint {
        let angle = max(0.0001, bend * 2 * .pi)
        // The ring fits the height; the flat line fits the width. Between them the length eases across.
        let ring = Double(min(size.height, size.width) / 2 - inset) * 2 * .pi, flat = Double(size.width - inset * 2)
        let length = flat + (ring - flat) * bend, radius = length / angle, turn = (t - 0.5) * angle
        let x = radius * sin(turn), y = radius * (1 - cos(turn))
        // Center what is drawn, whatever its curl.
        let height = radius * (1 - cos(angle / 2)) , drop = bend > 0.5 ? radius * 2 : height
        return CGPoint(x: size.width / 2 + x, y: (size.height - drop) / 2 + y)
    }

    func path(_ from: Double, _ to: Double) -> Path {
        Path { path in
            guard to > from else { return }
            let steps = max(2, Int((to - from) * 90))
            for step in 0...steps {
                let point = point(from + (to - from) * Double(step) / Double(steps))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }
}

/// A running plan as a line of light. The first stretch is solid and any added minutes are dashed.
struct PlanArc: View, Animatable {
    /// Share of the whole plan that has passed, from 0 to 1.
    var elapsed: Double
    /// Where the first planned stretch ends, from 0 to 1. Anything after it was added later.
    var original: Double = 1
    nonisolated var animatableData: AnimatablePair<Double, Double> { get { .init(elapsed, original) } set { elapsed = newValue.first; original = newValue.second } }

    var body: some View {
        Canvas { context, size in
            let passed = min(1, max(0, elapsed))
            // Shallow at first, then closing quickly over the last fifth.
            let bend = 0.34 + 0.16 * passed + 0.5 * pow(passed, 6), shape = PlanArcGeometry(bend: min(1, bend), size: size)
            let light = Palette.aurora
            context.stroke(shape.path(0, original), with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            if original < 1 { context.stroke(shape.path(original + 0.012, 1), with: .color(Palette.solar.opacity(0.55)), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 7])) }
            var glow = context
            glow.addFilter(.blur(radius: 6))
            glow.opacity = 0.75
            glow.stroke(shape.path(0, min(passed, original)), with: .color(light), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            context.stroke(shape.path(0, min(passed, original)), with: .color(light), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            if passed > original { context.stroke(shape.path(original + 0.012, passed), with: .color(Palette.solar), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [2, 7])) }
            let head = shape.point(passed)
            context.fill(Path(ellipseIn: CGRect(x: head.x - 14, y: head.y - 14, width: 28, height: 28)), with: .radialGradient(Gradient(colors: [.white.opacity(0.7), light.opacity(0.25), .clear]), center: head, startRadius: 0, endRadius: 14))
            context.fill(Path(ellipseIn: CGRect(x: head.x - 4.5, y: head.y - 4.5, width: 9, height: 9)), with: .color(.white))
        }
        .accessibilityHidden(true)
    }
}
