// Draws the app icon and launch image from vectors. Run from the project root:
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
func rise(_ y0: CGFloat, _ y1: CGFloat, _ bend: CGFloat, closed: Bool) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: -40, y: y0))
    p.addCurve(to: CGPoint(x: 1064, y: y1), control1: CGPoint(x: 340, y: y0 + bend), control2: CGPoint(x: 600, y: y1 + bend * 1.25))
    if closed { p.addLine(to: CGPoint(x: 1064, y: 1064)); p.addLine(to: CGPoint(x: -40, y: 1064)); p.closeSubpath() }
    return p
}
func icon(sky: UInt32, glow: UInt32, sun: UInt32, back: UInt32, front: UInt32, backGround: UInt32, frontGround: UInt32) -> CGImage {
    draw(1024, 1024, opaque: true) { c in
        c.setFillColor(color(sky)); c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        let g = CGGradient(colorsSpace: space, colors: [color(glow), color(glow, 0)] as CFArray, locations: [0, 1])!
        c.drawRadialGradient(g, startCenter: CGPoint(x: 560, y: 440), startRadius: 150, endCenter: CGPoint(x: 560, y: 440), endRadius: 560, options: [])
        c.setFillColor(color(sun)); c.fillEllipse(in: CGRect(x: 350, y: 230, width: 420, height: 420))
        for (y0, y1, bend, line, ground) in [(640.0, 430.0, 130.0, back, backGround), (835.0, 620.0, 120.0, front, frontGround)] {
            c.addPath(rise(y0, y1, bend, closed: true)); c.setFillColor(color(ground)); c.fillPath()
            c.addPath(rise(y0, y1, bend, closed: false)); c.setStrokeColor(color(line)); c.setLineWidth(34); c.setLineCap(.round); c.strokePath()
        }
    }
}
let set = "Afterlife/Resources/Assets.xcassets"
save(icon(sky: 0xF7F6F2, glow: 0xFBD3B5, sun: 0xF79D65, back: 0x7864AD, front: 0x116558, backGround: 0xEDE8EF, frontGround: 0xE2EBE5), "\(set)/AppIcon.appiconset/icon.png")
save(icon(sky: 0x0D141B, glow: 0x4A3437, sun: 0xF7A873, back: 0x9B88CF, front: 0x7ED9BE, backGround: 0x1A2032, frontGround: 0x12252A), "\(set)/AppIcon.appiconset/icon-dark.png")
save(icon(sky: 0x000000, glow: 0x3A3A3A, sun: 0xE8E8E8, back: 0x8E8E8E, front: 0xFFFFFF, backGround: 0x161616, frontGround: 0x242424), "\(set)/AppIcon.appiconset/icon-tinted.png")

// A quiet version of the first screen's sun and line, so launch flows into the app.
for scale in [1, 2, 3] {
    save(draw(160 * scale, 100 * scale, opaque: false) { c in
        c.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        c.setFillColor(color(0xF79D65)); c.fillEllipse(in: CGRect(x: 52, y: 12, width: 56, height: 56))
        let p = CGMutablePath(); p.move(to: CGPoint(x: 4, y: 74)); p.addCurve(to: CGPoint(x: 156, y: 52), control1: CGPoint(x: 56, y: 96), control2: CGPoint(x: 100, y: 84))
        c.saveGState()
        let below = p.mutableCopy()!; below.addLine(to: CGPoint(x: 156, y: 100)); below.addLine(to: CGPoint(x: 4, y: 100)); below.closeSubpath()
        c.addPath(below); c.setBlendMode(.clear); c.fillPath(); c.restoreGState()
        c.addPath(p); c.setStrokeColor(color(0x3E9C88)); c.setLineWidth(4); c.setLineCap(.round); c.strokePath()
    }, "\(set)/LaunchHorizon.imageset/launch@\(scale)x.png")
}
