import CryptoKit
import Foundation

/// Reads one student's own assignments from Google Classroom. Asks for titles, deadlines and the
/// student's submission history, and nothing else. It can't change anything there.
actor ClassroomClient: SchoolProvider {
    typealias HTTP = @Sendable (URLRequest) async throws -> (Data, Int)
    static let base = "https://classroom.googleapis.com/v1/"
    static let maxPages = 40

    private let oauth: GoogleOAuth?
    private let store: any TokenStoring
    private let http: HTTP
    private let clock: @Sendable () -> Date
    private let wait: @Sendable (Double) async -> Void

    nonisolated var isConfigured: Bool { oauth != nil }

    init(clientID: String?, store: any TokenStoring = KeychainTokens(), http: @escaping HTTP = ClassroomClient.network,
         clock: @escaping @Sendable () -> Date = { Date() }, wait: @escaping @Sendable (Double) async -> Void = { try? await Task.sleep(for: .seconds($0)) }) {
        oauth = GoogleOAuth(clientID: clientID)
        self.store = store
        self.http = http
        self.clock = clock
        self.wait = wait
    }

    /// The client ID from the build settings. Not a secret, but kept out of version control.
    static var configuredClientID: String? { Bundle.main.object(forInfoDictionaryKey: "AfterlifeGoogleClientID") as? String }

    /// No cookies, no cache, so nothing about school is left on disk.
    static let network: HTTP = { request in
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    func hasAccess() async -> Bool { store.load() != nil }

    func connect(using authenticate: @MainActor @Sendable (URL, String) async throws -> URL) async throws {
        guard let oauth, let request = oauth.request() else { throw SchoolError.notConfigured }
        let callback = try await authenticate(request.url, oauth.callbackScheme)
        let code = try oauth.code(from: callback, for: request)
        let answer = try await tokens(oauth.exchange(code: code, verifier: request.verifier))
        // Google lets people untick a permission. Without both there would be gaps with no reason.
        if let granted = answer.scope { guard Set(GoogleOAuth.scopes).isSubset(of: granted.split(separator: " ").map(String.init)) else { throw SchoolError.wrongScopes } }
        store.save(SchoolTokens(access: answer.access_token, refresh: answer.refresh_token, expires: clock().addingTimeInterval(answer.expires_in ?? 3000)))
    }

    func disconnect() async {
        let old = store.load()
        store.save(nil)
        if let token = old?.refresh ?? old?.access { _ = try? await http(GoogleOAuth.revoke(token)) }
    }

    // MARK: Reading

    func fetch(now: Date, zone: TimeZone) async throws -> SchoolSnapshot {
        var result = SchoolSnapshot()
        let courses: (items: [Course], complete: Bool) = try await pages("courses", ["studentId": "me", "courseStates": "ACTIVE", "fields": "courses(id,name),nextPageToken"]) { (page: CoursePage) in (page.courses ?? [], page.nextPageToken) }
        result.hasAllCourses = courses.complete
        result.courseIDs = Set(courses.items.map(\.id))
        for course in courses.items {
            let path = "courses/\(Self.escape(course.id))/courseWork"
            do {
                let work: (items: [Work], complete: Bool) = try await pages(path, ["orderBy": "dueDate desc", "fields": "courseWork(id,title,dueDate,dueTime,creationTime),nextPageToken"]) { (page: WorkPage) in (page.courseWork ?? [], page.nextPageToken) }
                let mine: (items: [Submission], complete: Bool) = try await pages(path + "/-/studentSubmissions", ["userId": "me", "fields": "studentSubmissions(courseWorkId,userId,state,late,submissionHistory/stateHistory),nextPageToken"]) { (page: SubmissionPage) in (page.studentSubmissions ?? [], page.nextPageToken) }
                if !(work.complete && mine.complete) { result.unfinished.append(course.name ?? course.id) }
                let submissions = Dictionary(mine.items.map { ($0.courseWorkId, $0) }, uniquingKeysWith: { first, _ in first })
                for item in work.items { result.tasks.append(Self.task(item, course: course, submission: submissions[item.id], now: now, zone: zone)) }
                if let student = mine.items.compactMap(\.userId).first {
                    let mark = SHA256.hash(data: Data(student.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
                    result.accountMark = result.accountMark ?? mark
                }
            } catch let error as SchoolError where error != .expired && error != .offline {
                // One course failing shouldn't hide the others.
                result.unfinished.append(course.name ?? course.id)
            }
        }
        if !courses.items.isEmpty, result.unfinished.count == courses.items.count, result.tasks.isEmpty { throw SchoolError.blocked }
        return result
    }

    private func pages<Page: Decodable, Item>(_ path: String, _ query: [String: String], _ open: (Page) -> ([Item], String?)) async throws -> (items: [Item], complete: Bool) {
        var items: [Item] = [], token: String?, seen: Set<String> = []
        for _ in 0..<Self.maxPages {
            var fields = query
            fields["pageSize"] = "100"
            fields["pageToken"] = token
            let page: Page = try await get(path, fields)
            let (more, next) = open(page)
            items += more
            // A token that repeats would loop for ever.
            guard let next, !next.isEmpty else { return (items, true) }
            guard seen.insert(next).inserted else { return (items, false) }
            token = next
        }
        return (items, false)
    }

    private func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T {
        var parts = URLComponents(string: Self.base + path)
        parts?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = parts?.url else { throw SchoolError.unreadable }
        var wasRejected = false, renewed = false
        for attempt in 0..<4 {
            var request = URLRequest(url: url, timeoutInterval: 30)
            request.setValue("Bearer " + (try await access(renew: wasRejected)), forHTTPHeaderField: "Authorization")
            wasRejected = false
            let (data, status) = try await send(request)
            switch status {
            case 200:
                guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw SchoolError.unreadable }
                return value
            case 401:
                guard !renewed else { throw SchoolError.expired }
                renewed = true
                wasRejected = true
            case 403: throw SchoolError.blocked
            case 429, 500...599: await wait(Double(1 << attempt))
            default: throw SchoolError.server(status)
            }
        }
        throw SchoolError.server(503)
    }

    private func access(renew: Bool) async throws -> String {
        guard var tokens = store.load() else { throw SchoolError.expired }
        if !renew && tokens.expires > clock().addingTimeInterval(60) { return tokens.access }
        guard let oauth, let refresh = tokens.refresh else { throw SchoolError.expired }
        let answer = try await self.tokens(oauth.refresh(refresh))
        tokens.access = answer.access_token
        tokens.refresh = answer.refresh_token ?? refresh
        tokens.expires = clock().addingTimeInterval(answer.expires_in ?? 3000)
        store.save(tokens)
        return tokens.access
    }

    private struct TokenAnswer: Decodable { var access_token: String; var refresh_token: String?; var expires_in: Double?; var scope: String? }

    private func tokens(_ request: URLRequest) async throws -> TokenAnswer {
        let (data, status) = try await send(request)
        // 400 means the saved sign-in was withdrawn or ran out.
        guard status == 200 else { throw status == 400 || status == 401 ? SchoolError.expired : status == 403 ? SchoolError.blocked : SchoolError.server(status) }
        guard let answer = try? JSONDecoder().decode(TokenAnswer.self, from: data) else { throw SchoolError.unreadable }
        return answer
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        do { return try await http(request) } catch let error as URLError {
            throw error.code == .cancelled ? SchoolError.canceled : SchoolError.offline
        }
    }

    private static func escape(_ id: String) -> String { id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }

    // MARK: Translating

    struct Course: Decodable { var id: String; var name: String? }
    struct CoursePage: Decodable { var courses: [Course]?; var nextPageToken: String? }
    struct GoogleDay: Decodable { var year: Int?; var month: Int?; var day: Int? }
    struct GoogleTime: Decodable { var hours: Int?; var minutes: Int? }
    struct Work: Decodable { var id: String; var title: String?; var dueDate: GoogleDay?; var dueTime: GoogleTime?; var creationTime: String? }
    struct WorkPage: Decodable { var courseWork: [Work]?; var nextPageToken: String? }
    struct StateChange: Decodable { var state: String?; var stateTimestamp: String? }
    struct History: Decodable { var stateHistory: StateChange? }
    struct Submission: Decodable { var courseWorkId: String; var userId: String?; var state: String?; var late: Bool?; var submissionHistory: [History]? }
    struct SubmissionPage: Decodable { var studentSubmissions: [Submission]?; var nextPageToken: String? }

    static func task(_ work: Work, course: Course, submission: Submission?, now: Date, zone: TimeZone) -> SchoolTask {
        var task = SchoolTask(title: String((work.title ?? String(localized: "Untitled assignment")).prefix(300)), course: String((course.name ?? "").prefix(100)), due: due(work, zone: zone), now: now)
        task.source = .classroom
        task.external = ExternalWork(courseID: course.id, workID: work.id)
        task.assignedDay = work.creationTime.flatMap(date).map { LocalDay($0, in: zone) }
        guard let submission else { task.hasFullHistory = false; return task }
        task.providerSaysLate = submission.late
        // Only dated state changes count. A record's "updated" time is never treated as a turn-in.
        task.changes = (submission.submissionHistory ?? []).compactMap { entry in
            guard let change = entry.stateHistory, let kind = kind(change.state), let at = change.stateTimestamp.flatMap(date) else { return nil }
            return SubmissionChange(kind: kind, at: at, source: .classroom)
        }
        let state = kind(submission.state)
        if task.changes.isEmpty, let state, state != .created {
            task.changes = [SubmissionChange(kind: state, at: nil, precision: .unknown, source: .classroom)]
            task.knownState = state
            task.hasFullHistory = false
        }
        return task
    }

    /// Classroom gives deadlines in UTC. A missing time stays missing.
    static func due(_ work: Work, zone: TimeZone) -> DueMoment? {
        guard let date = work.dueDate, let year = date.year, let month = date.month, let day = date.day else { return nil }
        let utcDay = LocalDay(year: year, month: month, day: day)
        guard let time = work.dueTime else { return DueMoment(day: utcDay, minute: nil, timeZoneID: nil) }
        let instant = utcDay.date(minuteOfDay: (time.hours ?? 0) * 60 + (time.minutes ?? 0), in: .gmt)
        return DueMoment(day: LocalDay(instant, in: zone), minute: CueLearner.minuteOfDay(instant, zone), timeZoneID: zone.identifier)
    }

    static func kind(_ state: String?) -> SubmissionChange.Kind? {
        switch state {
        case "CREATED", "NEW": .created
        case "TURNED_IN": .turnedIn
        case "RETURNED": .returned
        case "RECLAIMED_BY_STUDENT": .reclaimed
        case "STUDENT_EDITED_AFTER_TURN_IN": .editedAfterTurnIn
        default: nil
        }
    }

    static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(text, strategy: .iso8601))
    }
}
