import SwiftUI

/// The geometry of the sunrise, shared by the screen, the share image and the video.
///
/// One contour line per confirmed moment, stacked from the front of the landscape to the back.
/// The sun's position shows how far through the period today is. Nothing here is a score.
struct HorizonGeometry: Sendable {
    var size: CGSize
    var lines: Int
    /// 0 at the start of the period, 1 at the end.
    var progress: Double
    var seed: UInt64 = 7
    /// How far down the sun may start, as a share of the height. Leaves room for a heading.
    var skyTop: Double = 0.2
    /// Lines to leave space for, so a film can add them one by one without the rest moving.
    var room: Int?

    static let maxLines = 26

    var shownLines: Int { min(lines, Self.maxLines) }
    var spacedLines: Int { max(1, min(max(room ?? 0, lines), Self.maxLines)) }
    var sunRadius: CGFloat { min(size.width, size.height * 1.6) * (skyTop > 0.3 ? 0.125 : 0.15) }

    var sunCenter: CGPoint {
        let t = min(1, max(0, progress))
        let x = size.width * (0.2 + 0.6 * t)
        let lift = sin(.pi * (0.18 + 0.64 * t))
        return CGPoint(x: x, y: size.height * (skyTop + 0.13 * (1 - lift)) + sunRadius)
    }

    /// Index 0 is the nearest line. A single flat line stands in when nothing is recorded.
    func line(_ index: Int) -> CGPath { curve(index, closed: false) }
    func ground(_ index: Int) -> CGPath { curve(index, closed: true) }

    func baseline(_ index: Int) -> CGFloat {
        let count = spacedLines
        let front = size.height * 0.93
        // Lines close up as they are added so a full week still fits.
        let gap = min(size.height * 0.085, size.height * 0.5 / CGFloat(count))
        return front - CGFloat(index) * gap
    }

    private func curve(_ index: Int, closed: Bool) -> CGPath {
        var random = SeededGenerator(seed: seed &+ UInt64(index) &* 977)
        func unit() -> CGFloat { CGFloat(Double(random.next() >> 11) / Double(1 << 53)) }
        let base = baseline(index)
        let depth = CGFloat(index) / CGFloat(max(1, Self.maxLines))
        let amplitude = size.height * (0.055 + 0.03 * unit()) * (1 - depth * 0.35) * (lines == 0 ? 0.35 : 1)
        let phase1 = unit() * 2 * .pi, phase2 = unit() * 2 * .pi
        let wave1 = 0.8 + unit() * 0.6, wave2 = 1.7 + unit() * 0.9
        let path = CGMutablePath()
        let steps = 72
        var points: [CGPoint] = []
        for step in 0...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let y = base - amplitude * (0.62 * sin(t * wave1 * 2 * .pi + phase1) + 0.38 * sin(t * wave2 * 2 * .pi + phase2))
            points.append(CGPoint(x: (t * 1.04 - 0.02) * size.width, y: y))
        }
        path.move(to: points[0])
        for i in 1..<points.count {
            let mid = CGPoint(x: (points[i - 1].x + points[i].x) / 2, y: (points[i - 1].y + points[i].y) / 2)
            path.addQuadCurve(to: mid, control: points[i - 1])
        }
        path.addLine(to: points[points.count - 1])
        if closed {
            path.addLine(to: CGPoint(x: size.width * 1.02, y: size.height + 2))
            path.addLine(to: CGPoint(x: -size.width * 0.02, y: size.height + 2))
            path.closeSubpath()
        }
        return path
    }
}

/// Colors for one drawing of the horizon, resolved up front so any thread can draw it.
struct HorizonInk: Sendable {
    var sky: UInt32
    var skyGlow: UInt32
    var sun: UInt32
    var near: UInt32
    var middle: UInt32
    var far: UInt32
    var ground: UInt32

    static let day = HorizonInk(sky: 0xF7F6F2, skyGlow: 0xFCE3D0, sun: 0xF79D65, near: 0x116558, middle: 0x7864AD, far: 0xE88F5C, ground: 0xF7F6F2)
    static let night = HorizonInk(sky: 0x0D141B, skyGlow: 0x3A2B33, sun: 0xF7A873, near: 0x7ED9BE, middle: 0x9B88CF, far: 0xF7A873, ground: 0x0D141B)

    /// Teal in front, violet in the middle distance, apricot where the light is.
    func line(_ index: Int, of count: Int) -> UIColor {
        let t = count <= 1 ? 0 : Double(index) / Double(count - 1)
        return t < 0.5 ? .mix(near, middle, t * 2) : .mix(middle, far, (t - 0.5) * 2)
    }
}

extension UIColor {
    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UIColor {
        func channel(_ shift: UInt32) -> CGFloat {
            let x = Double(a >> shift & 0xFF), y = Double(b >> shift & 0xFF)
            return CGFloat((x + (y - x) * min(1, max(0, t))) / 255)
        }
        return UIColor(red: channel(16), green: channel(8), blue: channel(0), alpha: 1)
    }
}

enum HorizonPainter {
    /// Draws the whole scene. `drawnFraction` traces the newest line from left to right.
    static func paint(_ geometry: HorizonGeometry, ink: HorizonInk, in context: CGContext, drawnFraction: CGFloat = 1, paintsSky: Bool = false, paintsSun: Bool = true) {
        let size = geometry.size
        let space = CGColorSpaceCreateDeviceRGB()
        context.saveGState()
        context.clip(to: CGRect(origin: .zero, size: size))
        if paintsSky {
            context.setFillColor(UIColor(hex: ink.sky).cgColor)
            context.fill(CGRect(origin: .zero, size: size))
        }
        if paintsSun { sun(geometry, ink: ink, in: context, space: space) }

        let count = max(1, geometry.shownLines)
        // Back to front, so nearer ground covers what is behind it.
        for index in stride(from: count - 1, through: 0, by: -1) {
            let color = ink.line(index, of: geometry.spacedLines)
            context.addPath(geometry.ground(index))
            context.setFillColor(UIColor(hex: ink.ground).cgColor)
            context.fillPath()
            context.addPath(geometry.ground(index))
            context.setFillColor(color.withAlphaComponent(geometry.lines == 0 ? 0.03 : 0.10).cgColor)
            context.fillPath()
            context.saveGState()
            if index == count - 1 && drawnFraction < 1 {
                context.clip(to: CGRect(x: 0, y: 0, width: size.width * drawnFraction, height: size.height))
            }
            context.addPath(geometry.line(index))
            context.setStrokeColor(color.withAlphaComponent(geometry.lines == 0 ? 0.55 : 1).cgColor)
            context.setLineWidth(max(1.5, size.width * 0.0072))
            context.setLineCap(.round)
            if geometry.lines == 0 { context.setLineDash(phase: 0, lengths: [2, 7]) }
            context.strokePath()
            context.restoreGState()
        }
        // The nearest ground dissolves into the page instead of ending in a straight edge.
        let fade = [UIColor(hex: ink.ground).withAlphaComponent(0).cgColor, UIColor(hex: ink.ground).cgColor]
        if let gradient = CGGradient(colorsSpace: space, colors: fade as CFArray, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height * 0.88), end: CGPoint(x: 0, y: size.height), options: [])
        }
        context.restoreGState()
    }

    private static func sun(_ geometry: HorizonGeometry, ink: HorizonInk, in context: CGContext, space: CGColorSpace) {
        let center = geometry.sunCenter, radius = geometry.sunRadius
        let glow = [UIColor(hex: ink.sun).withAlphaComponent(0.42).cgColor, UIColor(hex: ink.skyGlow).withAlphaComponent(0.55).cgColor, UIColor(hex: ink.sky).withAlphaComponent(0).cgColor]
        if let gradient = CGGradient(colorsSpace: space, colors: glow as CFArray, locations: [0, 0.4, 1]) {
            context.drawRadialGradient(gradient, startCenter: center, startRadius: radius * 0.6, endCenter: center, endRadius: radius * 3.6, options: [])
        }
        context.setFillColor(UIColor(hex: ink.sun).cgColor)
        context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }
}

/// The week's horizon. When a moment is added, only its line animates.
struct HorizonView: View {
    var moments: Int
    var progress: Double
    var seed: UInt64 = 7
    var skyTop: Double = 0.2

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn: CGFloat = 1

    var body: some View {
        HorizonCanvas(moments: moments, progress: progress, seed: seed, skyTop: skyTop, ink: scheme == .dark ? .night : .day, drawn: drawn)
            .onChange(of: moments) { old, new in
                guard new > old, !reduceMotion else { drawn = 1; return }
                drawn = 0
                withAnimation(Motion.draw) { drawn = 1 }
            }
            // The glow melts into the page instead of stopping at the frame.
            .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: skyTop > 0.3 ? 0.02 : 0.3)], startPoint: .top, endPoint: .bottom) }
            .accessibilityHidden(true)
    }
}

private struct HorizonCanvas: View, @preconcurrency Animatable {
    var moments: Int
    var progress: Double
    var seed: UInt64
    var skyTop: Double
    var ink: HorizonInk
    var drawn: CGFloat
    var animatableData: AnimatablePair<CGFloat, Double> {
        get { .init(drawn, progress) }
        set { drawn = newValue.first; progress = newValue.second }
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            context.withCGContext { cg in
                HorizonPainter.paint(HorizonGeometry(size: size, lines: moments, progress: progress, seed: seed, skyTop: skyTop), ink: ink, in: cg, drawnFraction: drawn)
            }
        }
    }
}

/// A session drawn as one line crossing the whole screen. The dot marks where you are.
struct SessionHorizon: View, @preconcurrency Animatable {
    var fraction: Double
    var seed: UInt64
    /// Distance from the bottom of the screen to the line, leaving room for the time and buttons.
    var lift: CGFloat
    @Environment(\.colorScheme) private var scheme
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 0 else { return }
            let ink: HorizonInk = scheme == .dark ? .night : .day
            let band = CGSize(width: size.width, height: 260)
            let geometry = HorizonGeometry(size: band, lines: 1, progress: fraction, seed: seed)
            let top = size.height - lift - geometry.baseline(0)
            let path = Path(geometry.line(0)).offsetBy(dx: 0, dy: top)
            let sun = CGPoint(x: geometry.sunCenter.x, y: geometry.sunCenter.y + top + 50)
            context.withCGContext { cg in
                let radius = geometry.sunRadius
                let glow = [UIColor(hex: ink.sun).withAlphaComponent(0.36).cgColor, UIColor(hex: ink.skyGlow).withAlphaComponent(0.4).cgColor, UIColor(hex: ink.sky).withAlphaComponent(0).cgColor]
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glow as CFArray, locations: [0, 0.4, 1]) {
                    cg.drawRadialGradient(gradient, startCenter: sun, startRadius: radius * 0.7, endCenter: sun, endRadius: radius * 3.6, options: [])
                }
                cg.setFillColor(UIColor(hex: ink.sun).cgColor)
                cg.fillEllipse(in: CGRect(x: sun.x - radius, y: sun.y - radius, width: radius * 2, height: radius * 2))
            }
            var ground = path
            ground.addLine(to: CGPoint(x: size.width * 1.05, y: size.height + 4))
            ground.addLine(to: CGPoint(x: -size.width * 0.05, y: size.height + 4))
            ground.closeSubpath()
            context.fill(ground, with: .color(Palette.canvas))
            context.stroke(path, with: .color(Palette.hairline), style: .init(lineWidth: 3, lineCap: .round))
            let done = path.trimmedPath(from: 0, to: min(1, max(0.02, fraction)))
            context.stroke(done, with: .color(Palette.action), style: .init(lineWidth: 4, lineCap: .round))
            if let end = done.currentPoint {
                context.fill(Path(ellipseIn: CGRect(x: end.x - 8, y: end.y - 8, width: 16, height: 16)), with: .color(Palette.action))
            }
        }
        .accessibilityHidden(true)
    }
}
