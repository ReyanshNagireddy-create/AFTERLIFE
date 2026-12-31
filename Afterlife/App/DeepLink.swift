import Foundation

/// Every address that can open a screen. Unknown or malformed links are ignored.
enum DeepLink: Equatable, Sendable {
    case today(minutes: Int?)
    case session(UUID)
    case plan
    case experiment(UUID)
    case recap(LocalDay)
    case capsule(UUID)

    static let scheme = WidgetSnapshot.scheme

    init?(_ url: URL) {
        guard url.scheme?.lowercased() == Self.scheme, let host = url.host()?.lowercased() else { return nil }
        let value = url.pathComponents.dropFirst().first
        switch host {
        case "today":
            let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "minutes" }?.value
            self = .today(minutes: raw.flatMap(Int.init).flatMap { (1...180).contains($0) ? $0 : nil })
        case "plan": self = .plan
        case "session": guard let id = value.flatMap(UUID.init(uuidString:)) else { return nil }; self = .session(id)
        case "experiment": guard let id = value.flatMap(UUID.init(uuidString:)) else { return nil }; self = .experiment(id)
        case "capsule": guard let id = value.flatMap(UUID.init(uuidString:)) else { return nil }; self = .capsule(id)
        case "recap":
            guard let number = value.flatMap(Int.init), abs(number) < 1_000_000 else { return nil }
            self = .recap(LocalDay(number: number))
        default: return nil
        }
    }

    var url: URL {
        let text = switch self {
        case .today(let minutes): minutes.map { "today?minutes=\($0)" } ?? "today"
        case .plan: "plan"
        case .session(let id): "session/\(id.uuidString)"
        case .experiment(let id): "experiment/\(id.uuidString)"
        case .recap(let day): "recap/\(day.number)"
        case .capsule(let id): "capsule/\(id.uuidString)"
        }
        return URL(string: "\(Self.scheme)://\(text)") ?? URL(filePath: "/")
    }
}

enum AppTab: String, CaseIterable, Sendable { case today, insights, future, experiments, memories }
