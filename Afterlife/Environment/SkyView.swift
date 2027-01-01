import MetalKit
import SwiftUI

/// The live landscape. Follows the phone's clock, and rests whenever nobody can see it.
struct SkyView: View {
    var waterline: Float = 0.52
    var ring: SkyRing?
    /// False while something covers it.
    var isVisible = true
    /// Shows one of the six skies instead of the current one. Only the developer preview uses it.
    var phase: SkyPhase?
    /// Shows another time of day. Only the developer preview uses it.
    var minute: Double?

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOnScreen = false
    @State private var renderer: SkyRenderer?
    @State private var isUnavailable = false

    var body: some View {
        // The light moves slowly, so once a minute is enough to ask where it should be.
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let configuration = minute.map { SkyConfiguration.at(minute: $0) } ?? phase.map(SkyConfiguration.pure) ?? .at(minute: model.skyMinute)
            ZStack {
                SkyGradient(configuration: configuration, waterline: waterline)
                if let renderer {
                    let live = isVisible && isOnScreen && scenePhase == .active
                    SkyCanvas(renderer: renderer, configuration: configuration, waterline: waterline, ring: ring, isLive: live,
                              quality: SkyQualityManager.shared.quality(reduceMotion: reduceMotion, isActive: ring != nil))
                        .transition(.opacity)
                }
            }
        }
        .task {
            let loaded = await SkyRenderer.load()
            withAnimation(.easeOut(duration: 0.5)) { renderer = loaded; isUnavailable = loaded == nil }
        }
        .onAppear { isOnScreen = true }.onDisappear { isOnScreen = false }
        .accessibilityHidden(true)
    }
}

extension AppModel {
    /// Minutes since midnight on this phone. Never uses a location.
    var skyMinute: Double {
        let parts = Calendar(identifier: .gregorian).dateComponents(in: clock.timeZone(), from: clock.now)
        return Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) + Double(parts.second ?? 0) / 60
    }
}

/// The same colors without the picture: shown for the first moment, and wherever Metal isn't available.
struct SkyGradient: View {
    var configuration: SkyConfiguration
    var waterline: Float = 0.52

    var body: some View {
        let line = 1 - Double(waterline)
        LinearGradient(stops: [
            .init(color: color(configuration.zenith), location: 0), .init(color: color(configuration.middle), location: line * 0.62),
            .init(color: color(configuration.horizon), location: line), .init(color: color(configuration.middle, 0.45), location: line + 0.02),
            .init(color: color(configuration.zenith, 0.6), location: 1)
        ], startPoint: .top, endPoint: .bottom)
    }

    private func color(_ rgb: SIMD3<Float>, _ dim: Float = 1) -> Color {
        let c = rgb * dim * configuration.exposure
        return Color(.sRGBLinear, red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }
}

private struct SkyCanvas: UIViewRepresentable {
    var renderer: SkyRenderer
    var configuration: SkyConfiguration
    var waterline: Float
    var ring: SkyRing?
    var isLive: Bool
    var quality: SkyQuality

    func makeCoordinator() -> Coordinator { Coordinator(renderer: renderer, configuration: configuration) }

    func makeUIView(context: Context) -> SkyMetalView {
        let view = SkyMetalView(frame: .zero, device: renderer.device)
        view.colorPixelFormat = SkyRenderer.format
        view.autoResizeDrawable = false
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.isOpaque = true
        view.isUserInteractionEnabled = false
        view.layer.contentsGravity = .resize
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: SkyMetalView, context: Context) {
        let coordinator = context.coordinator
        coordinator.target = configuration
        coordinator.waterline = waterline
        coordinator.ring = ring
        coordinator.quality = quality
        view.pixelScale = quality.scale
        view.preferredFramesPerSecond = quality.framesPerSecond
        coordinator.setLive(isLive && !quality.isStill, on: view)
        // A still picture settles at once instead of drifting there.
        if quality.isStill { coordinator.shown = configuration }
        if isLive { view.setNeedsDisplay() }
    }

    static func dismantleUIView(_ view: SkyMetalView, coordinator: Coordinator) { coordinator.setLive(false, on: view) }

    @MainActor final class Coordinator: NSObject, MTKViewDelegate {
        let renderer: SkyRenderer
        var target: SkyConfiguration
        var shown: SkyConfiguration
        var waterline: Float = 0.52
        var ring: SkyRing?
        var quality = SkyQuality(scale: 0.5, framesPerSecond: 24, detail: 2, isStill: false)
        private var isLive = false
        private var seconds: Double = 20
        private var last: CFTimeInterval?

        init(renderer: SkyRenderer, configuration: SkyConfiguration) {
            self.renderer = renderer
            target = configuration
            shown = configuration
        }

        func setLive(_ live: Bool, on view: MTKView) {
            guard live != isLive else { return }
            isLive = live
            view.enableSetNeedsDisplay = !live
            view.isPaused = !live
            last = nil
            if live { SkyMotion.shared.start() } else { SkyMotion.shared.stop() }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard view.drawableSize.width > 8, view.drawableSize.height > 8, let drawable = view.currentDrawable, let buffer = renderer.queue.makeCommandBuffer() else { return }
            let now = CACurrentMediaTime(), step = min(0.1, now - (last ?? now))
            last = now
            if isLive { seconds += step }
            if shown != target {
                // About 1.2 seconds from one light to another, whenever the change happens.
                let share = isLive ? Float(1 - exp(-step * 3.6)) : 1
                shown = .mix(shown, target, share)
                if abs(shown.exposure - target.exposure) < 0.0005, simd_distance(shown.zenith, target.zenith) < 0.0005 { shown = target }
            }
            let shot = SkyShot(configuration: shown, waterline: waterline, tilt: isLive ? SkyMotion.shared.tilt() : .zero, seconds: seconds, detail: quality.detail, ring: ring)
            renderer.encode(shot, into: drawable.texture, buffer: buffer)
            buffer.present(drawable)
            let rate = quality.framesPerSecond, measures = isLive
            buffer.addCompletedHandler { done in
                let spent = done.gpuEndTime - done.gpuStartTime
                guard measures, spent > 0 else { return }
                Task { @MainActor in SkyQualityManager.shared.note(spent, framesPerSecond: rate) }
            }
            buffer.commit()
        }
    }
}

/// Draws fewer pixels than the screen has. The scene is soft, so the difference doesn't show.
final class SkyMetalView: MTKView {
    var pixelScale = 0.5 { didSet { if oldValue != pixelScale { setNeedsLayout() } } }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = (window?.screen.scale ?? 3) * pixelScale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if size.width > 0, size != drawableSize { drawableSize = size; setNeedsDisplay() }
    }
}

/// A still of the landscape for cards and covers, drawn once and kept.
struct SkyStill: View {
    var phase: SkyPhase
    var waterline: Float = 0.42
    @State private var image: CGImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { frame in
            ZStack {
                SkyGradient(configuration: .pure(phase), waterline: waterline)
                if let image { Image(decorative: image, scale: 1).resizable().scaledToFill().frame(width: frame.size.width, height: frame.size.height).transition(.opacity) }
            }
            .clipped()
            .task(id: "\(phase.rawValue)\(Int(frame.size.width))x\(Int(frame.size.height))") {
                guard frame.size.width > 8, frame.size.height > 8 else { return }
                let width = Int(frame.size.width * scale * 0.7), height = Int(frame.size.height * scale * 0.7)
                let drawn = await SkyStills.shared.image(phase: phase, width: width, height: height, waterline: waterline)
                withAnimation(.easeOut(duration: 0.3)) { image = drawn }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Keeps the last few stills, so scrolling never draws the same one twice.
actor SkyStills {
    static let shared = SkyStills()
    private var kept: [(key: String, image: CGImage)] = []

    func image(phase: SkyPhase, width: Int, height: Int, waterline: Float, seconds: Double = 20) async -> CGImage? {
        let key = "\(phase.rawValue)-\(width)-\(height)-\(waterline)-\(seconds)"
        if let found = kept.first(where: { $0.key == key }) { return found.image }
        guard let renderer = await SkyRenderer.load(), let image = renderer.still(SkyShot(configuration: .pure(phase), waterline: waterline, seconds: seconds), width: width, height: height) else { return nil }
        kept.append((key, image))
        if kept.count > 12 { kept.removeFirst() }
        return image
    }
}
