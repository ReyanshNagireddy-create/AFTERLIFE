import SwiftUI

/// How much time there is, chosen along the path the light takes over the valley.
struct TimeArc: View {
    @Binding var minutes: Int
    var chooseCustom: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the light is while a finger moves it, from 0 to 1.
    @State private var held: Double?

    static let presets = [5, 10, 15, 20, 30, 45, 60]

    var body: some View {
        if typeSize.isAccessibilitySize { chips } else { arc }
    }

    // MARK: Arc

    private var arc: some View {
        GeometryReader { frame in
            let radius = min(frame.size.width / 2 - 46, 156), center = CGPoint(x: frame.size.width / 2, y: 34 + radius)
            let fraction = held ?? Self.fraction(of: minutes)
            ZStack {
                ArcTrack(fraction: fraction, radius: radius, center: center)
                    .animation(reduceMotion || held != nil ? nil : Motion.settle, value: fraction)
                    .allowsHitTesting(false)
                ForEach(Array(Self.presets.enumerated()), id: \.element) { index, value in
                    let isChosen = minutes == value, spot = Self.point(Double(index) / Double(Self.presets.count - 1), radius: radius + 27, center: center)
                    Button { choose(value) } label: {
                        Text(value, format: .number).font(.time(.subheadline, weight: isChosen ? .bold : .medium))
                            .foregroundStyle(isChosen ? Palette.ink : Palette.ink.opacity(0.9)).frame(width: 44, height: 44).contentShape(.circle)
                    }
                    .buttonStyle(.plain).position(spot)
                    .accessibilityLabel(Phrase.minutes(value)).accessibilityAddTraits(isChosen ? .isSelected : []).accessibilityIdentifier("minutes.\(value)")
                }
                VStack(spacing: 0) {
                    Text(minutes, format: .number).font(.numeral(78)).contentTransition(reduceMotion ? .identity : .numericText(value: Double(minutes))).frame(height: 82)
                    Text(minutes == 1 ? "minute" : "minutes").font(.body)
                    Button(action: chooseCustom) {
                        HStack(spacing: 5) { Image(systemName: "slider.horizontal.3").imageScale(.small); Text(Self.presets.contains(minutes) ? "Custom" : "Change") }
                            .font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(minHeight: 44).contentShape(.capsule)
                    }
                    .buttonStyle(.plain).accessibilityLabel(Self.presets.contains(minutes) ? Text("Custom time") : Text("Custom, \(Phrase.minutes(minutes))")).accessibilityIdentifier("minutes.custom")
                }
                .animation(reduceMotion ? nil : Motion.quick, value: minutes)
                .position(x: center.x, y: center.y - radius * 0.36)
                // The light itself can be picked up and moved.
                Circle().fill(.clear).frame(width: 64, height: 64).contentShape(.circle)
                    .position(Self.point(fraction, radius: radius, center: center))
                    .highPriorityGesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("arc")).onChanged { drag in
                        held = Self.fraction(at: drag.location, center: center)
                        let nearest = Self.presets[Int(((held ?? 0) * Double(Self.presets.count - 1)).rounded())]
                        if nearest != minutes { minutes = nearest }
                    }.onEnded { _ in withAnimation(reduceMotion ? nil : Motion.settle) { held = nil } })
                    .accessibilityHidden(true)
            }
            .coordinateSpace(.named("arc"))
        }
        .frame(height: 210)
        .sensoryFeedback(Touch.choose, trigger: minutes)
        .accessibilityElement(children: .contain)
    }

    private func choose(_ value: Int) { withAnimation(reduceMotion ? nil : Motion.settle) { minutes = value } }

    /// Preset lengths are evenly spaced. Anything between two of them sits between them.
    static func fraction(of minutes: Int) -> Double {
        let last = Double(presets.count - 1)
        if minutes <= presets[0] { return 0 }
        for index in 1..<presets.count where minutes <= presets[index] {
            let low = Double(presets[index - 1]), high = Double(presets[index])
            return (Double(index - 1) + (Double(minutes) - low) / (high - low)) / last
        }
        return 1
    }

    static func point(_ fraction: Double, radius: CGFloat, center: CGPoint) -> CGPoint {
        let angle = Double.pi * (1 - fraction)
        return CGPoint(x: center.x + cos(angle) * radius, y: center.y - sin(angle) * radius)
    }

    static func fraction(at point: CGPoint, center: CGPoint) -> Double {
        let angle = atan2(Double(center.y - point.y), Double(point.x - center.x))
        if angle < 0 { return point.x < center.x ? 0 : 1 }
        return 1 - angle / .pi
    }

    // MARK: Large text

    private var chips: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Phrase.minutes(minutes)).font(.title.weight(.semibold))
            FlowLayout(spacing: 8) {
                ForEach(Self.presets, id: \.self) { value in
                    ChoiceChip(title: value.formatted(), isSelected: minutes == value) { choose(value) }.accessibilityLabel(Phrase.minutes(value)).accessibilityIdentifier("minutes.\(value)")
                }
                ChoiceChip(title: String(localized: "Custom"), symbol: "slider.horizontal.3", isSelected: !Self.presets.contains(minutes), action: chooseCustom).accessibilityIdentifier("minutes.custom")
            }
        }
        .padding(.horizontal, Metrics.margin)
    }
}

/// The path, the part of it that's chosen, and the light at its end.
private struct ArcTrack: View, Animatable {
    var fraction: Double
    var radius: CGFloat
    var center: CGPoint
    nonisolated var animatableData: Double { get { fraction } set { fraction = newValue } }

    var body: some View {
        Canvas { context, _ in
            func arc(_ end: Double) -> Path { Path { $0.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * end), clockwise: false) } }
            context.stroke(arc(1), with: .color(.white.opacity(0.34)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            let lit = arc(max(0.004, fraction)), tint = GraphicsContext.Shading.linearGradient(Gradient(colors: [Color(uiColor: UIColor(hex: 0x83E8D6)), Color(uiColor: UIColor(hex: 0xF2F5FF))]), startPoint: CGPoint(x: center.x - radius, y: 0), endPoint: CGPoint(x: center.x + radius, y: 0))
            var glow = context
            glow.addFilter(.blur(radius: 7))
            glow.opacity = 0.7
            glow.stroke(lit, with: tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
            context.stroke(lit, with: tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            for index in TimeArc.presets.indices {
                let place = TimeArc.point(Double(index) / Double(TimeArc.presets.count - 1), radius: radius, center: center)
                context.fill(Path(ellipseIn: CGRect(x: place.x - 2, y: place.y - 2, width: 4, height: 4)), with: .color(.white.opacity(0.8)))
            }
            let head = TimeArc.point(fraction, radius: radius, center: center)
            context.fill(Path(ellipseIn: CGRect(x: head.x - 30, y: head.y - 30, width: 60, height: 60)), with: .radialGradient(Gradient(colors: [.white.opacity(0.75), .white.opacity(0.16), .clear]), center: head, startRadius: 0, endRadius: 30))
            context.fill(Path(ellipseIn: CGRect(x: head.x - 10, y: head.y - 10, width: 20, height: 20)), with: .color(.white))
        }
        .accessibilityHidden(true)
    }
}
