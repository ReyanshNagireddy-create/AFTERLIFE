import Foundation

/// Everything outside the app's own logic, injected so tests can replace any part of it.
struct Services: Sendable {
    var clock: AppClock
    /// Folder for the real store and photos.
    var directory: URL
    var openStore: @Sendable (URL?) throws -> any RecordStoring
    var notifications: any NotificationClient
    var widget: any WidgetClient
    var seed: @Sendable () -> UInt64
    var school: any SchoolProvider = NoSchool()
    var calendar: any CalendarReading = NoCalendar()

    var storeURL: URL { directory.appending(path: "Afterlife.store") }
    var mediaURL: URL { directory.appending(path: "Media") }

    @MainActor static func live() -> Services {
        let base = URL.applicationSupportDirectory.appending(path: "Afterlife")
        var services = Services(
            clock: .system, directory: base, openStore: { try RecordStore.open(at: $0) },
            notifications: SystemNotifications(), widget: BuildCapabilities.widget(), seed: { UInt64.random(in: 1...UInt64.max) },
            school: ClassroomClient(clientID: ClassroomClient.configuredClientID), calendar: SystemCalendar())
        #if DEBUG
        TestHooks.apply(to: &services)
        #endif
        return services
    }

    /// Creates the folder with file protection before anything is written to it.
    func prepareDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
    }
}
