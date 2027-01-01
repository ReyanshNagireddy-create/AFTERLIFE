import SwiftUI

/// Every record of the week in plain rows, newest first. What the pictures and numbers are made of.
struct LedgerPage: View {
    @Environment(AppModel.self) private var model
    var range: DayRange
    var zone: TimeZone
    @State private var words = ""
    @State private var opened: LedgerRow?

    var body: some View {
        let rows = Ledger.rows(model.workspace, range: range).filter(matches)
        let days = Dictionary(grouping: rows) { LocalDay($0.at, in: TimeZone(identifier: $0.zoneID) ?? zone) }
        JournalList {
            Section { HStack { Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondary).accessibilityHidden(true); TextField("Search records", text: $words).submitLabel(.search).autocorrectionDisabled().accessibilityIdentifier("searchRecords") } }
            if rows.isEmpty { Section { EmptyNote(title: words.isEmpty ? "No records this week" : "No matches", message: words.isEmpty ? "Plans, signals and schoolwork show up here as they happen." : "Try a reason, a class or a kind of event.") } }
            ForEach(days.keys.sorted(by: >), id: \.self) { day in
                Section(Phrase.mediumDate(day)) {
                    ForEach(days[day] ?? []) { row in
                        Button { opened = row } label: {
                            AdaptiveRow(alignment: .firstTextBaseline) {
                                Text(Phrase.moment(row.at, row.precision, zone: TimeZone(identifier: row.zoneID) ?? zone, isEstimate: row.source == .automation)).font(.time(.subheadline)).foregroundStyle(Palette.secondary).frame(minWidth: 104, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) { Text(row.kind.title).foregroundStyle(Palette.ink); if !row.shownTitle.isEmpty { Text(row.shownTitle).font(.subheadline).foregroundStyle(Palette.secondary) } }
                                Spacer(minLength: 0)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .sheet(item: $opened) { RecordDetail(row: $0).foregroundStyle(Palette.ink).presentationBackground(Palette.canvas).preferredColorScheme(.dark).presentationDetents([.medium, .large]) }
    }

    private func matches(_ row: LedgerRow) -> Bool {
        let query = words.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return true }
        return [row.kind.title, row.shownTitle, row.source.title].contains { $0.localizedStandardContains(query) }
    }
}

extension LedgerRow { var shownTitle: String { schoolTitle ?? title } }

private struct RecordDetail: View {
    @Environment(AppModel.self) private var model
    var row: LedgerRow
    var body: some View {
        let zone = TimeZone(identifier: row.zoneID) ?? .current
        NavigationStack {
            JournalList {
                Section {
                    LabeledContent("Happened") { Text("\(Phrase.fullDate(LocalDay(row.at, in: zone))), \(Phrase.moment(row.at, row.precision, zone: zone, isEstimate: row.source == .automation)) \(Phrase.zoneName(zone, at: row.at))") }
                    LabeledContent("Written down") { Text(row.recordedAt.formatted(date: .abbreviated, time: .standard)) }
                    LabeledContent("Source") { Text(row.source.title) }
                    LabeledContent("How exact") { Text(row.precision.title) }
                    if let give = row.uncertainty { LabeledContent("Could be off by") { Text(Phrase.spokenLength(give)) } }
                    if !row.shownTitle.isEmpty { LabeledContent("About") { Text(row.shownTitle) } }
                    if let value = row.value, row.kind == .planStarted || row.kind == .planExtended { LabeledContent("Length") { Text(Phrase.clockLength(value)).font(.time(.body)) } }
                }
                if let task = row.taskID, model.workspace.tasks[id: task]?.plannedStart != nil { Section { NavigationLink("What happened around the start") { StoryView(taskID: task) } } }
            }
            .journalList().navigationTitle(row.kind.title).navigationBarTitleDisplayMode(.inline).toolbar { CloseButton() }
        }
    }
}

extension TimePrecision {
    var title: String {
        switch self {
        case .second: String(localized: "To the second")
        case .minute: String(localized: "To the minute")
        case .day: String(localized: "The day only")
        case .unknown: String(localized: "Unknown")
        }
    }
}
