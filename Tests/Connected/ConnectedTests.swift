import Foundation
import Testing
@testable import AfterlifeConnected

/// Checks the Connected boundary without asking iOS for access. Real reports need a signed device build.
@Suite("Connected") @MainActor struct ConnectedTests {
    @Test func theBuildHasBothIntegrations() {
        #expect(BuildCapabilities.screenTime() is FamilyScreenTime)
        #expect(BuildCapabilities.widget() is GroupWidget)
        #expect(WidgetSnapshot.scheme == "afterlife-connected")
    }

    @Test func nothingIsRequestedOrShownBeforeThePersonConnects() {
        let file = scratchFolder().appending(path: "Scope.json"), client = FamilyScreenTime(file: file)
        client.refresh()
        #expect(client.status == .notAsked && !client.hasScope)
        #expect(client.report(days: 1) == nil && client.report(days: 7) == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func disconnectingRemovesTheSavedChoices() throws {
        let folder = scratchFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "Scope.json")
        try Data("{}".utf8).write(to: file)
        let client = FamilyScreenTime(file: file)
        #expect(!client.hasScope, "An unreadable choice is treated as none")
        client.disconnect()
        #expect(client.status == .notAsked && !FileManager.default.fileExists(atPath: file.path))
    }

    /// iOS answers a disconnect on a background queue. This once stopped the app, so wait for the answer.
    @Test func disconnectingSurvivesTheReply() async throws {
        FamilyScreenTime(file: scratchFolder().appending(path: "Scope.json")).disconnect()
        try await Task.sleep(for: .seconds(1.5))
    }

    @Test func theSharedFolderHoldsOnlyTheSnapshot() throws {
        let widget = GroupWidget()
        let url = try #require(WidgetSnapshot.location(group: WidgetSnapshot.groupIdentifier), "The simulator grants the App Group")
        widget.publish(WidgetSnapshot(updatedAt: .now, nextTitle: nil, nextMinutes: nil, minutesChoice: 15, dayNumber: 20_000))
        #expect(WidgetSnapshot.read(from: url)?.minutesChoice == 15)
        let keys = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]).keys
        #expect(Set(keys).isSubset(of: ["schema", "updatedAt", "nextTitle", "nextMinutes", "minutesChoice", "dayNumber"]))
        let files = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path).filter { $0 != "Library" && !$0.hasPrefix(".") }
        #expect(files == [WidgetSnapshot.fileName])
        widget.clear()
        #expect(WidgetSnapshot.read(from: url) == nil)
    }

    @Test func aDamagedOrOversizedSnapshotIsIgnored() throws {
        let folder = scratchFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "s.json")
        try Data("{".utf8).write(to: url)
        #expect(WidgetSnapshot.read(from: url) == nil)
        try Data(count: 20_000).write(to: url)
        #expect(WidgetSnapshot.read(from: url) == nil)
    }

    /// The report extension must not be able to hand numbers to the app.
    @Test func theReportExtensionSharesNothing() throws {
        let extensions = try #require(Bundle.main.builtInPlugInsURL?.deletingLastPathComponent())
        let found = FileManager.default.enumerator(at: extensions, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }.filter { $0.pathExtension == "appex" } ?? []
        #expect(found.count == 2)
        let report = try #require(found.first { $0.lastPathComponent.contains("Report") })
        #expect(Bundle(url: report)?.object(forInfoDictionaryKey: "AfterlifeAppGroup") == nil)
    }
}
