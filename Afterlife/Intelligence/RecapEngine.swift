import Foundation

enum RecapPage: Equatable, Sendable {
    case horizon(moments: Int, seconds: Int)
    case returned(title: String, times: Int, seconds: Int)
    case highlight(title: String, note: String, memoryID: UUID?, assetID: UUID?)
    /// `shareable` leaves out anything the person wrote themselves.
    case observation(String, shareable: String)
    case intention(String)

    var id: String {
        switch self {
        case .horizon: "horizon"
        case .returned: "returned"
        case .highlight: "highlight"
        case .observation: "observation"
        case .intention: "intention"
        }
    }
}

enum RecapSpan: String, Sendable, CaseIterable, Identifiable {
    case week, month, year
    var id: String { rawValue }

    func range(containing day: LocalDay, weekStart: Weekday) -> DayRange {
        switch self {
        case .week: DayRange.week(containing: day, startingOn: weekStart)
        case .month: DayRange(day.monthStart, day.monthStart.addingMonths(1) - 1)
        case .year: DayRange(day.yearStart, LocalDay(year: day.components.year, month: 12, day: 31))
        }
    }
}

struct Recap: Equatable, Sendable, Identifiable {
    var span: RecapSpan
    var range: DayRange
    var pages: [RecapPage]
    var areas: [Area]
    var id: String { span.rawValue + String(range.first.number) }
}

/// Builds a recap from real records only. The same records always give the same recap.
enum RecapEngine {
    static func make(_ workspace: Workspace, span: RecapSpan, range: DayRange) -> Recap? {
        let moments = workspace.moments(in: range)
        let memories = workspace.memories.filter { range.contains($0.day) }.sorted { $0.createdAt < $1.createdAt }
        guard !moments.isEmpty || !memories.isEmpty else { return nil }
        let seconds = moments.reduce(0) { $0 + $1.credit }
        let note = span == .week ? workspace.weekNotes.first { $0.weekStart == range.first } : nil
        let opening = RecapPage.horizon(moments: moments.count, seconds: seconds)
        func recap(_ pages: [RecapPage]) -> Recap {
            Recap(span: span, range: range, pages: pages, areas: moments.map(\.activity.area))
        }

        // One record is one honest page.
        if moments.count + memories.count == 1 {
            if let only = moments.first {
                return recap([.returned(title: only.activity.title, times: 1, seconds: only.credit)])
            }
            return recap([highlight(memories[0])])
        }

        var pages = [opening]
        if let top = InsightsEngine.mostRepeated(moments) {
            pages.append(.returned(title: top[0].activity.title, times: top.count, seconds: total(top)))
        }
        if let chosen = workspace.memories[id: note?.highlightMemoryID], range.contains(chosen.day) {
            pages.append(highlight(chosen))
        } else if let text = note?.highlightText, !text.isEmpty {
            pages.append(.highlight(title: text, note: "", memoryID: nil, assetID: nil))
        } else if let memory = memories.first(where: { $0.assetID != nil }) ?? memories.first {
            pages.append(highlight(memory))
        } else if let longest = moments.max(by: { $0.credit < $1.credit }) {
            pages.append(.highlight(title: String(localized: "\(Phrase.duration(longest.credit)) of “\(longest.activity.title)”"), note: "", memoryID: nil, assetID: nil))
        }
        pages.append(observation(workspace, range: range, moments: moments))
        if span == .week { pages.append(.intention(note?.intention ?? "")) }
        return recap(pages)
    }

    private static func highlight(_ memory: Memory) -> RecapPage {
        .highlight(title: memory.title, note: memory.note, memoryID: memory.id, assetID: memory.assetID)
    }

    private static func total(_ sessions: [SessionRecord]) -> Int { sessions.reduce(0) { $0 + $1.credit } }

    private static func observation(_ workspace: Workspace, range: DayRange, moments: [SessionRecord]) -> RecapPage {
        let recorded = workspace.observations.filter { $0.value != nil && range.contains($0.day) }
        if let latest = recorded.max(by: { $0.day < $1.day }), let experiment = workspace.experiments[id: latest.experimentID] {
            let count = recorded.filter { $0.experimentID == experiment.id }.count
            return .observation(String(localized: "You recorded \(Phrase.days(count)) for “\(experiment.question)”"),
                                shareable: String(localized: "You recorded \(Phrase.days(count)) of a personal experiment."))
        }
        let rated = moments.filter { $0.rating != nil }
        if !rated.isEmpty {
            let worth = rated.filter { $0.rating == .yes }.count
            let text = String(localized: "\(worth) of the \(rated.count) moments you rated felt worth your time.")
            return .observation(text, shareable: text)
        }
        let days = Set(moments.map(\.day)).count
        let text = String(localized: "Your moments were spread across \(Phrase.days(days)).")
        return .observation(text, shareable: text)
    }
}
