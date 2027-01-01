import Foundation

/// One row of the searchable ledger. The report, the ledger and the export are all built from the
/// same records, so their totals agree.
struct LedgerRow: Identifiable, Equatable, Sendable {
    var id: UUID
    var at: Date
    var recordedAt: Date
    var zoneID: String
    var kind: EventKind
    var source: EventSource
    var precision: TimePrecision
    var uncertainty: Double?
    var title: String
    /// Names of school work. Left out of exports unless asked for.
    var schoolTitle: String?
    var value: Double?
    var planID: UUID?
    var taskID: UUID?
    /// The words an export shows for this row, after what was left out is left out.
    func label(_ options: ExportOptions) -> String {
        if let schoolTitle { return options.includesSchoolNames ? schoolTitle : "" }
        return (planID != nil ? options.includesReasons : options.includesAppNames) ? title : ""
    }
    var confidence: String { source == .automation ? "estimated" : precision == .second ? "exact" : precision.rawValue }
}

enum Ledger {
    static func rows(_ ws: Workspace, range: DayRange?) -> [LedgerRow] {
        let settings = ws.profile.attention
        let plans = Dictionary(ws.intents.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), tasks = Dictionary(ws.tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return ws.events.filter { range?.contains($0.day) ?? true }.map { event in
            let title: String = if let plan = event.planID.flatMap({ plans[$0] }) { settings.purposeTitle(plan.purposeID) } else { ws.aliases[id: event.aliasID]?.name ?? "" }
            return LedgerRow(id: event.id, at: event.occurredAt, recordedAt: event.createdAt, zoneID: event.timeZoneID, kind: event.kind, source: event.source, precision: event.precision,
                             uncertainty: event.uncertainty, title: title, schoolTitle: event.taskID.flatMap { tasks[$0]?.title }, value: event.value, planID: event.planID, taskID: event.taskID)
        }
        .sorted { ($1.at, $1.id.uuidString) < ($0.at, $0.id.uuidString) }
    }
}

struct ExportOptions: Equatable, Sendable {
    var includesReasons = true
    var includesSchoolNames = false
    var includesAppNames = false
}

/// A spreadsheet of the ledger. Holds only what Afterlife recorded itself: Screen Time numbers
/// never reach the app, so they can't be exported.
enum AttentionCSV {
    static let header = ["date", "time", "time_zone", "event", "label", "seconds", "source", "precision", "confidence", "uncertainty_seconds", "plan"]

    static func make(_ rows: [LedgerRow], options: ExportOptions) -> String {
        var numbers: [UUID: Int] = [:]
        let lines = rows.sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }.map { row -> String in
            let zone = TimeZone(identifier: row.zoneID) ?? .gmt
            var time = ""
            if row.precision == .second || row.precision == .minute {
                var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
                let c = calendar.dateComponents([.hour, .minute, .second], from: row.at)
                time = row.precision == .second ? String(format: "%02d:%02d:%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0) : String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
            }
            // Plans get a plain number, never their stored identifier.
            let plan = row.planID.map { id in String(numbers[id] ?? { numbers[id] = numbers.count + 1; return numbers.count }()) } ?? ""
            let label = row.label(options)
            return [LocalDay(row.at, in: zone).isoString, time, row.zoneID, row.kind.rawValue, label, row.value.map { String(format: "%.0f", $0) } ?? "", row.source.rawValue, row.precision.rawValue,
                    row.confidence, row.uncertainty.map { String(format: "%.0f", $0) } ?? "", plan].map(escape).joined(separator: ",")
        }
        return ([header.joined(separator: ",")] + lines).joined(separator: "\r\n") + "\r\n"
    }

    /// Quotes the field, and defuses text a spreadsheet would run as a formula.
    static func escape(_ field: String) -> String {
        var text = field
        if let first = text.unicodeScalars.first, "=+-@\t\r＝＋－＠".unicodeScalars.contains(first), Double(text) == nil { text = "'" + text }
        guard text.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// Reads assignments from a spreadsheet, as a way in that needs no account.
enum AssignmentCSV {
    static let header = ["title", "course", "due_date", "due_time", "time_zone", "effort_minutes", "planned_date", "planned_time", "turned_in_date", "turned_in_time"]
    static let maxBytes = 2 * 1024 * 1024
    static let maxRows = 2_000

    static var template: String {
        header.joined(separator: ",") + "\r\n" + "Lab write-up,Biology,2026-03-06,22:00,America/New_York,45,2026-03-05,17:00,,\r\n" + "Reading notes,History,2026-03-09,,,,,,,\r\n"
    }

    struct Problem: Equatable, Sendable, Identifiable { var line: Int; var message: String; var id: String { "\(line).\(message)" } }
    struct Preview: Equatable, Sendable { var tasks: [SchoolTask]; var problems: [Problem]; var duplicates: Int }

    static func read(_ data: Data, existing: [SchoolTask], now: Date, zone: TimeZone) -> Preview {
        guard data.count <= maxBytes, let text = String(data: data, encoding: .utf8) else { return Preview(tasks: [], problems: [Problem(line: 0, message: String(localized: "This isn’t a text spreadsheet, or it’s too large."))], duplicates: 0) }
        let rows = parse(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        guard let first = rows.first else { return Preview(tasks: [], problems: [Problem(line: 0, message: String(localized: "The file is empty."))], duplicates: 0) }
        let names = first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard let titleColumn = names.firstIndex(of: "title") else { return Preview(tasks: [], problems: [Problem(line: 1, message: String(localized: "The first row needs a column called “title”."))], duplicates: 0) }
        guard rows.count - 1 <= maxRows else { return Preview(tasks: [], problems: [Problem(line: 0, message: String(localized: "That’s more than \(maxRows) rows. Split the file and try again."))], duplicates: 0) }
        var tasks: [SchoolTask] = [], problems: [Problem] = [], duplicates = 0
        struct Key: Hashable { var title: String; var course: String; var due: DueMoment? }
        var known = Set(existing.map { Key(title: $0.title, course: $0.course, due: $0.due) })
        for (index, row) in rows.dropFirst().enumerated() {
            let line = index + 2
            func cell(_ name: String) -> String { names.firstIndex(of: name).flatMap { row.indices.contains($0) ? row[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil } ?? "" }
            if row.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            let title = row.indices.contains(titleColumn) ? row[titleColumn].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            guard !title.isEmpty, title.count <= 300 else { problems.append(Problem(line: line, message: String(localized: "The title is missing or too long."))); continue }
            func fail(_ text: String) { problems.append(Problem(line: line, message: text)) }
            var rowZone: TimeZone?
            if !cell("time_zone").isEmpty { guard let named = TimeZone(identifier: cell("time_zone")) else { fail(String(localized: "“\(cell("time_zone"))” isn’t a time zone name.")); continue }; rowZone = named }
            func moment(_ date: String, _ time: String) -> (day: LocalDay?, minute: Int?, ok: Bool) {
                let d = cell(date), t = cell(time)
                if d.isEmpty { return (nil, nil, t.isEmpty) }
                guard let day = LocalDay(isoString: d) else { return (nil, nil, false) }
                if t.isEmpty { return (day, nil, true) }
                let parts = t.split(separator: ":")
                guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), (0..<24).contains(h), (0..<60).contains(m) else { return (nil, nil, false) }
                return (day, h * 60 + m, true)
            }
            let due = moment("due_date", "due_time"), planned = moment("planned_date", "planned_time"), done = moment("turned_in_date", "turned_in_time")
            guard due.ok, planned.ok, done.ok else { fail(String(localized: "Dates look like 2026-03-06 and times like 17:00.")); continue }
            var task = SchoolTask(title: title, course: String(cell("course").prefix(100)), due: due.day.map { DueMoment(day: $0, minute: due.minute, timeZoneID: due.minute == nil ? nil : (rowZone ?? zone).identifier) }, now: now)
            task.source = .file
            task.dueHistory = task.due.map { [DueRevision(observedAt: now, due: $0, source: .file)] } ?? []
            if !cell("effort_minutes").isEmpty { guard let minutes = Int(cell("effort_minutes")), (1...1440).contains(minutes) else { fail(String(localized: "Effort should be a number of minutes.")); continue }; task.effortMinutes = minutes }
            if let day = planned.day, let minute = planned.minute { task.plannedStart = day.date(minuteOfDay: minute, in: rowZone ?? zone); task.plannedZoneID = (rowZone ?? zone).identifier }
            if let day = done.day { task.changes = [SubmissionChange(kind: .turnedIn, at: day.date(minuteOfDay: done.minute ?? 0, in: rowZone ?? zone), precision: done.minute == nil ? .day : .minute, source: .file)] }
            guard known.insert(Key(title: task.title, course: task.course, due: task.due)).inserted else { duplicates += 1; continue }
            tasks.append(task)
        }
        return Preview(tasks: tasks, problems: problems, duplicates: duplicates)
    }

    /// Splits quoted fields the way spreadsheets write them.
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", quoted = false
        let characters = Array(text)
        var i = 0
        while i < characters.count {
            let c = characters[i]
            if quoted {
                if c == "\"" { if i + 1 < characters.count, characters[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false } } else { field.append(c) }
            } else if c == "\"" { quoted = true } else if c == "," { row.append(field); field = "" }
            else if c.isNewline { row.append(field); rows.append(row); row = []; field = "" } else { field.append(c) }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
}
