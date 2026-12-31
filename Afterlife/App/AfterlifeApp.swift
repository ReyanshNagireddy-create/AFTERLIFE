import SwiftUI
import UserNotifications

@main
struct AfterlifeApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    private let notifications: NotificationRouter

    init() {
        let model = AppModel(services: .live(), screenTime: BuildCapabilities.screenTime())
        _model = State(initialValue: model)
        notifications = NotificationRouter { model.open($0) }
        // Set before launch finishes so a tap that starts the app is not lost.
        UNUserNotificationCenter.current().delegate = notifications
        ExportFolder.clear()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Palette.action)
                .preferredColorScheme(model.workspace.profile.appearance.colorScheme)
                .task { await model.start() }
                .onOpenURL { model.open($0) }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
                    Task { await model.becomeActive() }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: Task { await model.becomeActive() }
            case .background:
                Task {
                    // Finish saving before iOS suspends the app.
                    let task = UIApplication.shared.beginBackgroundTask()
                    await model.flush()
                    UIApplication.shared.endBackgroundTask(task)
                }
            default: break
            }
        }
    }
}

extension Appearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
