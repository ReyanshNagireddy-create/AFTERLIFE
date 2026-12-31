import AVFoundation
import os
import UIKit

/// What may appear in something that leaves the app. Both start off.
struct ShareOptions: Equatable, Sendable {
    var photos = false
    /// Memory titles, notes, custom activity names, questions and intentions.
    var ownWords = false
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
    var lines: Int
    var seed: UInt64
    var pages: [RecapWords]
    var photos: [UUID: UIImage]
    var isDark: Bool

    var ink: HorizonInk { isDark ? .night : .day }
    var text: UIColor { UIColor(hex: isDark ? 0xF5F6F0 : 0x18232C) }
    var quiet: UIColor { UIColor(hex: isDark ? 0xAFBCC5 : 0x52616B) }

    init(recap: Recap, options: ShareOptions, photos: [UUID: UIImage]) {
        title = recap.title
        lines = recap.areas.count
        seed = UInt64(truncatingIfNeeded: recap.range.first.number)
        pages = recap.pages.compactMap { $0.words(options) }
        self.photos = options.photos ? photos : [:]
        isDark = options.isDark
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

    static func font(_ size: CGFloat, _ weight: UIFont.Weight, rounded: Bool = false) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard rounded, let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    /// One picture with the whole recap on it.
    static func poster(_ scene: RecapScene) -> UIImage {
        let size = posterSize
        return image(size) { context in
            let art = CGRect(x: 0, y: 0, width: size.width, height: 690)
            backdrop(scene, photo: scene.pages.compactMap(\.assetID).first.flatMap { scene.photos[$0] }, photoAlpha: 1, progress: 0.62, lines: scene.lines, drawn: 1, art: art, size: size, in: context)
            var y: CGFloat = 716
            let width = size.width - 160
            y += draw(scene.title, font(42, .medium), scene.quiet, at: CGPoint(x: 80, y: y), width: width, lines: 1) + 10
            let first = scene.pages.first ?? RecapWords(headline: "")
            y += draw(first.headline, font(96, .bold, rounded: true), scene.text, at: CGPoint(x: 80, y: y), width: width, lines: 2) + 4
            if !first.detail.isEmpty { y += draw(first.detail, font(42, .medium), scene.quiet, at: CGPoint(x: 80, y: y), width: width, lines: 2) }
            y += 34
            for page in scene.pages.dropFirst() {
                let text = page.detail.isEmpty ? page.headline : "\(page.headline)\n\(page.detail)"
                let needed = height(text, font(38, .medium), width: width, lines: 3)
                guard y + needed < size.height - 96 else { break }
                y += draw(text, font(38, .medium), scene.text, at: CGPoint(x: 80, y: y), width: width, lines: 3) + 22
            }
            draw("Afterlife", font(30, .semibold), scene.quiet, at: CGPoint(x: 80, y: size.height - 74), width: width, lines: 1)
        }
    }

    /// Sky, sun and contour lines, or a photo with the contour lines rising over its lower edge.
    static func backdrop(_ scene: RecapScene, photo: UIImage?, photoAlpha: CGFloat, progress: Double, lines: Int, drawn: CGFloat, art: CGRect, size: CGSize, in context: CGContext) {
        let ink = scene.ink
        context.setFillColor(UIColor(hex: ink.sky).cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        let geometry = HorizonGeometry(size: art.size, lines: lines, progress: progress, seed: scene.seed, room: scene.lines)
        context.saveGState()
        context.translateBy(x: art.minX, y: art.minY)
        if let photo, photoAlpha > 0 {
            if photoAlpha < 1 { HorizonPainter.paint(geometry, ink: ink, in: context, drawnFraction: drawn) }
            context.saveGState()
            context.setAlpha(photoAlpha)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.clip(to: CGRect(origin: .zero, size: art.size))
            let scale = max(art.width / photo.size.width, art.height / photo.size.height)
            let fitted = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
            photo.draw(in: CGRect(x: (art.width - fitted.width) / 2, y: (art.height - fitted.height) / 2, width: fitted.width, height: fitted.height))
            var low = geometry
            low.lines = min(max(1, lines), 3)
            low.room = nil
            HorizonPainter.paint(low, ink: ink, in: context, paintsSun: false)
            context.endTransparencyLayer()
            context.restoreGState()
        } else {
            HorizonPainter.paint(geometry, ink: ink, in: context, drawnFraction: drawn)
        }
        context.restoreGState()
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

    private static let art = CGRect(x: 0, y: 0, width: 1080, height: 1130)

    private static func caption(_ words: RecapWords, scene: RecapScene) -> UIImage {
        RecapRenderer.image(CGSize(width: size.width, height: 640)) { _ in
            let width = size.width - 176
            let isLong = words.headline.count > 44
            let headline = RecapRenderer.draw(words.headline, RecapRenderer.font(isLong ? 68 : 92, .bold, rounded: words.headline.first?.isNumber == true), scene.text, at: CGPoint(x: 88, y: 0), width: width, lines: isLong ? 5 : 4)
            RecapRenderer.draw(words.detail, RecapRenderer.font(48, .medium), scene.quiet, at: CGPoint(x: 88, y: headline + 20), width: width, lines: 3)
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
        // The opening page draws the lines one after another.
        let count = max(1, min(scene.lines, HorizonGeometry.maxLines))
        let traced = page == 0 ? ease(t / 0.7) * Double(count) : Double(count)
        let shown = max(1, Int(traced.rounded(.up)))
        let drawn = traced >= Double(count) ? 1 : traced - Double(shown - 1)
        let edge = min(1, t / 0.14)
        let leaving = page == captions.count - 1 ? 1 : min(1, (1 - t) / 0.1)
        let alpha = CGFloat(ease(min(edge, leaving)))
        let photo = scene.pages[page].assetID.flatMap { scene.photos[$0] }
        RecapRenderer.backdrop(scene, photo: photo, photoAlpha: alpha, progress: whole, lines: scene.lines == 0 ? 0 : shown, drawn: CGFloat(drawn), art: art, size: size, in: context)
        RecapRenderer.draw(scene.title, RecapRenderer.font(44, .medium), scene.quiet, at: CGPoint(x: 88, y: 1168), width: size.width - 176, lines: 1)
        captions[page].draw(at: CGPoint(x: 0, y: 1236 + (1 - alpha) * 18), blendMode: .normal, alpha: alpha)
    }
}
