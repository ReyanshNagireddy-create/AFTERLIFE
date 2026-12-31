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
        content.sound = reminder.kind == .session ? .default : nil
        content.threadIdentifier = reminder.kind.isProactive ? "reminders" : "timers"
        content.userInfo = ["link": reminder.link.absoluteString]
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.fire)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
    }

    func remove(_ ids: [String]) async { center.removePendingNotificationRequests(withIdentifiers: ids) }

    func removeAll() async {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }
}

/// Turns a tapped notification into a link the app already knows how to check.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    private let open: @MainActor @Sendable (URL) -> Void
    init(open: @escaping @MainActor @Sendable (URL) -> Void) { self.open = open }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let text = response.notification.request.content.userInfo["link"] as? String, let url = URL(string: text) else { return }
        await open(url)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // The timer is already on screen while the app is open.
        notification.request.identifier == ReminderPlanner.prefix + "session" ? [.sound] : [.banner]
    }
}
