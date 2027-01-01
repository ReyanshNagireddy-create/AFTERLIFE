import SwiftUI
import Testing
import UIKit
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

/// WCAG contrast for every pairing the app draws words or symbols with, in all four appearances.
@Suite("Contrast") @MainActor struct ContrastTests {
    static let modes: [(String, UITraitCollection)] = [UIUserInterfaceStyle.light, .dark].flatMap { style in
        [UIAccessibilityContrast.normal, .high].map { contrast in
            ("\(style == .dark ? "dark" : "light")\(contrast == .high ? " high" : "")", UITraitCollection { $0.userInterfaceStyle = style; $0.accessibilityContrast = contrast })
        }
    }

    static func ratio(_ a: Color, _ b: Color, _ traits: UITraitCollection) -> Double {
        func light(_ color: Color) -> Double {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, alpha: CGFloat = 0
            UIColor(color).resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &alpha)
            func linear(_ v: CGFloat) -> Double { v <= 0.04045 ? Double(v) / 12.92 : pow((Double(v) + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        let (x, y) = (light(a), light(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test func wordsReachFourAndAHalfToOne() {
        let grounds: [(String, Color)] = [("canvas", Palette.canvas), ("surface", Palette.surface), ("control", Palette.control), ("dawn", Palette.dawn)]
        var lowest = (99.0, "")
        for (mode, traits) in Self.modes {
            for (ground, back) in grounds {
                for (name, front) in [("ink", Palette.ink), ("secondary", Palette.secondary), ("action", Palette.action), ("danger", Palette.danger)] {
                    let value = Self.ratio(front, back, traits)
                    if value < lowest.0 { lowest = (value, "\(name) on \(ground), \(mode)") }
                    #expect(value >= 4.5, "\(name) on \(ground), \(mode): \(value)")
                }
            }
            #expect(Self.ratio(Palette.onAction, Palette.action, traits) >= 4.5)
            #expect(Self.ratio(Palette.onPrimary, Palette.primary, traits) >= 4.5)
        }
        print("CONTRAST lowest text pairing \(lowest.0) \(lowest.1)")
    }

    @Test func symbolsAndBarsReachThreeToOne() {
        for (mode, traits) in Self.modes {
            for area in Area.allCases {
                for back in [Palette.canvas, Palette.surface] { #expect(Self.ratio(Palette.area(area), back, traits) >= 3, "\(area), \(mode)") }
            }
        }
    }

    /// Plans, drift, school and milestones are drawn as lines and marks, always next to words.
    @Test func meaningColorsReachThreeToOne() {
        for (mode, traits) in Self.modes {
            for (name, color) in [("aurora", Palette.aurora), ("solar", Palette.solar), ("lavender", Palette.lavender), ("gold", Palette.gold)] {
                for back in [Palette.canvas, Palette.surface] {
                    let value = Self.ratio(color, back, traits)
                    #expect(value >= 3, "\(name), \(mode): \(value)")
                }
            }
        }
    }

    @Test func trialLettersReadOnTheirTiles() {
        for (mode, traits) in Self.modes {
            for tile in [Palette.violet, Palette.teal] { #expect(Self.ratio(.white, tile, traits) >= 3, "Large bold letter, \(mode)") }
        }
    }
}
