import AVFoundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

/// A photo with a location, camera tags and a sideways orientation, made here so no real one is needed.
func taggedPhoto(width: Int = 3_000, height: Int = 2_000) -> Data {
    let image = RecapRenderer.image(CGSize(width: width, height: height)) { context in
        context.setFillColor(UIColor.orange.cgColor); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(UIColor.blue.cgColor); context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
    }
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image.cgImage!, [
        kCGImagePropertyOrientation: 6, kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 40.7, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 74.0, kCGImagePropertyGPSLongitudeRef: "W"],
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Test Camera"]] as CFDictionary)
    CGImageDestinationFinalize(destination)
    return data as Data
}

@Suite("Memories") struct MemoryTests {
    func week(_ count: Int, memories: Int = 0, asset: UUID? = nil) -> (Workspace, DayRange) {
        let range = DayRange.week(containing: fixtureDay - 7, startingOn: .monday)
        var ws = Workspace(now: range.first.start(in: newYork))
        ws.sessions = (0..<count).map { logged(day: range.first + $0 % 7, minute: 900 + $0) }
        ws.memories = (0..<memories).map { Memory(day: range.first + $0, title: "Private title \($0)", note: "Private note", assetID: asset, now: range.first.start(in: newYork).addingTimeInterval(Double($0))) }
        return (ws, range)
    }

    // MARK: Photos

    @Test func photosAreShrunkTurnedAndStrippedOfTags() async throws {
        let store = MediaStore(root: scratchFolder())
        let asset = try await store.importPhoto(taggedPhoto(), now: .now)
        #expect(max(asset.width, asset.height) == MediaStore.maxPixels && asset.height > asset.width, "Orientation 6 is upright after import")
        let data = try #require(await store.data(named: asset.fileName))
        let properties = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(data as CFData, nil)!, 0, nil) as! [CFString: Any]
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect((properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] == nil)
        #expect((properties[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
    }

    @Test func badPhotosFailWithoutLeavingFiles() async {
        let store = MediaStore(root: scratchFolder())
        await #expect(throws: MediaError.unreadable) { try await store.importPhoto(Data("not a photo".utf8), now: .now) }
        await #expect(throws: MediaError.unreadable) { try await store.importPhoto(Data(), now: .now) }
        await #expect(throws: MediaError.tooLarge) { try await store.importPhoto(Data(count: MediaStore.maxInputBytes + 1), now: .now) }
        #expect(await store.fileNames().isEmpty)
        let full = MediaStore(root: scratchFolder(), freeSpace: { _ in 1_000 })
        await #expect(throws: MediaError.lowSpace) { try await full.importPhoto(taggedPhoto(width: 40, height: 40), now: .now) }
    }

    @Test func missingFilesAndUnsafeNamesReturnNothing() async {
        let store = MediaStore(root: scratchFolder())
        #expect(await store.image(named: "\(UUID().uuidString).jpg", maxPixels: 100) == nil)
        for name in ["../secret.jpg", "a/b.jpg", "\(UUID().uuidString).png", "", ".jpg", "\(UUID().uuidString)/../x.jpg"] { #expect(!MediaStore.isSafeName(name)) }
    }

    @Test @MainActor func deletingAMemoryRemovesItsFiles() async throws {
        let model = await makeModel(TestClock(), folder: scratchFolder())
        #expect(await model.saveMemory(nil, day: fixtureDay, title: "Kept", note: "", photo: .replace(taggedPhoto(width: 400, height: 300)), goalID: nil, sessionID: nil))
        let id = try #require(model.workspace.memories.first?.id)
        #expect(await model.media.fileNames().count == 2)
        #expect(await model.saveMemory(id, day: fixtureDay, title: "Kept", note: "", photo: .replace(taggedPhoto(width: 500, height: 300)), goalID: nil, sessionID: nil))
        #expect(await model.media.fileNames().count == 2, "Replacing a photo removes the old one")
        await model.deleteMemory(id)
        #expect(await model.media.fileNames().isEmpty)
        #expect(model.workspace.assets.isEmpty && model.workspace.memories.isEmpty)
    }

    @Test @MainActor func aFailedPhotoKeepsTheTextUnsaved() async {
        let model = await makeModel(TestClock(), folder: scratchFolder())
        #expect(await !model.saveMemory(nil, day: fixtureDay, title: "Kept", note: "", photo: .replace(Data("x".utf8)), goalID: nil, sessionID: nil))
        #expect(model.problem != nil && model.workspace.memories.isEmpty)
    }

    // MARK: Recaps

    @Test func anEmptyWeekHasNoRecapAndOneRecordHasOnePage() {
        let (empty, range) = week(0)
        #expect(RecapEngine.make(empty, span: .week, range: range) == nil)
        #expect(RecapEngine.make(week(1).0, span: .week, range: range)?.pages.count == 1)
        #expect(RecapEngine.make(week(0, memories: 1).0, span: .week, range: range)?.pages.count == 1)
        #expect(RecapEngine.make(week(5, memories: 1).0, span: .week, range: range)?.pages.map(\.id) == ["horizon", "returned", "highlight", "observation", "intention"])
    }

    @Test func recapsAreDeterministic() {
        let (ws, range) = week(9, memories: 2)
        var other = ws
        other.sessions.reverse()
        #expect(RecapEngine.make(ws, span: .week, range: range)?.pages == RecapEngine.make(other, span: .week, range: range)?.pages)
    }

    @Test @MainActor func lastWeekIsOfferedOnce() async {
        let time = TestClock(), folder = scratchFolder()
        let model = await makeModel(time, folder: folder)
        #expect(model.offeredRecap == nil)
        model.logManually(activity(), day: fixtureDay - 7, minuteOfDay: 900, seconds: 900, outcome: .done, rating: .yes, note: "")
        let offered = model.offeredRecap
        #expect(offered?.range == DayRange.week(containing: fixtureDay - 7, startingOn: .monday))
        model.markRecapSeen(offered!.range)
        await model.flush()
        #expect(await makeModel(time, folder: folder).offeredRecap == nil)
    }

    @Test func sharingLeavesOutPrivateWordsAndPhotosByDefault() throws {
        var (ws, range) = week(4, memories: 1, asset: UUID())
        ws.sessions = ws.sessions.map { var s = $0; s.activity.title = "My private activity"; return s }
        var note = WeekNote(weekStart: range.first, now: .now)
        note.intention = "Private intention"
        ws.weekNotes = [note]
        let recap = try #require(RecapEngine.make(ws, span: .week, range: range))
        let shared = RecapScene(recap: recap, options: ShareOptions(), photos: [:])
        let text = shared.pages.map { $0.headline + $0.detail }.joined()
        #expect(!text.lowercased().contains("private") && shared.pages.allSatisfy { $0.assetID == nil })
        let open = RecapScene(recap: recap, options: ShareOptions(photos: true, ownWords: true), photos: [:])
        #expect(open.pages.map { $0.headline + $0.detail }.joined().contains("Private note"))
    }

    @Test func thePosterIsARealPicture() throws {
        let (ws, range) = week(6, memories: 1)
        let recap = try #require(RecapEngine.make(ws, span: .week, range: range))
        let image = RecapRenderer.poster(RecapScene(recap: recap, options: ShareOptions(), photos: [:]))
        #expect(image.size == RecapRenderer.posterSize && image.scale == 1)
        #expect((image.pngData()?.count ?? 0) > 20_000)
    }

    @Test func theFilmPlaysAtTheRightLengthAndShape() async throws {
        let (ws, range) = week(6, memories: 1)
        var recap = try #require(RecapEngine.make(ws, span: .week, range: range))
        recap.pages = Array(recap.pages.prefix(2))
        let url = URL.temporaryDirectory.appending(path: "film-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let began = Date()
        try await RecapFilm.render(RecapScene(recap: recap, options: ShareOptions(), photos: [:]), to: url, freeSpace: nil) { _ in }
        print("FILM \(Date().timeIntervalSince(began)) s for \(RecapFilm.duration(pages: 2)) s of video")
        let asset = AVURLAsset(url: url)
        #expect(try await asset.load(.isPlayable))
        #expect(abs(try await asset.load(.duration).seconds - RecapFilm.duration(pages: 2)) < 0.1)
        let tracks = try await asset.load(.tracks)
        #expect(tracks.count == 1 && tracks[0].mediaType == .video, "Silent: no audio track")
        #expect(try await tracks[0].load(.naturalSize) == RecapFilm.size)
        #expect(try await tracks[0].load(.preferredTransform) == .identity)
        let frames = AVAssetImageGenerator(asset: asset)
        let frame = try await frames.image(at: CMTime(seconds: 2, preferredTimescale: 600)).image
        #expect(frame.width == 1_080 && frame.height == 1_920)
    }

    @Test func stoppingAFilmLeavesNoFile() async throws {
        let (ws, range) = week(6)
        let recap = try #require(RecapEngine.make(ws, span: .week, range: range))
        let scene = RecapScene(recap: recap, options: ShareOptions(), photos: [:])
        let url = URL.temporaryDirectory.appending(path: "film-\(UUID().uuidString).mp4")
        let work = Task { try await RecapFilm.render(scene, to: url, freeSpace: nil) { _ in } }
        try await Task.sleep(for: .milliseconds(300))
        work.cancel()
        await #expect(throws: CancellationError.self) { try await work.value }
        #expect(!FileManager.default.fileExists(atPath: url.path))
        await #expect(throws: RecapFilm.Failure.lowSpace) { try await RecapFilm.render(scene, to: url, freeSpace: 1_000) { _ in } }
    }

    @Test func exportsAreCleanedUp() throws {
        let file = try ExportFolder.file(named: "x.png")
        try Data([1]).write(to: file)
        ExportFolder.clear()
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    // MARK: Notes to a future self

    @Test @MainActor func notesOpenOnTheirDayAndNotBefore() async throws {
        let time = TestClock(), model = await makeModel(time, folder: scratchFolder())
        _ = await model.saveCapsule(nil, title: "Later", note: "Hello", revealDay: fixtureDay + 3, photo: .keep)
        let id = try #require(model.workspace.capsules.first?.id)
        model.openCapsule(id)
        #expect(model.workspace.capsules[0].openedAt == nil)
        time.move(to: fixtureDay + 3, minute: 600)
        await model.becomeActive()
        model.openCapsule(id)
        #expect(model.workspace.capsules[0].openedAt != nil)
    }
}
