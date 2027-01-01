import SwiftUI

/// A stretch of time as stars over the landscape. The picture is drawn once and kept.
struct SpreadSky: View {
    var spread: StarSpread
    var phase: SkyPhase
    var waterline: Float = 0.30

    var body: some View {
        ZStack {
            SkyStill(phase: phase, waterline: waterline)
            LinearGradient(colors: [Color(uiColor: UIColor(hex: 0x070B14)).opacity(0.38), .clear], startPoint: .top, endPoint: .center)
            SpreadStars(spread: spread, depth: 1 - Double(waterline))
        }
        .clipped().accessibilityHidden(true)
    }
}

/// Just the stars, in the part of the frame above the water. `drawn` runs from 0 to 1 as they appear one after another.
struct SpreadStars: View, Animatable {
    var spread: StarSpread
    var depth = 0.7
    var drawn = 1.0
    nonisolated var animatableData: Double { get { drawn } set { drawn = newValue } }

    var body: some View {
        Canvas { context, size in
            let sky = CGRect(x: 0, y: size.height * 0.05, width: size.width, height: size.height * depth * 0.84)
            for line in spread.lines {
                let share = Self.share(max(line.from, line.to), of: spread.marks.count, drawn: drawn)
                guard share > 0 else { continue }
                var path = Path()
                path.move(to: Self.point(spread.marks[line.from], in: sky))
                path.addLine(to: Self.point(spread.marks[line.to], in: sky))
                context.stroke(path.trimmedPath(from: 0, to: share), with: .color(.white.opacity(0.32)), lineWidth: 1)
            }
            for (index, mark) in spread.marks.enumerated() {
                let share = Self.share(index, of: spread.marks.count, drawn: drawn)
                guard share > 0 else { continue }
                StarPainter.draw(mark.category, at: Self.point(mark, in: sky), size: mark.size * (0.5 + 0.5 * share), glow: 1.2 - share, in: context, hasPhoto: mark.hasPhoto)
            }
        }
        .environment(\.colorScheme, .dark).accessibilityHidden(true)
    }

    nonisolated static func point(_ mark: StarSpread.Mark, in sky: CGRect) -> CGPoint { CGPoint(x: sky.minX + mark.place.x * sky.width, y: sky.minY + mark.place.y * sky.height) }

    /// How far along one star is while all of them are appearing. Each takes a quarter of the whole time.
    nonisolated static func share(_ index: Int, of count: Int, drawn: Double) -> Double {
        let start = count < 2 ? 0 : 0.75 * Double(index) / Double(count - 1)
        return min(1, max(0, (drawn - start) / 0.25))
    }
}

extension StarPainter {
    /// The same star for pictures and films, which are drawn away from the screen.
    static func paint(_ category: StarCategory, at point: CGPoint, size: CGFloat, glow: CGFloat = 0.1, in context: CGContext) {
        let color = UIColor(Palette.category(category)).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)), halo = size * (2.4 + 1.8 * glow)
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        let stops = [color.withAlphaComponent(0.34 + 0.3 * glow).cgColor, color.withAlphaComponent(0.10).cgColor, color.withAlphaComponent(0).cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: space, colors: stops, locations: [0, 0.42, 1]) { context.drawRadialGradient(gradient, startCenter: point, startRadius: 0, endCenter: point, endRadius: halo, options: []) }
        let rect = CGRect(x: point.x - size, y: point.y - size, width: size * 2, height: size * 2)
        context.setFillColor(color.cgColor)
        context.addPath(shape(category, in: rect).cgPath)
        context.fillPath()
        context.setFillColor(UIColor.white.withAlphaComponent(min(1, 0.62 + 0.38 * glow)).cgColor)
        context.addPath(shape(category, in: rect.insetBy(dx: size * 0.42, dy: size * 0.42)).cgPath)
        context.fillPath()
    }
}

extension SkyPhase {
    /// The sky at the hour something was written down.
    static func at(_ date: Date, in zone: TimeZone) -> SkyPhase {
        let parts = Calendar(identifier: .gregorian).dateComponents(in: zone, from: date)
        return SkyConfiguration.phase(minute: (parts.hour ?? 12) * 60 + (parts.minute ?? 0))
    }
}
