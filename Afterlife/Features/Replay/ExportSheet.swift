import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Choose what to leave out, look at it, then share it. Nothing is written until Share is tapped.
struct ExportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var range: DayRange
    var zone: TimeZone
    @State private var options = ExportOptions()
    @State private var isAll = false
    @State private var removed: Set<UUID> = []

    var body: some View {
        let all = Ledger.rows(model.workspace, range: isAll ? nil : range), rows = all.filter { !removed.contains($0.id) }
        let csv = AttentionCSV.make(rows, options: options), leftOut = all.count - rows.count
        let report = ReportEngine.make(model.workspace, range: range, zone: zone, now: model.clock.read())
        NavigationStack {
            JournalForm {
                Section {
                    Toggle("Reasons for plans", isOn: $options.includesReasons)
                    Toggle("App names you typed", isOn: $options.includesAppNames)
                    Toggle("Assignment titles", isOn: $options.includesSchoolNames).accessibilityIdentifier("includeSchool")
                    Toggle("Every week, not only this one", isOn: $isAll)
                } header: { Text("What to include") } footer: { Text("Anything left out is blank in the file. Screen Time numbers are never here, because iOS doesn’t give them to Afterlife.") }
                Section("Preview") {
                    ScrollView(.horizontal) { Text(csv.split(separator: "\r\n").prefix(8).joined(separator: "\n")).font(.system(.caption2, design: .monospaced)).fixedSize().padding(.vertical, 4) }.accessibilityLabel("The first rows of the file")
                    NavigationLink { RecordPicker(rows: all, options: options, removed: $removed) } label: {
                        LabeledContent("Choose records") { Text(leftOut == 0 ? Phrase.records(all.count) : String(localized: "\(rows.count) of \(all.count)")) }
                    }
                    .accessibilityIdentifier("chooseRecords")
                }
                Section {
                    ShareLink(item: TextFile(name: "Afterlife records.csv", text: csv), preview: SharePreview(Text("Afterlife records"))) { Label("Share as a spreadsheet", systemImage: "tablecells") }.accessibilityIdentifier("shareCSV")
                    ShareLink(item: PDFFile(name: "Afterlife week.pdf") { [options] in ReportPDF.make(report, rows: rows, leftOut: leftOut, options: options) }, preview: SharePreview(Text("Afterlife week"))) { Label("Share as a PDF", systemImage: "doc.richtext") }.accessibilityIdentifier("sharePDF")
                } footer: { Text("Once shared, the copy is out of Afterlife’s hands.") }
            }
            .journalList().navigationTitle("Export").navigationBarTitleDisplayMode(.inline).toolbar { CloseButton() }
        }
    }
}

/// Every record that would be in the file, as it would read there. A tap leaves one out.
private struct RecordPicker: View {
    var rows: [LedgerRow]
    var options: ExportOptions
    @Binding var removed: Set<UUID>

    var body: some View {
        let days = Dictionary(grouping: rows) { LocalDay($0.at, in: TimeZone(identifier: $0.zoneID) ?? .current) }
        JournalList {
            ForEach(days.keys.sorted(by: >), id: \.self) { day in
                Section(Phrase.fullDate(day)) { ForEach(days[day] ?? []) { line($0) } }
            }
        }
        .journalList().navigationTitle("Choose records").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                let isWhole = rows.allSatisfy { !removed.contains($0.id) }
                Button(isWhole ? "Leave out all" : "Include all") { if isWhole { removed.formUnion(rows.map(\.id)) } else { removed.subtract(rows.map(\.id)) } }
            }
        }
    }

    private func line(_ row: LedgerRow) -> some View {
        let isIn = !removed.contains(row.id), label = row.label(options)
        return Button { if isIn { removed.insert(row.id) } else { removed.remove(row.id) } } label: {
            HStack(spacing: 12) {
                Image(systemName: isIn ? "checkmark.circle.fill" : "circle").foregroundStyle(isIn ? Palette.action : Palette.secondary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.kind.title).foregroundStyle(isIn ? Palette.ink : Palette.secondary)
                    if !label.isEmpty { Text(label).font(.subheadline).foregroundStyle(Palette.secondary) }
                }
                Spacer(minLength: 8)
                Text(Phrase.moment(row.at, row.precision, zone: TimeZone(identifier: row.zoneID) ?? .current, isEstimate: row.source == .automation)).font(.time(.subheadline)).foregroundStyle(Palette.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(isIn ? .isSelected : []).accessibilityIdentifier("exportRecord")
    }
}

struct PDFFile: Transferable {
    var name: String
    /// Drawn when it's shared, not each time a switch is flipped.
    var data: @Sendable () -> Data
    static var transferRepresentation: some TransferRepresentation { DataRepresentation(exportedContentType: .pdf) { $0.data() }.suggestedFileName { $0.name } }
}

/// The same numbers on paper: each with its meaning and how many records it stands on.
enum ReportPDF {
    static func make(_ report: AttentionReport, rows: [LedgerRow], leftOut: Int = 0, options: ExportOptions) -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792), left: CGFloat = 54, width = page.width - 108
        let ink = UIColor(hex: 0x101827), soft = UIColor(hex: 0x4C5975), line = UIColor(hex: 0xD3DAEA)
        let format = UIGraphicsPDFRendererFormat()
        // No author, and no phone name.
        format.documentInfo = [kCGPDFContextTitle as String: String(localized: "Afterlife week"), kCGPDFContextCreator as String: "Afterlife"]
        return UIGraphicsPDFRenderer(bounds: page, format: format).pdfData { context in
            var y: CGFloat = 0
            func begin() { context.beginPage(); y = 54 }
            func height(_ text: String, _ font: UIFont, _ width: CGFloat) -> CGFloat { ceil((text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil).height) }
            func room(_ needed: CGFloat) { if y + needed > page.height - 54 { begin() } }
            func write(_ text: String, _ font: UIFont, _ color: UIColor, gap: CGFloat) {
                let tall = height(text, font, width); room(tall)
                (text as NSString).draw(with: CGRect(x: left, y: y, width: width, height: tall), options: .usesLineFragmentOrigin, attributes: [.font: font, .foregroundColor: color], context: nil); y += tall + gap
            }
            begin()
            write(report.headline, .systemFont(ofSize: 22, weight: .semibold), ink, gap: 6)
            write("\(Phrase.range(report.range)), \(report.zone.identifier)", .systemFont(ofSize: 11), soft, gap: 4)
            write(String(localized: "Made on this phone from records Afterlife kept itself. Values marked ≈ use signals and are close, not exact. Nothing here shows that one thing caused another."), .systemFont(ofSize: 10), soft, gap: 20)
            let numbers = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), small = UIFont.systemFont(ofSize: 9)
            for section in ReportSection.allCases {
                let metrics = report.metrics(section)
                room(70)
                write(section.title, .systemFont(ofSize: 14, weight: .semibold), ink, gap: 8)
                for metric in metrics {
                    let note = "\(metric.definition) \(metric.base) \(metric.baseName)." + (metric.excluded.isEmpty ? "" : " " + String(localized: "Left out: \(metric.excluded.formatted(.list(type: .and, width: .narrow)))."))
                    let tall = 15 + height(note, small, width - 130) + 8; room(tall)
                    (metric.title as NSString).draw(at: CGPoint(x: left, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: ink])
                    let value = metric.text ?? String(localized: "Not enough"), wide = (value as NSString).size(withAttributes: [.font: numbers]).width
                    (value as NSString).draw(at: CGPoint(x: left + width - wide, y: y), withAttributes: [.font: numbers, .foregroundColor: ink])
                    (note as NSString).draw(with: CGRect(x: left, y: y + 15, width: width - 130, height: tall), options: .usesLineFragmentOrigin, attributes: [.font: small, .foregroundColor: soft], context: nil)
                    y += tall
                    line.setFill(); context.fill(CGRect(x: left, y: y - 4, width: width, height: 0.5))
                }
                y += 14
            }
            begin()
            write(String(localized: "Records"), .systemFont(ofSize: 14, weight: .semibold), ink, gap: 8)
            if leftOut > 0 { write(String(localized: "Records left out before sharing: \(leftOut). The numbers above still count them."), small, soft, gap: 8) }
            for row in rows.reversed() {
                let zone = TimeZone(identifier: row.zoneID) ?? .gmt, label = row.label(options)
                let text = [Phrase.shortDate(LocalDay(row.at, in: zone)), Phrase.moment(row.at, row.precision, zone: zone, isEstimate: row.source == .automation), row.kind.title, label, row.source.title].filter { !$0.isEmpty }.joined(separator: "   ")
                write(text, .monospacedDigitSystemFont(ofSize: 9, weight: .regular), ink, gap: 3)
            }
        }
    }
}
