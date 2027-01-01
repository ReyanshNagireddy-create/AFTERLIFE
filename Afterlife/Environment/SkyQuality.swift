import CoreMotion
import Foundation
import Observation
import simd

/// How much work the landscape may do right now.
struct SkyQuality: Equatable, Sendable {
    /// Pixels drawn per screen pixel, along one side.
    var scale: Double
    var framesPerSecond: Int
    var detail: Float
    /// One picture, redrawn only when something changes.
    var isStill: Bool

    /// The rules in one place, so they can be tested without a phone getting hot.
    static func choose(thermal: ProcessInfo.ThermalState, lowPower: Bool, reduceMotion: Bool, isActive: Bool, strain: Int) -> SkyQuality {
        var quality = SkyQuality(scale: 0.5, framesPerSecond: isActive ? 30 : 24, detail: 2, isStill: reduceMotion)
        if strain > 0 { quality.scale = strain > 1 ? 0.34 : 0.42; quality.detail = strain > 1 ? 0 : 1 }
        if lowPower || thermal == .fair { quality.framesPerSecond = min(quality.framesPerSecond, 15); quality.detail = min(quality.detail, 1) }
        if thermal == .serious || thermal == .critical { quality.isStill = true; quality.scale = min(quality.scale, 0.42); quality.detail = 0 }
        return quality
    }
}

/// Watches heat, Low Power Mode and how long each picture takes, and settles on a quality.
@MainActor @Observable final class SkyQualityManager {
    static let shared = SkyQualityManager()
    private(set) var thermal = ProcessInfo.processInfo.thermalState
    private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// 0 is comfortable. Goes up when pictures take too long, and never back down in one run, so it can't flicker.
    private(set) var strain = 0
    @ObservationIgnored private var recent: [Double] = []

    private init() {
        for name in [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    self.thermal = ProcessInfo.processInfo.thermalState
                    self.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                }
            }
        }
    }

    func quality(reduceMotion: Bool, isActive: Bool) -> SkyQuality {
        .choose(thermal: thermal, lowPower: lowPower, reduceMotion: reduceMotion, isActive: isActive, strain: strain)
    }

    /// Seconds the graphics chip spent on one picture.
    func note(_ seconds: Double, framesPerSecond: Int) {
        recent.append(seconds)
        guard recent.count >= 45 else { return }
        let middle = recent.sorted()[recent.count / 2]
        recent.removeAll(keepingCapacity: true)
        // Half of each frame is left for the interface.
        if middle > 0.5 / Double(framesPerSecond), strain < 2 { strain += 1 }
    }
}

/// A few pixels of drift when the phone tilts. Off for Reduce Motion, and stopped when nothing uses it.
@MainActor final class SkyMotion {
    static let shared = SkyMotion()
    private let manager = CMMotionManager()
    private var users = 0
    private var rest: SIMD2<Double>?
    private var shown = SIMD2<Double>(0, 0)

    func start() {
        users += 1
        guard users == 1, manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1 / 30
        manager.startDeviceMotionUpdates()
    }

    func stop() {
        users = max(0, users - 1)
        if users == 0 { manager.stopDeviceMotionUpdates(); rest = nil }
    }

    func tilt() -> SIMD2<Float> {
        guard let gravity = manager.deviceMotion?.gravity else { return .zero }
        let now = SIMD2(gravity.x, gravity.y)
        // However the phone is being held becomes level again after a few seconds.
        rest = rest.map { $0 + (now - $0) * 0.01 } ?? now
        let aim = simd_clamp((now - (rest ?? now)) * 0.03, .init(repeating: -0.009), .init(repeating: 0.009))
        shown += (aim - shown) * 0.12
        return SIMD2<Float>(shown)
    }
}
