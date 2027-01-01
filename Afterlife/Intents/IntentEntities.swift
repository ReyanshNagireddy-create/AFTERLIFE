import AppIntents
import Foundation

/// A reason from the person's own list, in their order, with favorites first.
struct PurposeEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Reason"
    static let defaultQuery = PurposeQuery()
    var id: String
    var title: String
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", image: .init(systemName: PurposeOption.symbol(id)))
    }

    init(_ option: PurposeOption) { id = option.id; title = option.title }
}

struct PurposeQuery: EntityQuery {
    @MainActor func entities(for identifiers: [String]) async throws -> [PurposeEntity] {
        // A hidden reason still works in a shortcut that already uses it.
        try await AppRuntime.ready().attention.purposes.filter { identifiers.contains($0.id) }.map(PurposeEntity.init)
    }
    @MainActor func suggestedEntities() async throws -> [PurposeEntity] {
        try await AppRuntime.ready().attention.visiblePurposes.map(PurposeEntity.init)
    }
}

/// A length from the person's list. `0` means "Custom".
struct LengthEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Length"
    static let defaultQuery = LengthQuery()
    static let custom = 0
    var id: Int
    var displayRepresentation: DisplayRepresentation {
        id == Self.custom ? DisplayRepresentation(title: "Custom", image: .init(systemName: "slider.horizontal.3"))
            : DisplayRepresentation(title: "\(Phrase.minutes(id))", image: .init(systemName: "timer"))
    }
}

struct LengthQuery: EntityQuery {
    func entities(for identifiers: [Int]) async throws -> [LengthEntity] {
        identifiers.filter { $0 == LengthEntity.custom || AttentionSettings.durationRange.contains($0) }.map(LengthEntity.init)
    }
    @MainActor func suggestedEntities() async throws -> [LengthEntity] {
        try await AppRuntime.ready().attention.durations.map(LengthEntity.init) + [LengthEntity(id: LengthEntity.custom)]
    }
}

/// An app name the person typed. Afterlife doesn't know which app it stands for.
struct AliasEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "App name"
    static let defaultQuery = AliasQuery()
    var id: UUID
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct AliasQuery: EntityStringQuery {
    @MainActor func entities(for identifiers: [UUID]) async throws -> [AliasEntity] {
        try await AppRuntime.ready().workspace.aliases.filter { identifiers.contains($0.id) }.map { AliasEntity(id: $0.id, name: $0.name) }
    }
    @MainActor func suggestedEntities() async throws -> [AliasEntity] {
        try await AppRuntime.ready().workspace.aliases.map { AliasEntity(id: $0.id, name: $0.name) }
    }
    @MainActor func entities(matching string: String) async throws -> [AliasEntity] {
        try await suggestedEntities().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }
}

enum BusyChoice: String, AppEnum {
    case replace, keep
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "If a plan is running"
    static let caseDisplayRepresentations: [BusyChoice: DisplayRepresentation] = [
        .replace: DisplayRepresentation(title: "Replace it", image: .init(systemName: "arrow.triangle.2.circlepath")),
        .keep: DisplayRepresentation(title: "Keep it", image: .init(systemName: "checkmark"))
    ]
}
