import SwiftUI

/// Color tokens. Each resolves for light, dark and increased contrast.
///
/// Dark is the home of this design: Deep Space, Midnight, Moonlight and Stardust. Light keeps the
/// same blue cast. Color is kept for meaning, so buttons and selection are ink, not a hue.
enum Palette {
    static let canvas = dynamic(light: 0xF2F5FF, dark: 0x070B14)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x101827)
    /// A step above `surface`, for controls that sit on it.
    static let control = dynamic(light: 0xE3E8F5, dark: 0x1D2840)
    static let ink = dynamic(light: 0x101827, dark: 0xF2F5FF)
    static let secondary = dynamic(light: 0x4C5975, dark: 0x9CAAC2, lightHigh: 0x323D55, darkHigh: 0xCBD5E6)
    static let hairline = dynamic(light: 0xD3DAEA, dark: 0x25314A, lightHigh: 0x76839C, darkHigh: 0x8493AE)

    /// The main button: moonlight at night, ink by day.
    static let primary = dynamic(light: 0x101827, dark: 0xF2F5FF)
    static let onPrimary = dynamic(light: 0xFFFFFF, dark: 0x070B14)

    /// Links, selection marks and anything planned.
    static let action = dynamic(light: 0x0A6A5E, dark: 0x83E8D6, lightHigh: 0x064A41, darkHigh: 0xB2F4E8)
    static let onAction = dynamic(light: 0xFFFFFF, dark: 0x070B14)

    /// Deleting and erasing. Always with words that say what goes.
    static let danger = dynamic(light: 0xB3261E, dark: 0xFF9A8F, lightHigh: 0x8C1D18, darkHigh: 0xFFC2BB)

    /// Plans are aurora, drift past a plan is solar, and school is lavender, everywhere they appear.
    static let aurora = dynamic(light: 0x0B7F70, dark: 0x83E8D6)
    static let solar = dynamic(light: 0xB85714, dark: 0xFFAB78)
    static let lavender = dynamic(light: 0x6B57C8, dark: 0xAA98FF)
    static let gold = dynamic(light: 0x8F6A00, dark: 0xF2CE6B)

    /// The strip that says sample data is showing.
    static let dawn = dynamic(light: 0xE4E0FA, dark: 0x1D1A35)
    /// The two sides of an experiment. White letters read on both.
    static let violet = dynamic(light: 0x6B57C8, dark: 0x7F6AE0)
    static let teal = dynamic(light: 0x0B7F70, dark: 0x1F9683)

    static func area(_ area: Area) -> Color { category(area.category) }

    /// Checked for color-blind separation in this order, in both appearances (see DESIGN.md).
    /// Every use is paired with a shape, a symbol or a name.
    static func category(_ category: StarCategory) -> Color {
        switch category {
        case .learning: dynamic(light: 0x1C7FD0, dark: 0x3E9BEA)
        case .creativity: dynamic(light: 0xC45F16, dark: 0xDE7A33)
        case .growth: dynamic(light: 0x0C8A66, dark: 0x27AB80)
        case .rest: dynamic(light: 0x7440C4, dark: 0x9268DE)
        case .relationships: dynamic(light: 0xC93F80, dark: 0xE2689F)
        case .milestone: gold
        }
    }

    static func dynamic(light: UInt32, dark: UInt32, lightHigh: UInt32? = nil, darkHigh: UInt32? = nil) -> Color {
        Color(uiColor: UIColor { traits in
            let high = traits.accessibilityContrast == .high
            let hex = traits.userInterfaceStyle == .dark ? (high ? darkHigh ?? dark : dark) : (high ? lightHigh ?? light : light)
            return UIColor(hex: hex)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

enum Metrics {
    static let margin: CGFloat = 20
    static let unit: CGFloat = 8
    static let corner: CGFloat = 26
    static let smallCorner: CGFloat = 18
    static let target: CGFloat = 44
}

/// One set of timings for the whole app.
enum Motion {
    /// A finger going down.
    static let press = Animation.easeOut(duration: 0.12)
    /// Choosing between things.
    static let quick = Animation.snappy(duration: 0.22, extraBounce: 0)
    /// A card opening, or a new suggestion arriving.
    static let settle = Animation.spring(duration: 0.35, bounce: 0.14)
    /// One place becoming another.
    static let screen = Animation.spring(duration: 0.4, bounce: 0)
    /// The light changing.
    static let environment = Animation.easeInOut(duration: 1.2)
    /// Finishing something.
    static let achievement = Animation.spring(duration: 1.5, bounce: 0.18)
}

/// Haptics used with intent. Nothing plays while scrolling.
enum Touch {
    static let choose = SensoryFeedback.selection
    static let begin = SensoryFeedback.impact(weight: .medium, intensity: 0.8)
    static let complete = SensoryFeedback.success
    static let keep = SensoryFeedback.impact(flexibility: .soft, intensity: 0.7)
    static let snap = SensoryFeedback.impact(weight: .light, intensity: 0.45)
}

extension Font {
    /// Fixed-width digits for times.
    static func time(_ style: Font.TextStyle, weight: Font.Weight = .medium) -> Font {
        .system(style, weight: weight).monospacedDigit()
    }
    /// Large, light numerals. The one place type is allowed to be big.
    static func numeral(_ size: CGFloat) -> Font { .system(size: size, weight: .light).monospacedDigit() }
}
