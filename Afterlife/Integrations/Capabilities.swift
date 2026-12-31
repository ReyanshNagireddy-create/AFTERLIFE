import SwiftUI

enum ScreenTimeStatus: Equatable, Sendable {
    /// This build has no Screen Time support at all.
    case notInBuild
    case notAsked
    case approved
    case denied
    case failed(String)
}

/// The Screen Time boundary. The app can host a system-drawn report but never reads its numbers.
@MainActor protocol ScreenTimeClient: AnyObject {
    var status: ScreenTimeStatus { get }
    var hasScope: Bool { get }
    func refresh()
    func connect() async
    func disconnect()
    /// A system report for the range, or `nil` when there is nothing to host.
    func report(days: Int) -> AnyView?
    func scopePicker(isPresented: Binding<Bool>) -> AnyView
}

protocol WidgetClient: Sendable {
    var isAvailable: Bool { get }
    func publish(_ snapshot: WidgetSnapshot)
    func clear()
}

struct NoWidget: WidgetClient {
    var isAvailable: Bool { false }
    func publish(_ snapshot: WidgetSnapshot) {}
    func clear() {}
}

@MainActor final class NoScreenTime: ScreenTimeClient {
    var status: ScreenTimeStatus { .notInBuild }
    var hasScope: Bool { false }
    func refresh() {}
    func connect() async {}
    func disconnect() {}
    func report(days: Int) -> AnyView? { nil }
    func scopePicker(isPresented: Binding<Bool>) -> AnyView { AnyView(EmptyView()) }
}
