import DeviceActivity
import FamilyControls
import SwiftUI
import WidgetKit
import _DeviceActivity_SwiftUI

/// AfterlifeConnected adds the Screen Time report and the widget.
@MainActor enum BuildCapabilities {
    static func screenTime() -> any ScreenTimeClient { FamilyScreenTime() }
    static func widget() -> any WidgetClient { GroupWidget() }
}

/// Asks for individual Screen Time access and hosts Apple's report. The chosen apps are opaque
/// tokens: the app can pass them back to iOS but can't tell which apps they stand for.
@MainActor @Observable
final class FamilyScreenTime: ScreenTimeClient {
    private(set) var status = ScreenTimeStatus.notAsked
    private var selection: FamilyActivitySelection
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var wasDeclined = false

    init(file: URL = URL.applicationSupportDirectory.appending(path: "ScreenTimeScope.json")) {
        self.file = file
        selection = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) } ?? FamilyActivitySelection()
    }

    var hasScope: Bool { !(selection.applicationTokens.isEmpty && selection.categoryTokens.isEmpty && selection.webDomainTokens.isEmpty) }

    func refresh() {
        switch AuthorizationCenter.shared.authorizationStatus {
        case .approved: status = .approved
        case .denied: status = .denied; forget()
        case .notDetermined:
            // Access was removed in Settings, so the old choices have no purpose.
            if status == .approved { forget() }
            if case .failed = status {} else { status = wasDeclined ? .denied : .notAsked }
        @unknown default: status = .failed(String(localized: "This version of iOS answered in a way Afterlife doesn’t know yet."))
        }
    }

    func connect() async {
        guard status != .denied else { return }
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            status = .approved
        } catch FamilyControlsError.authorizationCanceled {
            wasDeclined = true
            status = .denied
        } catch {
            status = .failed(Self.explain(error))
        }
    }

    /// Withdraws only this app's own access. Limits and restrictions set elsewhere are not touched.
    func disconnect() {
        forget()
        wasDeclined = false
        status = .notAsked
        // iOS replies on its own queue, so this closure must not belong to the main actor.
        AuthorizationCenter.shared.revokeAuthorization { @Sendable _ in }
    }

    private func forget() {
        selection = FamilyActivitySelection()
        try? FileManager.default.removeItem(at: file)
    }

    private func save(_ new: FamilyActivitySelection) {
        selection = new
        guard let data = try? JSONEncoder().encode(new) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtection])
        var url = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    private static func explain(_ error: Error) -> String {
        switch error as? FamilyControlsError {
        case .restricted: String(localized: "This phone’s restrictions don’t allow it.")
        case .invalidAccountType: String(localized: "Sign in to iCloud on this phone first.")
        case .networkError: String(localized: "Connect to the internet and try again. iOS checks your Apple Account.")
        case .authenticationMethodUnavailable: String(localized: "Set a passcode on this phone first.")
        case .authorizationConflict: String(localized: "Another app already manages this for your family.")
        default: String(localized: "iOS didn’t allow it on this phone.")
        }
    }

    func report(days: Int) -> AnyView? {
        guard status == .approved, hasScope else { return nil }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1 - max(1, days), to: .now) ?? .now)
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)) ?? .now
        let filter = DeviceActivityFilter(segment: .daily(during: DateInterval(start: start, end: end)), users: .all, devices: .init([.iPhone]),
                                          applications: selection.applicationTokens, categories: selection.categoryTokens, webDomains: selection.webDomainTokens)
        return AnyView(DeviceActivityReport(.init(days == 1 ? "today" : "pastWeek"), filter: filter))
    }

    func scopePicker(isPresented: Binding<Bool>) -> AnyView {
        AnyView(Color.clear.familyActivityPicker(isPresented: isPresented, selection: Binding(get: { self.selection }, set: { self.save($0) })))
    }
}

/// Writes the small widget snapshot to the App Group and asks WidgetKit to redraw.
struct GroupWidget: WidgetClient {
    private var url: URL? { WidgetSnapshot.location(group: WidgetSnapshot.groupIdentifier) }
    var isAvailable: Bool { url != nil }

    func publish(_ snapshot: WidgetSnapshot) {
        guard let url, let data = try? JSONEncoder().encode(snapshot) else { return }
        // Skip a redraw when nothing the widget shows has changed.
        if var old = WidgetSnapshot.read(from: url) {
            old.updatedAt = snapshot.updatedAt
            if old == snapshot { return }
        }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        WidgetCenter.shared.reloadAllTimelines()
    }

    func clear() {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
