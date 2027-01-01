import SwiftUI

/// How each kind of record is drawn. The pattern says how sure it is and the color says what it is,
/// so neither has to be read from the other.
enum ReplayInk {
    static func color(_ span: ReplaySpan) -> Color { span.isSchool || span.lane == .work ? Palette.lavender : span.lane == .routine ? Palette.secondary : Palette.aurora }

    static func draw(_ span: ReplaySpan, from: CGFloat, to: CGFloat, y: CGFloat, height: CGFloat, in context: GraphicsContext, lift: (CGFloat) -> CGFloat = { _ in 0 }) {
        let width = max(2.5, to - from), color = color(span), middle = from + width / 2
        let frame = CGRect(x: from, y: y - height / 2 + lift(middle), width: width, height: height), corner = min(height / 2, width / 2)
        let shape = Path(roundedRect: frame, cornerRadius: corner, style: .continuous)
        switch span.evidence {
        case .planned:
            context.stroke(Path(roundedRect: frame.insetBy(dx: 0.6, dy: 0.6), cornerRadius: corner, style: .continuous), with: .color(color.opacity(span.lane == .routine ? 0.45 : 0.75)), lineWidth: 1.2)
        case .recorded:
            context.fill(shape, with: .color(color))
            if let limit = span.plannedEnd, limit < span.end, span.length > 0 {
                // The part past the plan, never shorter than it can be seen.
                let share = max(0, limit.timeIntervalSince(span.start) / span.length), edge = from + width * share
                var over = context
                over.clip(to: shape)
                over.fill(Path(CGRect(x: min(edge, from + width - 2), y: frame.minY, width: max(2, from + width - edge), height: height)), with: .color(Palette.solar))
            }
        case .estimated:
            var hatch = context
            hatch.clip(to: shape)
            hatch.fill(shape, with: .color(color.opacity(0.16)))
            var lines = Path(), x = frame.minX - height
            while x < frame.maxX { lines.move(to: CGPoint(x: x, y: frame.maxY)); lines.addLine(to: CGPoint(x: x + height, y: frame.minY)); x += 4 }
            hatch.stroke(lines, with: .color(color), lineWidth: 1.2)
        case .openEnded:
            let tail = max(width, 16), long = CGRect(x: from, y: frame.minY, width: tail, height: height)
            context.fill(Path(roundedRect: long, cornerRadius: height / 2, style: .continuous), with: .linearGradient(Gradient(colors: [color.opacity(0.8), color.opacity(0)]), startPoint: CGPoint(x: from, y: 0), endPoint: CGPoint(x: from + tail, y: 0)))
        }
    }

    static func draw(_ mark: ReplayMark, at x: CGFloat, y: CGFloat, size: CGFloat, in context: GraphicsContext) {
        let box = CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)
        switch mark.kind {
        case .turnedIn: context.fill(diamond(box), with: .color(Palette.lavender))
        case .reclaimed: context.stroke(diamond(box), with: .color(Palette.lavender), style: StrokeStyle(lineWidth: 1.6, dash: [2.5, 2]))
        case .returned: context.stroke(diamond(box), with: .color(Palette.lavender), lineWidth: 1.6)
        case .due:
            var flag = Path(); flag.move(to: CGPoint(x: x, y: box.minY - 3)); flag.addLine(to: CGPoint(x: x, y: box.maxY + 3))
            context.stroke(flag, with: .color(Palette.ink), lineWidth: 1.6)
            var tip = Path(); tip.move(to: CGPoint(x: x, y: box.minY - 3)); tip.addLine(to: CGPoint(x: x + size * 0.62, y: box.minY)); tip.addLine(to: CGPoint(x: x, y: box.minY + 4)); tip.closeSubpath()
            context.fill(tip, with: .color(Palette.ink))
        case .answered, .started, .signal: context.fill(Path(ellipseIn: box.insetBy(dx: size * 0.28, dy: size * 0.28)), with: .color(Palette.ink))
        }
    }

    static func diamond(_ box: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: box.midX, y: box.minY)); path.addLine(to: CGPoint(x: box.maxX, y: box.midY)); path.addLine(to: CGPoint(x: box.midX, y: box.maxY)); path.addLine(to: CGPoint(x: box.minX, y: box.midY)); path.closeSubpath()
        }
    }
}

/// The ink explained once, with the same shapes that are drawn.
struct ReplayKey: View {
    var body: some View {
        FlowLayout(spacing: 14) {
            item("Planned", .planned); item("Recorded", .recorded); item("Past the plan", .recorded, over: true); item("≈ Estimated", .estimated); item("School", .recorded, school: true); item("Unknown end", .openEnded)
            HStack(spacing: 6) { Canvas { c, s in c.fill(ReplayInk.diamond(CGRect(origin: .zero, size: s)), with: .color(Palette.lavender)) }.frame(width: 11, height: 11); Text("Turned in") }
        }
        .font(.caption).foregroundStyle(Palette.secondary).accessibilityElement(children: .combine).accessibilityLabel("Key: thin outline is planned, solid is recorded, amber is past the plan, hatching is estimated, purple is school, a fading end is unknown, a diamond is turned in")
    }

    private func item(_ title: LocalizedStringKey, _ evidence: Evidence, over: Bool = false, school: Bool = false) -> some View {
        HStack(spacing: 6) {
            Canvas { context, size in
                let start = Date(timeIntervalSinceReferenceDate: 0)
                ReplayInk.draw(ReplaySpan(id: "key", lane: .phone, start: start, end: start.addingTimeInterval(10), evidence: evidence, title: "", isSchool: school, plannedEnd: over ? start.addingTimeInterval(4) : nil), from: 0, to: size.width, y: size.height / 2, height: 8, in: context)
            }
            .frame(width: 24, height: 12)
            Text(title)
        }
    }
}
