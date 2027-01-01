// Draws the app icon and launch mark from vectors. Run from the project root:
//   swift tools/render_assets.swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func draw(_ width: Int, _ height: Int, opaque: Bool, _ body: (CGContext) -> Void) -> CGImage {
    let info = opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info.rawValue)!
    c.translateBy(x: 0, y: CGFloat(height)); c.scaleBy(x: 1, y: -1)
    body(c)
    return c.makeImage()!
}
func save(_ image: CGImage, _ path: String) {
    try! FileManager.default.createDirectory(at: URL(filePath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
    let d = CGImageDestinationCreateWithURL(URL(filePath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, image, nil); precondition(CGImageDestinationFinalize(d))
}
func gradient(_ stops: [(UInt32, CGFloat, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map { color($0.0, $0.1) } as CFArray, locations: stops.map(\.2))!
}

/// The mark: four round stars and the line between them, the way finished moments join up in the app.
let stars: [(x: CGFloat, y: CGFloat, r: CGFloat)] = [(268, 452, 30), (424, 286, 42), (604, 384, 34), (752, 196, 66)]

func constellation(_ c: CGContext, _ light: CGColor, glow: CGColor?, scale: CGFloat = 1, flipped shoreline: CGFloat? = nil) {
    func spot(_ index: Int) -> CGPoint { CGPoint(x: stars[index].x, y: shoreline.map { $0 + ($0 - stars[index].y) * 0.56 } ?? stars[index].y) }
    c.saveGState()
    if let glow { c.setShadow(offset: .zero, blur: 64, color: glow) }
    c.setStrokeColor(light.copy(alpha: light.alpha * 0.62)!); c.setLineWidth(9 * scale); c.setLineCap(.round); c.setLineJoin(.round)
    c.move(to: spot(0)); for index in 1..<stars.count { c.addLine(to: spot(index)) }
    c.strokePath()
    c.setFillColor(light)
    for (index, star) in stars.enumerated() {
        let r = star.r * scale, high = shoreline == nil ? r : r * 0.62
        c.fillEllipse(in: CGRect(x: spot(index).x - r, y: spot(index).y - high, width: r * 2, height: high * 2))
    }
    c.restoreGState()
}

let shore: CGFloat = 690
/// Peaks as points above the shore, so the reflection is the same shape turned over.
let far: [(CGFloat, CGFloat)] = [(0, 190), (70, 262), (118, 236), (196, 352), (236, 312), (290, 246), (356, 176), (430, 118), (512, 92), (590, 112), (660, 168), (716, 214), (770, 300), (806, 268), (872, 392), (916, 338), (968, 300), (1024, 330)]
let near: [(CGFloat, CGFloat)] = [(0, 96), (90, 128), (170, 84), (270, 48), (400, 22), (512, 12), (640, 26), (742, 62), (836, 118), (900, 96), (1024, 150)]
func ridge(_ points: [(CGFloat, CGFloat)], up: Bool, squash: CGFloat = 1) -> CGPath {
    let p = CGMutablePath(), sign: CGFloat = up ? -1 : squash
    p.move(to: CGPoint(x: 0, y: shore))
    for point in points { p.addLine(to: CGPoint(x: point.0, y: shore + sign * point.1)) }
    p.addLine(to: CGPoint(x: 1024, y: shore)); p.closeSubpath()
    return p
}

struct Look { var top, middle, glow, haze, far, near, water, light: UInt32 }

func icon(_ look: Look) -> CGImage {
    draw(1024, 1024, opaque: true) { c in
        let center = CGPoint(x: 560, y: 380)
        c.drawLinearGradient(gradient([(look.top, 1, 0), (look.middle, 1, 0.55), (look.glow, 1, 1)]), start: .zero, end: CGPoint(x: 0, y: shore), options: [.drawsAfterEndLocation])
        c.drawRadialGradient(gradient([(look.haze, 0.75, 0), (look.haze, 0.22, 0.45), (look.haze, 0, 1)]), startCenter: center, startRadius: 0, endCenter: center, endRadius: 430, options: [])
        c.addPath(ridge(far, up: true)); c.setFillColor(color(look.far)); c.fillPath()
        c.addPath(ridge(near, up: true)); c.setFillColor(color(look.near)); c.fillPath()

        c.saveGState()
        c.clip(to: CGRect(x: 0, y: shore, width: 1024, height: 1024 - shore))
        c.drawLinearGradient(gradient([(look.glow, 1, 0), (look.middle, 1, 0.4), (look.water, 1, 1)]), start: CGPoint(x: 0, y: shore), end: CGPoint(x: 0, y: 1024), options: [])
        c.addPath(ridge(far, up: false, squash: 0.62)); c.setFillColor(color(look.far, 0.8)); c.fillPath()
        c.addPath(ridge(near, up: false, squash: 0.62)); c.setFillColor(color(look.near, 0.9)); c.fillPath()
        // The same stars in the water, dimmer and cut by a few level ripples.
        c.setAlpha(0.42); c.beginTransparencyLayer(auxiliaryInfo: nil)
        constellation(c, color(look.light), glow: nil, flipped: shore)
        c.endTransparencyLayer(); c.setAlpha(1)
        c.setFillColor(color(look.water, 0.55))
        for (index, y) in [742, 792, 850, 916, 984].enumerated() { c.fill(CGRect(x: 0, y: CGFloat(y), width: 1024, height: 7 + CGFloat(index) * 3)) }
        c.restoreGState()

        constellation(c, color(look.light), glow: color(look.haze, 0.95))
        for (x, y, r) in [(150.0, 210.0, 7.0), (318, 112, 5), (560, 128, 6), (912, 318, 6), (900, 92, 5)] {
            c.setFillColor(color(look.light, 0.7)); c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
    }
}

let set = "Afterlife/Resources/Assets.xcassets"
save(icon(Look(top: 0x141C46, middle: 0x4B3F8C, glow: 0xE39A93, haze: 0xC9B6FF, far: 0x3A2F66, near: 0x141A38, water: 0x10162F, light: 0xFFF6E8)), "\(set)/AppIcon.appiconset/icon.png")
save(icon(Look(top: 0x070B14, middle: 0x16223F, glow: 0x2F6F78, haze: 0x83E8D6, far: 0x152039, near: 0x080D19, water: 0x070B14, light: 0xF2F5FF)), "\(set)/AppIcon.appiconset/icon-dark.png")
save(icon(Look(top: 0x000000, middle: 0x1C1C1C, glow: 0x6A6A6A, haze: 0xB0B0B0, far: 0x2E2E2E, near: 0x101010, water: 0x080808, light: 0xFFFFFF)), "\(set)/AppIcon.appiconset/icon-tinted.png")

// The same mark on the night the app opens from, so launch never flashes white.
for scale in [1, 2, 3] {
    save(draw(120 * scale, 120 * scale, opaque: false) { c in
        c.scaleBy(x: CGFloat(scale) * 120 / 1024, y: CGFloat(scale) * 120 / 1024)
        c.translateBy(x: 0, y: 188)
        constellation(c, color(0xF2F5FF), glow: color(0xAA98FF, 0.9), scale: 1.15)
    }, "\(set)/LaunchStar.imageset/launch@\(scale)x.png")
}
