#if DEBUG
import Foundation

/// Launch options for UI tests. Compiled out of Release, and always pointed at a separate
/// folder so a test can never open the person's real records.
enum TestHooks {
    static let environment = ProcessInfo.processInfo.environment
    static var isActive: Bool { environment["AFTERLIFE_TEST_STORE"] != nil }
    static var fixture: String? { environment["AFTERLIFE_FIXTURE"] }
    static var tab: AppTab? { environment["AFTERLIFE_TAB"].flatMap(AppTab.init(rawValue:)) }

    static func apply(to services: inout Services) {
        if environment["XCTestConfigurationFilePath"] != nil {
            // Unit tests launch the app as their host. It must not open anyone's records.
            services.directory = URL.temporaryDirectory.appending(path: "AfterlifeTestHost")
            services.notifications = SilentNotifications()
            services.widget = NoWidget()
            services.school = NoSchool()
            services.calendar = NoCalendar()
        }
        guard let name = environment["AFTERLIFE_TEST_STORE"] else { return }
        let safe = name.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        services.directory = URL.applicationSupportDirectory.appending(path: "AfterlifeTests-\(safe)")
        if environment["AFTERLIFE_RESET"] == "1" { try? FileManager.default.removeItem(at: services.directory) }
        services.seed = { 42 }
        // Tests never sign in to anything or read a real calendar.
        services.school = NoSchool()
        services.calendar = NoCalendar()
        if environment["AFTERLIFE_WIDGET"] != "system" { services.widget = NoWidget() }
        if environment["AFTERLIFE_NOTIFICATIONS"] != "system" { services.notifications = SilentNotifications() }
        let rate = environment["AFTERLIFE_CLOCK_RATE"].flatMap(Double.init) ?? 1
        guard let start = environment["AFTERLIFE_CLOCK_START"].flatMap({ try? Date($0, strategy: .iso8601) }) else { return }
        let zone = environment["AFTERLIFE_TIME_ZONE"].flatMap(TimeZone.init(identifier:)) ?? .current
        let origin = AppClock.system.read()
        services.clock = AppClock(read: {
            let passed = (AppClock.system.read().monotonic - origin.monotonic) * rate
            let ms = ((start.timeIntervalSinceReferenceDate + passed) * 1000).rounded() / 1000
            // Restarts at the given time on every launch, so a relaunch test passes a later start.
            return ClockReading(wall: Date(timeIntervalSinceReferenceDate: ms), monotonic: start.timeIntervalSinceReferenceDate + passed)
        }, timeZone: { zone })
    }
}

struct SilentNotifications: NotificationClient {
    func permission() async -> ReminderPermission { .notAsked }
    func request() async -> Bool { false }
    func pending() async -> [PendingReminder] { [] }
    func add(_ reminder: PlannedReminder) async {}
    func remove(_ ids: [String]) async {}
    func removeAll() async {}
}
#endif
