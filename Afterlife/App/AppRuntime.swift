import Foundation

/// The one app model. Shortcuts and reminder buttons can start the app in the background with no
/// window, so they reach it here instead of through the interface.
@MainActor
enum AppRuntime {
    static let model = AppModel(services: .live(), screenTime: BuildCapabilities.screenTime())

    struct NotReady: LocalizedError {
        var errorDescription: String? { String(localized: "Afterlife can’t open your records right now. Unlock your phone and try again.") }
    }

    /// The model with real records loaded, or an error the shortcut can show.
    static func ready() async throws -> AppModel {
        await model.start()
        guard model.phase == .ready else { throw NotReady() }
        // A shortcut is about real life, so it never writes into the sample.
        if model.isSample { await model.exitSample() }
        return model
    }
}
