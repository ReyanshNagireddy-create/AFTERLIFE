import SwiftUI

/// Color tokens. Each resolves for light, dark and increased contrast.
enum Palette {
    static let canvas = dynamic(light: 0xF7F6F2, dark: 0x0D141B)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x18232E)
    /// A step above `surface`, for controls that sit on it.
    static let control = dynamic(light: 0xEEEDE6, dark: 0x233240)
    static let ink = dynamic(light: 0x18232C, dark: 0xF5F6F0)
    static let secondary = dynamic(light: 0x52616B, dark: 0xAFBCC5, lightHigh: 0x35424B, darkHigh: 0xD5DEE4)
    /// Primary action and selection. Deep teal by day, mint by night.
    static let action = dynamic(light: 0x116558, dark: 0x7ED9BE, lightHigh: 0x0A463D, darkHigh: 0xA6EBD7)
    static let onAction = dynamic(light: 0xFFFFFF, dark: 0x0D141B)
    static let hairline = dynamic(light: 0xDCDAD0, dark: 0x2C3B49, lightHigh: 0x7B8790, darkHigh: 0x8495A3)

    /// Deleting and erasing. Always with words that say what goes.
    static let danger = dynamic(light: 0xB3261E, dark: 0xFF9A8F, lightHigh: 0x8C1D18, darkHigh: 0xFFC2BB)

    // Illustration only. Never used for text on light surfaces.
    static let apricot = dynamic(light: 0xF79D65, dark: 0xF7A873)
    /// A pale wash of the sun, for the sample strip. Ink and teal both read on it.
    static let dawn = dynamic(light: 0xFBE3D3, dark: 0x3A2C25)
    static let violet = dynamic(light: 0x7864AD, dark: 0x9B88CF)
    static let teal = dynamic(light: 0x116558, dark: 0x3E9C88)

    /// Chart and label tints per area, checked for color-blind separation and contrast in both
    /// modes (see DESIGN.md). Every use is paired with a symbol or a name. `custom` is a neutral.
    static func area(_ area: Area) -> Color {
        switch area {
        case .study: dynamic(light: 0x6650A4, dark: 0xA08DDB)
        case .create: dynamic(light: 0xC2622D, dark: 0xD9793F)
        case .move: dynamic(light: 0x00866F, dark: 0x1FAA84)
        case .build: dynamic(light: 0x2B66BE, dark: 0x4C86E6)
        case .friends: dynamic(light: 0xB8437A, dark: 0xD2679A)
        case .rest: dynamic(light: 0x77780F, dark: 0xA19C28)
        case .custom: dynamic(light: 0x64727C, dark: 0x8495A3)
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
    static let corner: CGFloat = 22
    static let smallCorner: CGFloat = 16
    static let target: CGFloat = 44
}

enum Motion {
    static let quick = Animation.easeOut(duration: 0.18)
    static let settle = Animation.spring(duration: 0.32, bounce: 0.12)
    /// The one longer gesture: a new line being drawn across the horizon.
    static let draw = Animation.easeInOut(duration: 0.9)
}

extension Font {
    /// Rounded, fixed-width digits for times.
    static func time(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .rounded, weight: weight).monospacedDigit()
    }
}
