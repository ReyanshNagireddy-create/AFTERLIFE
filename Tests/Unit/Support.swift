import Foundation
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

/// A clock the test moves by hand. Wall and steady time can be changed separately.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var wall: Date
    private var steady = 1_000.0
    private var zone: TimeZone

    init(_ day: LocalDay = LocalDay(year: 2026, month: 3, day: 4), minute: Int = 15 * 60, zone: String = "America/New_York") {
        self.zone = TimeZone(identifier: zone)!
        wall = day.date(minuteOfDay: minute, in: self.zone)
    }

    var clock: AppClock {
        AppClock(read: { self.lock.withLock { ClockReading(wall: self.wall, monotonic: self.steady) } }, timeZone: { self.lock.withLock { self.zone } })
    }
    var now: ClockReading { clock.read() }

    func advance(_ seconds: Double) { lock.withLock { wall += seconds; steady += seconds } }
    func changeWall(by seconds: Double) { lock.withLock { wall += seconds } }
    func restartPhone(after seconds: Double) { lock.withLock { wall += seconds; steady = 5 } }
    func travel(to identifier: String) { lock.withLock { zone = TimeZone(identifier: identifier)! } }
    func move(to day: LocalDay, minute: Int) {
        lock.withLock { let next = day.date(minuteOfDay: minute, in: zone); steady += max(0, next.timeIntervalSince(wall)); wall = next }
    }
}

let newYork = TimeZone(identifier: "America/New_York")!
let fixtureDay = LocalDay(year: 2026, month: 3, day: 4)

func activity(_ title: String = "Photograph a reflection", id: String? = "catalog.create.reflection", minutes: Int = 15, area: Area = .create, goal: UUID? = nil) -> ActivitySnapshot {
    ActivitySnapshot(activityID: id, title: title, minutes: minutes, area: area, goalID: goal)
}

/// A confirmed session on a chosen day.
func logged(_ title: String = "Photograph a reflection", id: String? = "catalog.create.reflection", day: LocalDay, minute: Int = 16 * 60, minutes: Int = 15,
            area: Area = .create, goal: UUID? = nil, outcome: Outcome = .done, rating: WorthRating? = .yes, zone: TimeZone = newYork) -> SessionRecord {
    let start = day.date(minuteOfDay: minute, in: zone)
    var session = SessionRecord(createdAt: start, modifiedAt: start, activity: activity(title, id: id, minutes: minutes, area: area, goal: goal),
                                startedAt: start, timeZoneID: zone.identifier, day: day, dayPart: DayPart(start, in: zone), plannedSeconds: minutes * 60)
    session.status = .awaitingReview
    session.endedAt = start.addingTimeInterval(Double(minutes * 60))
    return SessionEngine.confirm(session, outcome: outcome, seconds: minutes * 60, rating: rating, note: "")
}

func scratchFolder(_ name: String = #function) -> URL {
    URL.temporaryDirectory.appending(path: "AfterlifeUnit-\(UUID().uuidString)")
}

/// Records what would be scheduled without touching the system.
actor FakeNotifications: NotificationClient {
    var state: ReminderPermission
    var scheduled: [String: PlannedReminder] = [:]
    var adds = 0
    init(_ state: ReminderPermission = .allowed) { self.state = state }
    func set(_ new: ReminderPermission) { state = new }
    func permission() -> ReminderPermission { state }
    func request() -> Bool { if state == .notAsked { state = .allowed }; return state == .allowed }
    func pending() -> [PendingReminder] { scheduled.values.map { PendingReminder(id: $0.id, fire: $0.fire, title: $0.title) } }
    func add(_ reminder: PlannedReminder) { adds += 1; scheduled[reminder.id] = reminder }
    func remove(_ ids: [String]) { for id in ids { scheduled[id] = nil } }
    func removeAll() { scheduled = [:] }
}

final class SpyWidget: WidgetClient, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: WidgetSnapshot?
    var isAvailable: Bool { true }
    var snapshot: WidgetSnapshot? { lock.withLock { stored } }
    func publish(_ snapshot: WidgetSnapshot) { lock.withLock { stored = snapshot } }
    func clear() { lock.withLock { stored = nil } }
}

/// Wraps a real store and fails on request.
actor FragileStore: RecordStoring {
    struct Broken: Error {}
    let inner: RecordStore
    var failsApply = false
    var failsReplace = false
    init(_ inner: RecordStore) { self.inner = inner }
    func breakApply(_ value: Bool) { failsApply = value }
    func breakReplace(_ value: Bool) { failsReplace = value }
    func load() async throws -> LoadedWorkspace { try await inner.load() }
    func apply(_ changes: ChangeSet) async throws { if failsApply { throw Broken() }; try await inner.apply(changes) }
    func replaceAll(with workspace: Workspace) async throws { if failsReplace { throw Broken() }; try await inner.replaceAll(with: workspace) }
    func eraseAll() async throws { try await inner.eraseAll() }
}

@MainActor func makeModel(_ time: TestClock, folder: URL, notifications: any NotificationClient = FakeNotifications(.notAsked), widget: any WidgetClient = NoWidget(),
                          open: @escaping @Sendable (URL?) throws -> any RecordStoring = { try RecordStore.open(at: $0) }) async -> AppModel {
    let model = AppModel(services: Services(clock: time.clock, directory: folder, openStore: open, notifications: notifications, widget: widget, seed: { 42 }), screenTime: NoScreenTime())
    await model.start()
    return model
}
