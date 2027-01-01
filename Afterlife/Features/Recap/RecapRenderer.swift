import AVFoundation
import os
import UIKit

/// What may appear in something that leaves the app. Both start off.
struct ShareOptions: Equatable, Sendable {
    var photos = false
    /// Memory titles, notes, custom activity names, questions and intentions.
    var ownWords = false
    /// Midnight instead of dawn.
    var isDark = false
}

struct RecapWords: Equatable, Sendable {
    var headline: String
    var detail = ""
    var assetID: UUID?
}

extension RecapPage {
    /// Everything, for the person's own screen.
    var words: RecapWords { words(ShareOptions(photos: true, ownWords: true)) ?? RecapWords(headline: "") }

    /// `nil` when nothing on this page may be shown with these options.
    func words(_ options: ShareOptions) -> RecapWords? {
        switch self {
        case .horizon(let moments, let seconds):
            return moments > 0
                ? RecapWords(headline: Phrase.moments(moments), detail: String(localized: "\(Phrase.duration(seconds)) you chose to spend"))
                : RecapWords(headline: String(localized: "A few things worth keeping"))
        case .returned(let title, let times, let seconds):
            guard options.ownWords || Catalog.titles.contains(title) else {
                return RecapWords(headline: times == 1 ? String(localized: "One thing you made time for") : String(localized: "One thing you came back to"), detail: Self.tally(times, seconds))
            }
            return RecapWords(headline: times == 1 ? title : String(localized: "You came back to “\(title)”"), detail: Self.tally(times, seconds))
        case .highlight(let title, let note, _, let assetID):
            let photo = options.photos ? assetID : nil
            if options.ownWords { return RecapWords(headline: title, detail: note, assetID: photo) }
            return photo == nil ? nil : RecapWords(headline: String(localized: "A moment to remember"), assetID: photo)
        case .observation(let text, let shareable):
            return RecapWords(headline: options.ownWords ? text : shareable)
        case .intention(let text):
            return options.ownWords && !text.isEmpty ? RecapWords(headline: text, detail: String(localized: "For the week ahead")) : nil
        }
    }

    private static func tally(_ times: Int, _ seconds: Int) -> String {
        times == 1 ? Phrase.duration(seconds) : String(localized: "\(Phrase.times(times)), \(Phrase.duration(seconds))")
    }
}

/// Everything needed to draw a recap away from the main thread.
struct RecapScene: Sendable {
    var title: String
    var spread: StarSpread
    var pages: [RecapWords]
    var photos: [UUID: UIImage]
    var isDark: Bool
    /// Draws the landscape. Without it the same colors are used as a plain sky.
    var renderer: SkyRenderer?

    let text = UIColor(hex: 0xF2F5FF)
    let quiet = UIColor(hex: 0xC3CEE2)

    init(recap: Recap, options: ShareOptions, photos: [UUID: UIImage], spread: StarSpread = .empty, renderer: SkyRenderer? = nil) {
        title = recap.title
        self.spread = spread
        self.renderer = renderer
        pages = recap.pages.compactMap { $0.words(options) }
        self.photos = options.photos ? photos : [:]
        isDark = options.isDark
    }

    /// Evening, then night, then the next morning. A dark recap stays in the night.
    func light(at share: Double) -> SkyConfiguration {
        let t = Float(min(1, max(0, share)))
        if t < 0.5 { return .mix(.pure(.twilight), .pure(.midnight), t * 2) }
        return isDark ? .pure(.midnight) : .mix(.pure(.midnight), .pure(.dawn), (t - 0.5) * 2)
    }
}

extension Recap {
    var title: String {
        switch span {
        case .week: Phrase.range(range)
        case .month: Phrase.monthName(range.first)
        case .year: String(range.first.components.year)
        }
    }
}

enum RecapRenderer {
    static let posterSize = CGSize(width: 1080, height: 1350)

    static func font(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont { .systemFont(ofSize: size, weight: weight) }

    /// One picture with the whole recap on it.
    static func poster(_ scene: RecapScene) -> UIImage {
        let size = posterSize
        return image(size) { context in
            backdrop(scene, photo: scene.pages.compactMap(\.assetID).first.flatMap { scene.photos[$0] }, photoAlpha: 1, light: scene.isDark ? .pure(.midnight) : .pure(.dawn), drawn: 1, seconds: 20, art: 700, size: size, in: context)
            var y: CGFloat = 690
            let width = size.width - 160
            y += draw(scene.title, font(42, .medium), scene.quiet, at: CGPoint(x: 80, y: y), width: width, lines: 1) + 8
            let first = scene.pages.first ?? RecapWords(headline: "")
            y += draw(first.headline, font(100, .semibold), scene.text, at: CGPoint(x: 80, y: y), width: width, lines: 2) + 4
            if !first.detail.isEmpty { y += draw(first.detail, font(42, .regular), scene.quiet, at: CGPoint(x: 80, y: y), width: width, lines: 2) }
            y += 34
            for page in scene.pages.dropFirst() {
                let text = page.detail.isEmpty ? page.headline : "\(page.headline)\n\(page.detail)"
                let needed = height(text, font(38, .regular), width: width, lines: 3)
                guard y + needed < size.height - 96 else { break }
                y += draw(text, font(38, .regular), scene.text, at: CGPoint(x: 80, y: y), width: width, lines: 3) + 22
            }
            draw("Afterlife", font(30, .semibold), scene.quiet, at: CGPoint(x: 80, y: size.height - 74), width: width, lines: 1)
        }
    }

    /// The landscape and the stars, or a photo that fades into the dark below it. `art` is the height kept clear of words.
    static func backdrop(_ scene: RecapScene, photo: UIImage?, photoAlpha: CGFloat, zoom: CGFloat = 1, light: SkyConfiguration, drawn: Double, seconds: Double, art: CGFloat, size: CGSize, in context: CGContext) {
        let whole = CGRect(origin: .zero, size: size)
        context.interpolationQuality = .medium
        land(scene.renderer, light: light, waterline: 0.45, seconds: seconds, in: whole, context)
        fade(from: 0, at: art * 0.55, to: 0.86, at: art + 130, below: 0.93, size: size, in: context)
        stars(scene.spread, drawn: drawn, in: CGRect(x: 40, y: 60, width: size.width - 80, height: art * 0.74), scale: size.width / 390, context)
        guard let photo, photoAlpha > 0 else { return }
        context.saveGState()
        context.setAlpha(photoAlpha)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        let frame = CGRect(x: 0, y: 0, width: size.width, height: art + 60)
        context.saveGState()
        context.clip(to: frame)
        let scale = max(frame.width / photo.size.width, frame.height / photo.size.height) * zoom
        let fitted = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
        photo.draw(in: CGRect(x: (frame.width - fitted.width) / 2, y: (frame.height - fitted.height) / 2, width: fitted.width, height: fitted.height))
        context.restoreGState()
        fade(from: 0, at: art * 0.62, to: 1, at: art + 60, below: 1, size: size, in: context)
        context.endTransparencyLayer()
        context.restoreGState()
    }

    /// Half the pixels each way. The scene is soft, so the difference doesn't show, and a film takes a quarter of the time.
    static func land(_ renderer: SkyRenderer?, light: SkyConfiguration, waterline: Float, seconds: Double, in frame: CGRect, _ context: CGContext) {
        let shot = SkyShot(configuration: light, waterline: waterline, seconds: seconds)
        if let picture = renderer?.still(shot, width: Int(frame.width / 2), height: Int(frame.height / 2)) { UIImage(cgImage: picture).draw(in: frame); return }
        func color(_ rgb: SIMD3<Float>, _ dim: Float = 1) -> CGColor {
            let c = rgb * dim * light.exposure
            return CGColor(colorSpace: CGColorSpace(name: CGColorSpace.linearSRGB) ?? CGColorSpaceCreateDeviceRGB(), components: [CGFloat(c.x), CGFloat(c.y), CGFloat(c.z), 1]) ?? UIColor.black.cgColor
        }
        let line = CGFloat(1 - waterline), colors = [color(light.zenith), color(light.middle), color(light.horizon), color(light.middle, 0.45), color(light.zenith, 0.6)] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, line * 0.62, line, line + 0.02, 1]) else { return }
        context.drawLinearGradient(gradient, start: frame.origin, end: CGPoint(x: frame.minX, y: frame.maxY), options: [])
    }

    private static func fade(from: CGFloat, at top: CGFloat, to: CGFloat, at bottom: CGFloat, below: CGFloat, size: CGSize, in context: CGContext) {
        let dark = UIColor(hex: 0x070B14), colors = [dark.withAlphaComponent(from).cgColor, dark.withAlphaComponent(to).cgColor, dark.withAlphaComponent(below).cgColor] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, (bottom - top) / (size.height - top), 1]) else { return }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: size.height), options: [])
    }

    static func stars(_ spread: StarSpread, drawn: Double, in sky: CGRect, scale: CGFloat, _ context: CGContext) {
        let count = spread.marks.count
        context.setLineWidth(1.1 * scale)
        context.setStrokeColor(UIColor.white.withAlphaComponent(0.34).cgColor)
        for line in spread.lines {
            let share = SpreadStars.share(max(line.from, line.to), of: count, drawn: drawn), a = SpreadStars.point(spread.marks[line.from], in: sky), b = SpreadStars.point(spread.marks[line.to], in: sky)
            guard share > 0 else { continue }
            context.move(to: a)
            context.addLine(to: CGPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share))
            context.strokePath()
        }
        for (index, mark) in spread.marks.enumerated() {
            let share = SpreadStars.share(index, of: count, drawn: drawn)
            if share > 0 { StarPainter.paint(mark.category, at: SpreadStars.point(mark, in: sky), size: mark.size * scale * (0.5 + 0.5 * share), glow: 1.2 - share, in: context) }
        }
    }

    static func image(_ size: CGSize, _ body: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { body($0.cgContext) }
    }

    private static func attributes(_ font: UIFont, _ color: UIColor) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        return [.font: font, .foregroundColor: color, .paragraphStyle: style]
    }

    static func height(_ text: String, _ font: UIFont, width: CGFloat, lines: Int) -> CGFloat {
        let full = (text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes(font, .black), context: nil).height
        return ceil(min(full, font.lineHeight * CGFloat(lines) + 1))
    }

    /// Draws wrapped text, cutting it with an ellipsis after `lines`. Returns the height used.
    @discardableResult
    static func draw(_ text: String, _ font: UIFont, _ color: UIColor, at point: CGPoint, width: CGFloat, lines: Int) -> CGFloat {
        let tall = height(text, font, width: width, lines: lines)
        (text as NSString).draw(with: CGRect(x: point.x, y: point.y, width: width, height: tall), options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine], attributes: attributes(font, color), context: nil)
        return tall
    }
}

/// A short silent film of the recap. One frame is held in memory at a time.
enum RecapFilm {
    enum Failure: Error, Equatable { case setup, writing, lowSpace, lowMemory }

    static let size = CGSize(width: 1080, height: 1920)
    static let framesPerSecond: Int32 = 30
    static let secondsPerPage = 2.8

    static func duration(pages: Int) -> Double { Double(pages) * secondsPerPage }

    static func render(_ scene: RecapScene, to url: URL, freeSpace: Int64?, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard !scene.pages.isEmpty else { throw Failure.setup }
        if let freeSpace, freeSpace < 60 * 1024 * 1024 { throw Failure.lowSpace }
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 5_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height), kCVPixelBufferIOSurfacePropertiesKey as String: [String: String]()
        ])
        guard writer.canAdd(input) else { throw Failure.setup }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure.setup }
        writer.startSession(atSourceTime: .zero)

        let isLow = OSAllocatedUnfairLock(initialState: false)
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: .critical, queue: .global())
        pressure.setEventHandler { isLow.withLock { $0 = true } }
        pressure.activate()
        defer { pressure.cancel() }

        do {
            // Words don't move, so each page's text is laid out once.
            let captions = scene.pages.map { caption($0, scene: scene) }
            let perPage = Int(secondsPerPage * Double(framesPerSecond))
            let total = perPage * scene.pages.count
            for frame in 0..<total {
                try Task.checkCancellation()
                if isLow.withLock({ $0 }) { throw Failure.lowMemory }
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw writer.error ?? Failure.writing }
                    try await Task.sleep(for: .milliseconds(4))
                }
                try autoreleasepool {
                    guard let pool = adaptor.pixelBufferPool else { throw Failure.setup }
                    var made: CVPixelBuffer?
                    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                    guard let buffer = made else { throw Failure.writing }
                    paint(frame: frame, perPage: perPage, scene: scene, captions: captions, into: buffer)
                    guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: framesPerSecond)) else { throw writer.error ?? Failure.writing }
                }
                if frame % 6 == 0 { progress(Double(frame) / Double(total)) }
            }
            input.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? Failure.writing }
            try Task.checkCancellation()
            progress(1)
        } catch {
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    private static let art: CGFloat = 1130

    private static func caption(_ words: RecapWords, scene: RecapScene) -> UIImage {
        RecapRenderer.image(CGSize(width: size.width, height: 640)) { _ in
            let width = size.width - 176
            let isLong = words.headline.count > 44
            let headline = RecapRenderer.draw(words.headline, RecapRenderer.font(isLong ? 68 : 96, .semibold), scene.text, at: CGPoint(x: 88, y: 0), width: width, lines: isLong ? 5 : 4)
            RecapRenderer.draw(words.detail, RecapRenderer.font(48, .regular), scene.quiet, at: CGPoint(x: 88, y: headline + 20), width: width, lines: 3)
        }
    }

    private static func ease(_ t: Double) -> Double { let x = min(1, max(0, t)); return x * x * (3 - 2 * x) }

    private static func paint(frame: Int, perPage: Int, scene: RecapScene, captions: [UIImage], into buffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }

        let page = frame / perPage, t = Double(frame % perPage) / Double(perPage)
        let whole = Double(frame) / Double(max(1, perPage * captions.count - 1))
        // The opening page brings the stars out one after another.
        let drawn = page == 0 ? min(1, t / 0.75) : 1
        let edge = min(1, t / 0.14)
        let leaving = page == captions.count - 1 ? 1 : min(1, (1 - t) / 0.1)
        let alpha = CGFloat(ease(min(edge, leaving)))
        let photo = scene.pages[page].assetID.flatMap { scene.photos[$0] }
        RecapRenderer.backdrop(scene, photo: photo, photoAlpha: alpha, zoom: 1 + 0.06 * CGFloat(t), light: scene.light(at: whole), drawn: drawn, seconds: 20 + Double(frame) / Double(framesPerSecond), art: art, size: size, in: context)
        RecapRenderer.draw(scene.title, RecapRenderer.font(44, .medium), scene.quiet, at: CGPoint(x: 88, y: 1168), width: size.width - 176, lines: 1)
        captions[page].draw(at: CGPoint(x: 0, y: 1236 + (1 - alpha) * 18), blendMode: .normal, alpha: alpha)
    }
}
