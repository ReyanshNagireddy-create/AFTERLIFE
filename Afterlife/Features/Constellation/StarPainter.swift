import SwiftUI

/// Draws stars and the lines between them. Each kind has its own outline as well as its own color.
enum StarPainter {
    static func shape(_ category: StarCategory, in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY), r = rect.width / 2
        func spikes(_ count: Int, inner: CGFloat) -> Path {
            Path { path in
                for step in 0..<(count * 2) {
                    let angle = CGFloat(step) * .pi / CGFloat(count) - .pi / 2, length = step.isMultiple(of: 2) ? r : r * inner
                    let point = CGPoint(x: c.x + cos(angle) * length, y: c.y + sin(angle) * length)
                    if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                path.closeSubpath()
            }
        }
        switch category {
        case .learning: return spikes(2, inner: 0.62)
        case .creativity:
            return Path { path in
                // Four curved points.
                path.move(to: CGPoint(x: c.x, y: c.y - r * 1.15))
                for turn in 1...4 {
                    let angle = CGFloat(turn) * .pi / 2 - .pi / 2
                    path.addQuadCurve(to: CGPoint(x: c.x + cos(angle) * r * 1.15, y: c.y + sin(angle) * r * 1.15), control: c)
                }
            }
        case .growth: return spikes(3, inner: 0.5)
        case .rest:
            return Path { path in
                path.addArc(center: c, radius: r * 0.92, startAngle: .degrees(48), endAngle: .degrees(-48), clockwise: false)
                path.addArc(center: CGPoint(x: c.x + r * 0.62, y: c.y), radius: r * 0.69, startAngle: .degrees(-96), endAngle: .degrees(96), clockwise: true)
                path.closeSubpath()
            }
        case .relationships: return Path(ellipseIn: rect.insetBy(dx: r * 0.12, dy: r * 0.12))
        case .milestone: return spikes(5, inner: 0.44)
        }
    }

    /// `glow` from 0 to 1 is how lit the star is. A just-arrived or selected star is brighter.
    static func draw(_ category: StarCategory, at point: CGPoint, size: CGFloat, glow: Double, in context: GraphicsContext, hasPhoto: Bool = false) {
        let color = Palette.category(category), halo = size * (2.4 + 1.8 * glow)
        context.fill(Path(ellipseIn: CGRect(x: point.x - halo, y: point.y - halo, width: halo * 2, height: halo * 2)),
                     with: .radialGradient(Gradient(stops: [.init(color: color.opacity(0.34 + 0.3 * glow), location: 0), .init(color: color.opacity(0.10), location: 0.42), .init(color: color.opacity(0), location: 1)]), center: point, startRadius: 0, endRadius: halo))
        let rect = CGRect(x: point.x - size, y: point.y - size, width: size * 2, height: size * 2)
        context.fill(shape(category, in: rect), with: .color(color))
        // A bright core, the way a real star burns out in a photograph.
        context.fill(shape(category, in: rect.insetBy(dx: size * 0.42, dy: size * 0.42)), with: .color(.white.opacity(0.62 + 0.38 * glow)))
        if hasPhoto { context.stroke(Path(ellipseIn: rect.insetBy(dx: -size * 0.55, dy: -size * 0.55)), with: .color(.white.opacity(0.5)), lineWidth: 1) }
    }

    /// Radius in points. Longer activities are a little larger, and never small enough to miss.
    static func size(_ star: Star) -> CGFloat {
        star.category == .milestone ? 8.5 : 5 + min(3.5, sqrt(CGFloat(max(1, star.minutes))) * 0.45)
    }
}

/// A star outside the sky: in lists, legends and buttons.
struct StarMark: View {
    var category: StarCategory
    var size: CGFloat = 12
    var body: some View {
        StarPainter.shape(category, in: CGRect(x: 0, y: 0, width: size, height: size)).fill(Palette.category(category)).frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// One week's stars, drawn small. Used on Today and in recaps.
struct WeekStars: View {
    var constellation: Constellation
    var center: CGPoint
    var newest: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrival: Double = 1

    var body: some View {
        WeekStarsCanvas(constellation: constellation, center: center, newest: newest, arrival: arrival)
            .onChange(of: newest) { _, star in
                guard star != nil, !reduceMotion else { return }
                arrival = 0
                withAnimation(Motion.achievement) { arrival = 1 }
            }
            .accessibilityHidden(true)
    }
}

private struct WeekStarsCanvas: View, Animatable {
    var constellation: Constellation
    var center: CGPoint
    var newest: UUID?
    var arrival: Double
    nonisolated var animatableData: Double { get { arrival } set { arrival = newValue } }

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / ConstellationEngine.week.width, size.height / (ConstellationEngine.week.height - 60))
            func point(_ star: Star) -> CGPoint { CGPoint(x: size.width / 2 + (star.place.x - center.x) * scale, y: size.height / 2 + (star.place.y - center.y - 14) * scale) }
            let byID = Dictionary(constellation.stars.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for link in constellation.links {
                guard let from = byID[link.from], let to = byID[link.to] else { continue }
                var line = Path()
                line.move(to: point(from))
                line.addLine(to: point(to))
                let isNew = to.id == newest
                context.stroke(isNew ? line.trimmedPath(from: 0, to: min(1, arrival)) : line, with: .color(.white.opacity(0.26)), lineWidth: 1)
            }
            for star in constellation.stars {
                let isNew = star.id == newest, lift = isNew ? CGFloat(1 - min(1, arrival)) * 40 : 0
                var place = point(star)
                place.y += lift
                StarPainter.draw(star.category, at: place, size: StarPainter.size(star) * max(0.8, min(1, scale)) * (isNew ? CGFloat(0.4 + 0.6 * arrival) : 1),
                                 glow: isNew ? 1.6 - min(1.2, arrival) : 0.1, in: context, hasPhoto: star.hasPhoto)
            }
        }
    }
}
