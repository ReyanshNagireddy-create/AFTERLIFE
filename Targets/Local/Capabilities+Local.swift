import Foundation

/// AfterlifeLocal ships without restricted capabilities.
@MainActor enum BuildCapabilities {
    static func screenTime() -> any ScreenTimeClient { NoScreenTime() }
    static func widget() -> any WidgetClient { NoWidget() }
}
