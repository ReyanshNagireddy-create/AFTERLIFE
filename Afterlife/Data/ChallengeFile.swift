import Foundation

/// A small shareable invitation. It holds a title, an optional activity and two dates, and
/// nothing about the person who sent it.
struct ChallengeFile: Codable, Equatable, Sendable {
    var schema = 1
    var title: String
    var activity: String?
    var firstDay: String
    var lastDay: String

    static let maxBytes = 8 * 1024
    static let maxTitle = 80
    static let maxActivity = 120
    static let maxDays = 366

    enum Failure: Error, Equatable { case tooLarge, unreadable, newerVersion, badTitle, badActivity, badDates, ended }

    init(_ challenge: Challenge) {
        title = String(challenge.title.prefix(Self.maxTitle))
        activity = challenge.activity.isEmpty ? nil : String(challenge.activity.prefix(Self.maxActivity))
        firstDay = challenge.firstDay.isoString
        lastDay = challenge.lastDay.isoString
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try encoder.encode(self)
    }

    /// Reads an untrusted file. Text is only ever shown as plain text: links are not detected,
    /// followed or made tappable.
    static func read(_ data: Data, today: LocalDay, now: Date) throws -> Challenge {
        guard data.count <= maxBytes else { throw Failure.tooLarge }
        guard let file = try? JSONDecoder().decode(ChallengeFile.self, from: data) else { throw Failure.unreadable }
        guard file.schema == 1 else { throw file.schema > 1 ? Failure.newerVersion : Failure.unreadable }
        func isClean(_ text: String) -> Bool {
            !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl }
        }
        let title = file.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...maxTitle).contains(title.count), isClean(title) else { throw Failure.badTitle }
        let activity = (file.activity ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard activity.count <= maxActivity, isClean(activity) else { throw Failure.badActivity }
        guard let first = LocalDay(isoString: file.firstDay), let last = LocalDay(isoString: file.lastDay),
              first <= last, last - first < maxDays else { throw Failure.badDates }
        guard last >= today else { throw Failure.ended }
        return Challenge(createdAt: now, modifiedAt: now, title: title, activity: activity, firstDay: first, lastDay: last, isInvitation: true)
    }
}
