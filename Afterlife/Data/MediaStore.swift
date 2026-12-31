import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum MediaError: Error, Equatable {
    case unreadable, tooLarge, lowSpace, missing
}

/// Private copies of chosen photos. The original in the photo library is never touched.
actor MediaStore {
    static let maxInputBytes = 80 * 1024 * 1024
    static let maxPixels = 2048
    static let thumbnailPixels = 640
    static let spaceNeeded: Int64 = 50 * 1024 * 1024

    let root: URL
    private let freeSpace: @Sendable (URL) -> Int64?

    init(root: URL, freeSpace: @escaping @Sendable (URL) -> Int64? = MediaStore.deviceFreeSpace) {
        self.root = root
        self.freeSpace = freeSpace
    }

    static let deviceFreeSpace: @Sendable (URL) -> Int64? = { url in
        try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }

    func prepare() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
    }

    /// Downsamples, bakes in the orientation, and writes new JPEGs. Location, camera details and
    /// every other tag are left behind because only pixels are copied.
    func importPhoto(_ data: Data, now: Date) throws -> MediaAsset {
        guard data.count <= Self.maxInputBytes else { throw MediaError.tooLarge }
        try prepare()
        if let free = freeSpace(root), free < Self.spaceNeeded { throw MediaError.lowSpace }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let full = Self.downsample(source, to: Self.maxPixels),
              let small = Self.downsample(source, to: Self.thumbnailPixels) else { throw MediaError.unreadable }
        let id = UUID()
        let name = "\(id.uuidString).jpg", thumbnail = "\(id.uuidString)-thumb.jpg"
        do {
            let bytes = try write(full, quality: 0.86, to: name)
            _ = try write(small, quality: 0.8, to: thumbnail)
            return MediaAsset(id: id, createdAt: now, modifiedAt: now, fileName: name, thumbnailName: thumbnail,
                              width: full.width, height: full.height, byteCount: bytes)
        } catch {
            try? FileManager.default.removeItem(at: root.appending(path: name))
            try? FileManager.default.removeItem(at: root.appending(path: thumbnail))
            throw error
        }
    }

    func image(named name: String, maxPixels: Int) -> UIImage? {
        guard Self.isSafeName(name),
              let source = CGImageSourceCreateWithURL(root.appending(path: name) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = Self.downsample(source, to: maxPixels) else { return nil }
        return UIImage(cgImage: image)
    }

    func data(named name: String) -> Data? {
        guard Self.isSafeName(name) else { return nil }
        return try? Data(contentsOf: root.appending(path: name))
    }

    func remove(_ assets: [MediaAsset]) {
        for asset in assets {
            for name in [asset.fileName, asset.thumbnailName] where Self.isSafeName(name) {
                try? FileManager.default.removeItem(at: root.appending(path: name))
            }
        }
    }

    /// Deletes files no record refers to, for example after an interrupted save.
    func removeOrphans(keeping assets: [MediaAsset]) {
        let known = Set(assets.flatMap { [$0.fileName, $0.thumbnailName] })
        let files = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        for file in files where !known.contains(file) { try? FileManager.default.removeItem(at: root.appending(path: file)) }
    }

    func removeAll() { try? FileManager.default.removeItem(at: root) }

    func fileNames() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).sorted() }

    // MARK: Restore

    /// Puts restored files in place, runs `commit`, and puts the old files back if it throws.
    func swap(in files: [String: Data], commit: @Sendable () async throws -> Void) async throws {
        let manager = FileManager.default
        let parent = root.deletingLastPathComponent()
        let incoming = parent.appending(path: "Media-incoming-\(UUID().uuidString)")
        let previous = parent.appending(path: "Media-previous-\(UUID().uuidString)")
        do {
            try manager.createDirectory(at: incoming, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
            for (name, data) in files {
                guard Self.isSafeName(name) else { throw MediaError.unreadable }
                try data.write(to: incoming.appending(path: name), options: [.atomic, .completeFileProtection])
            }
            try prepare()
            try manager.moveItem(at: root, to: previous)
            do {
                try manager.moveItem(at: incoming, to: root)
                try await commit()
                try? manager.removeItem(at: previous)
            } catch {
                try? manager.removeItem(at: root)
                try manager.moveItem(at: previous, to: root)
                throw error
            }
        } catch {
            try? manager.removeItem(at: incoming)
            throw error
        }
    }

    // MARK: Helpers

    /// Only names this app generates. Anything with a path separator, dot-dot or other extension fails.
    static func isSafeName(_ name: String) -> Bool {
        let stem = name.hasSuffix("-thumb.jpg") ? name.dropLast(10) : name.hasSuffix(".jpg") ? name.dropLast(4) : ""
        return stem.count == 36 && UUID(uuidString: String(stem)) != nil
    }

    /// A small preview of a photo that hasn't been saved yet.
    static func preview(_ data: Data, maxPixels: Int = 900) -> UIImage? {
        guard data.count <= maxInputBytes, let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return downsample(source, to: maxPixels).map { UIImage(cgImage: $0) }
    }

    private static func downsample(_ source: CGImageSource, to pixels: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ] as CFDictionary)
    }

    private func write(_ image: CGImage, quality: Double, to name: String) throws -> Int {
        let buffer = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(buffer, UTType.jpeg.identifier as CFString, 1, nil) else { throw MediaError.unreadable }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw MediaError.unreadable }
        try (buffer as Data).write(to: root.appending(path: name), options: [.atomic, .completeFileProtection])
        return buffer.length
    }
}
