import Foundation
import simd

/// The six skies. Everything between them is blended, so there is never a jump.
enum SkyPhase: String, CaseIterable, Sendable, Identifiable {
    case dawn, morning, afternoon, golden, twilight, midnight
    var id: String { rawValue }
    /// The minute of the day when this sky is at its purest.
    var minute: Int {
        switch self {
        case .dawn: 6 * 60
        case .morning: 9 * 60
        case .afternoon: 13 * 60 + 30
        case .golden: 18 * 60
        case .twilight: 19 * 60 + 40
        case .midnight: 23 * 60 + 15
        }
    }
}

/// Everything the renderer needs to know about the light. Colors are linear, not sRGB.
struct SkyConfiguration: Equatable, Sendable {
    var zenith: SIMD3<Float>
    var middle: SIMD3<Float>
    var horizon: SIMD3<Float>
    /// Sun or moon: color, then brightness.
    var light: SIMD3<Float>
    var lightStrength: Float
    /// Where it sits in the picture. x from the left, y up from the waterline, in screen heights.
    var lightPosition: SIMD2<Float>
    var lightSize: Float
    /// Which way the slopes are lit from: across, up, and toward the viewer.
    var lightDirection: SIMD3<Float>
    var haze: SIMD3<Float>
    var hazeDensity: Float
    /// Mist lying on the water.
    var mist: Float
    var cloudLit: SIMD3<Float>
    var cloudShade: SIMD3<Float>
    var cloudCover: Float
    var stars: Float
    var aurora: Float
    var shafts: Float
    var isMoon: Float
    var exposure: Float

    /// From 0 on a clear night to 1 in full daylight. Pages with words on the sky darken it by this much.
    var glare: Double { min(1, Double(simd_dot(middle, [0.2126, 0.7152, 0.0722]) * exposure) / 0.15) }

    static func mix(_ a: SkyConfiguration, _ b: SkyConfiguration, _ t: Float) -> SkyConfiguration {
        func m(_ x: Float, _ y: Float) -> Float { x + (y - x) * t }
        return SkyConfiguration(
            zenith: simd_mix(a.zenith, b.zenith, .init(repeating: t)), middle: simd_mix(a.middle, b.middle, .init(repeating: t)), horizon: simd_mix(a.horizon, b.horizon, .init(repeating: t)),
            light: simd_mix(a.light, b.light, .init(repeating: t)), lightStrength: m(a.lightStrength, b.lightStrength), lightPosition: simd_mix(a.lightPosition, b.lightPosition, .init(repeating: t)),
            lightSize: m(a.lightSize, b.lightSize), lightDirection: simd_mix(a.lightDirection, b.lightDirection, .init(repeating: t)), haze: simd_mix(a.haze, b.haze, .init(repeating: t)),
            hazeDensity: m(a.hazeDensity, b.hazeDensity), mist: m(a.mist, b.mist), cloudLit: simd_mix(a.cloudLit, b.cloudLit, .init(repeating: t)), cloudShade: simd_mix(a.cloudShade, b.cloudShade, .init(repeating: t)),
            cloudCover: m(a.cloudCover, b.cloudCover), stars: m(a.stars, b.stars), aurora: m(a.aurora, b.aurora), shafts: m(a.shafts, b.shafts), isMoon: m(a.isMoon, b.isMoon), exposure: m(a.exposure, b.exposure))
    }

    private static func rgb(_ hex: UInt32) -> SIMD3<Float> {
        func linear(_ v: UInt32) -> Float { let c = Float(v & 0xFF) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return SIMD3(linear(hex >> 16), linear(hex >> 8), linear(hex))
    }

    static func pure(_ phase: SkyPhase) -> SkyConfiguration {
        switch phase {
        case .dawn: SkyConfiguration(
            zenith: rgb(0x1B2A55), middle: rgb(0x6D6AA6), horizon: rgb(0xFFB795), light: rgb(0xFFB98C), lightStrength: 1.7, lightPosition: [0.52, 0.085], lightSize: 0.017,
            lightDirection: [0.30, 0.20, 0.55], haze: rgb(0xB68CA8), hazeDensity: 0.070, mist: 0.80, cloudLit: rgb(0xFFC0A6), cloudShade: rgb(0x5B5585), cloudCover: 0.42, stars: 0.10, aurora: 0, shafts: 0.55, isMoon: 0, exposure: 0.80)
        case .morning: SkyConfiguration(
            zenith: rgb(0x174A80), middle: rgb(0x4F93C2), horizon: rgb(0xCFE0DE), light: rgb(0xFFEBCB), lightStrength: 1.9, lightPosition: [0.90, 0.30], lightSize: 0.015,
            lightDirection: [0.78, 0.50, -0.25], haze: rgb(0x9DBFD2), hazeDensity: 0.045, mist: 0.22, cloudLit: rgb(0xFFF8EC), cloudShade: rgb(0x7F9DB8), cloudCover: 0.36, stars: 0, aurora: 0, shafts: 0.10, isMoon: 0, exposure: 0.72)
        case .afternoon: SkyConfiguration(
            zenith: rgb(0x123F78), middle: rgb(0x3C82B8), horizon: rgb(0xBAD6DE), light: rgb(0xFFF6E2), lightStrength: 2.1, lightPosition: [0.24, 0.66], lightSize: 0.015,
            lightDirection: [-0.55, 0.74, -0.42], haze: rgb(0x8FB5CE), hazeDensity: 0.038, mist: 0.06, cloudLit: rgb(0xFFFFFF), cloudShade: rgb(0x86A1BA), cloudCover: 0.42, stars: 0, aurora: 0, shafts: 0.05, isMoon: 0, exposure: 0.70)
        case .golden: SkyConfiguration(
            zenith: rgb(0x26365F), middle: rgb(0xA9707C), horizon: rgb(0xFFB062), light: rgb(0xFF9C4E), lightStrength: 2.2, lightPosition: [0.47, 0.105], lightSize: 0.019,
            lightDirection: [-0.40, 0.24, 0.42], haze: rgb(0xC98A72), hazeDensity: 0.062, mist: 0.25, cloudLit: rgb(0xFFAE74), cloudShade: rgb(0x63496F), cloudCover: 0.45, stars: 0, aurora: 0, shafts: 0.70, isMoon: 0, exposure: 0.76)
        case .twilight: SkyConfiguration(
            zenith: rgb(0x0B1230), middle: rgb(0x35376E), horizon: rgb(0xC27F8C), light: rgb(0xE8988F), lightStrength: 0.60, lightPosition: [0.46, 0.010], lightSize: 0.015,
            lightDirection: [-0.35, 0.24, 0.4], haze: rgb(0x544A78), hazeDensity: 0.068, mist: 0.42, cloudLit: rgb(0xB8788A), cloudShade: rgb(0x27284F), cloudCover: 0.38, stars: 0.60, aurora: 0.05, shafts: 0, isMoon: 0, exposure: 0.82)
        case .midnight: SkyConfiguration(
            zenith: rgb(0x04070F), middle: rgb(0x0A1429), horizon: rgb(0x213853), light: rgb(0xCFDDF5), lightStrength: 0.55, lightPosition: [0.74, 0.42], lightSize: 0.021,
            lightDirection: [0.55, 0.60, 0.22], haze: rgb(0x18293F), hazeDensity: 0.060, mist: 0.48, cloudLit: rgb(0x3A4C68), cloudShade: rgb(0x0B1322), cloudCover: 0.28, stars: 1, aurora: 0.50, shafts: 0, isMoon: 1, exposure: 0.95)
        }
    }

    /// The sky for a moment of the day, by the phone's own clock.
    static func at(minute: Double) -> SkyConfiguration {
        let phases = SkyPhase.allCases
        let time = minute.truncatingRemainder(dividingBy: 1440)
        for (index, phase) in phases.enumerated() {
            let next = phases[(index + 1) % phases.count]
            let start = Double(phase.minute), end = Double(next.minute) + (next.minute <= phase.minute ? 1440 : 0)
            let now = time < start && index == phases.count - 1 ? time + 1440 : time
            guard now >= start, now < end else { continue }
            let t = (now - start) / (end - start)
            // The middle of each blend is quick, so every sky has time to be itself.
            let eased = t * t * t * (t * (t * 6 - 15) + 10)
            return mix(pure(phase), pure(next), Float(eased))
        }
        return pure(.midnight)
    }

    static func phase(minute: Int) -> SkyPhase {
        func distance(_ phase: SkyPhase) -> Int { let gap = abs(phase.minute - minute) % 1440; return min(gap, 1440 - gap) }
        return SkyPhase.allCases.min { distance($0) < distance($1) } ?? .midnight
    }
}

/// Laid out as four-float rows so Swift and Metal agree byte for byte.
struct SkyUniforms {
    var frame = SIMD4<Float>(1, 1, 0, 0)        // width, height, seconds, seed
    var camera = SIMD4<Float>(0, 0, 0.40, 1)    // tilt x, tilt y, waterline (from the bottom), detail
    var zenith = SIMD4<Float>()                 // rgb, exposure
    var middle = SIMD4<Float>()                 // rgb, stars
    var horizon = SIMD4<Float>()                // rgb, aurora
    var light = SIMD4<Float>()                  // rgb × strength, size
    var place = SIMD4<Float>()                  // position x y, shafts, moon
    var direction = SIMD4<Float>()              // xyz, mist
    var haze = SIMD4<Float>()                   // rgb, density
    var cloudLit = SIMD4<Float>()               // rgb, cover
    var cloudShade = SIMD4<Float>()             // rgb, grain
    var ring = SIMD4<Float>()                   // center x y, radius, progress
    var ringLook = SIMD4<Float>()               // strength, sparks, burst, unused

    init(_ c: SkyConfiguration) {
        zenith = .init(c.zenith, c.exposure); middle = .init(c.middle, c.stars); horizon = .init(c.horizon, c.aurora)
        light = .init(c.light * c.lightStrength, c.lightSize); place = .init(c.lightPosition.x, c.lightPosition.y, c.shafts, c.isMoon)
        direction = .init(simd_normalize(c.lightDirection), c.mist); haze = .init(c.haze, c.hazeDensity)
        cloudLit = .init(c.cloudLit, c.cloudCover); cloudShade = .init(c.cloudShade, 1)
    }
}
