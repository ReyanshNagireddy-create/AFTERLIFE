import Foundation
import UserNotifications

enum ReminderPermission: Sendable { case notAsked, allowed, denied }

protocol NotificationClient: Sendable {
    func permission() async -> ReminderPermission
    func request() async -> Bool
    func pending() async -> [PendingReminder]
    func add(_ reminder: PlannedReminder) async
    func remove(_ ids: [String]) async
    func removeAll() async
    /// Reminders still sitting in Notification Center. The only proof the app gets that one arrived.
    func delivered() async -> [DeliveredReminder]
    func clearDelivered(_ ids: [String]) async
}

extension NotificationClient {
    func delivered() async -> [DeliveredReminder] { [] }
    func clearDelivered(_ ids: [String]) async {}

    /// Shows what a real one looks like. It belongs to no plan, so its buttons change nothing.
    func sendTest(settings: AttentionSettings, after seconds: Double = 5) async {
        await add(PlannedReminder(id: "test.intent", kind: .intent, fire: .now.addingTimeInterval(seconds), title: String(localized: "Your 5 minutes are up. All done?"),
                                  body: String(localized: "This is only a test."), link: DeepLink.today(minutes: nil).url,
                                  sound: settings.cue == .bell ? .bell : settings.cue == .systemSound ? .system : .none, planID: UUID(), revision: 0))
    }
}

struct DeliveredReminder: Equatable, Sendable {
    var id: String
    var at: Date
}

struct PendingReminder: Equatable, Sendable {
    var id: String
    var fire: Date?
    var title: String
}

/// Brings the system's schedule in line with the plan. Running it twice changes nothing.
enum ReminderScheduler {
    static func reconcile(_ planned: [PlannedReminder], with client: any NotificationClient) async {
        guard await client.permission() == .allowed else {
            await client.removeAll()
            return
        }
        let pending = await client.pending().filter { $0.id.hasPrefix(ReminderPlanner.prefix) }
        let wanted = Set(planned.map(\.id))
        let obsolete = pending.map(\.id).filter { !wanted.contains($0) }
        if !obsolete.isEmpty { await client.remove(obsolete) }
        for reminder in planned {
            if let same = pending.first(where: { $0.id == reminder.id }), same.title == reminder.title,
               let fire = same.fire, abs(fire.timeIntervalSince(reminder.fire)) < 2 { continue }
            // Adding with an existing identifier replaces it, so there is never a second copy.
            await client.add(reminder)
        }
    }
}

struct SystemNotifications: NotificationClient {
    private var center: UNUserNotificationCenter { .current() }

    func permission() async -> ReminderPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: .allowed
        case .denied: .denied
        default: .notAsked
        }
    }

    func request() async -> Bool { (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false }

    func pending() async -> [PendingReminder] {
        await center.pendingNotificationRequests().map { request in
            PendingReminder(id: request.identifier, fire: (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate(), title: request.content.title)
        }
    }

    func add(_ reminder: PlannedReminder) async {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = switch reminder.sound {
        case .none: nil
        case .system: .default
        case .bell: UNNotificationSound(named: UNNotificationSoundName(BellSound.fileName))
        }
        content.threadIdentifier = reminder.kind.isProactive ? "reminders" : "timers"
        content.userInfo = ["link": reminder.link.absoluteString]
        if let plan = reminder.planID {
            content.categoryIdentifier = IntentReminder.category
            content.userInfo[IntentReminder.planKey] = plan.uuidString
            content.userInfo[IntentReminder.revisionKey] = reminder.revision
        }
        var parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.fire)
        // A deadline is one exact moment, so it must not move if the phone changes time zone.
        if reminder.kind == .intent || reminder.kind == .session { parts.timeZone = Calendar.current.timeZone }
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
    }

    func remove(_ ids: [String]) async { center.removePendingNotificationRequests(withIdentifiers: ids) }

    func removeAll() async {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    func delivered() async -> [DeliveredReminder] {
        await center.deliveredNotifications().map { DeliveredReminder(id: $0.request.identifier, at: $0.date) }
    }

    func clearDelivered(_ ids: [String]) async { center.removeDeliveredNotifications(withIdentifiers: ids) }
}

/// The bell that ships with the app. Made by tools/make_bell.py.
enum BellSound { static let fileName = "Bell.wav" }

/// Names shared by the reminder and the code that answers it.
enum IntentReminder {
    static let category = "afterlife.intent", planKey = "plan", revisionKey = "revision"

    enum Action: String, CaseIterable, Sendable { case done = "DONE", extend = "EXTEND", end = "END" }

    static var categories: Set<UNNotificationCategory> {
        let actions = [
            UNNotificationAction(identifier: Action.done.rawValue, title: String(localized: "Done"), icon: UNNotificationActionIcon(systemImageName: "checkmark")),
            UNNotificationAction(identifier: Action.extend.rawValue, title: String(localized: "+5 min"), icon: UNNotificationActionIcon(systemImageName: "plus")),
            UNNotificationAction(identifier: Action.end.rawValue, title: String(localized: "End without feedback"), icon: UNNotificationActionIcon(systemImageName: "xmark"))
        ]
        return [UNNotificationCategory(identifier: category, actions: actions, intentIdentifiers: [],
                                       hiddenPreviewsBodyPlaceholder: String(localized: "Your time is up"), options: [])]
    }
}

/// Turns a tapped notification into a link the app already knows how to check.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    typealias Answer = @MainActor @Sendable (UUID, Int, IntentReminder.Action) async -> Void
    private let open: @MainActor @Sendable (URL) -> Void
    private let answer: Answer
    init(open: @escaping @MainActor @Sendable (URL) -> Void, answer: @escaping Answer) { self.open = open; self.answer = answer }

    // Both use a finish call, not `async`. The async forms finish on a background thread, and iOS then stops the app.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler finish: @escaping () -> Void) {
        let content = response.notification.request.content
        respond(to: response.actionIdentifier, plan: content.userInfo[IntentReminder.planKey] as? String, revision: content.userInfo[IntentReminder.revisionKey] as? Int, link: content.userInfo["link"] as? String, finish: finish)
    }

    func respond(to identifier: String, plan: String?, revision: Int?, link: String?, finish: @escaping () -> Void) {
        nonisolated(unsafe) let finish = finish
        Task { @MainActor in
            if let action = IntentReminder.Action(rawValue: identifier) {
                // iOS keeps the app awake until `finish`, so the answer is saved before then.
                if let plan = plan.flatMap(UUID.init(uuidString:)), let revision { await answer(plan, revision, action) }
            } else if let url = link.flatMap(URL.init(string:)) { open(url) }
            finish()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler finish: @escaping (UNNotificationPresentationOptions) -> Void) {
        // The timer is already on screen while the app is open.
        if notification.request.identifier == ReminderPlanner.prefix + "session" { return finish([.sound]) }
        finish(notification.request.content.categoryIdentifier == IntentReminder.category ? [.banner, .sound, .list] : [.banner])
    }
}
