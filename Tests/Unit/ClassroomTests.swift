import Foundation
import Testing
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

final class MemoryTokens: TokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var held: SchoolTokens?
    init(_ tokens: SchoolTokens? = nil) { held = tokens }
    func load() -> SchoolTokens? { lock.withLock { held } }
    func save(_ tokens: SchoolTokens?) { lock.withLock { held = tokens } }
}

/// A made-up Classroom server. Records what was asked for.
final class FakeClassroom: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [URLRequest] = []
    var answer: @Sendable (URLRequest, Int) throws -> (String, Int)
    init(_ answer: @escaping @Sendable (URLRequest, Int) throws -> (String, Int)) { self.answer = answer }
    var requests: [URLRequest] { lock.withLock { log } }
    var http: ClassroomClient.HTTP {
        { request in
            let count = self.lock.withLock { self.log.append(request); return self.log.count }
            let (text, status) = try self.answer(request, count)
            return (Data(text.utf8), status)
        }
    }
}

actor FakeSchool: SchoolProvider {
    nonisolated var isConfigured: Bool { true }
    var next: Result<SchoolSnapshot, SchoolError>
    var signedIn = true
    init(_ next: Result<SchoolSnapshot, SchoolError>) { self.next = next }
    func set(_ value: Result<SchoolSnapshot, SchoolError>) { next = value }
    func hasAccess() -> Bool { signedIn }
    func connect(using authenticate: @MainActor @Sendable (URL, String) async throws -> URL) async throws { signedIn = true }
    func fetch(now: Date, zone: TimeZone) throws -> SchoolSnapshot { try next.get() }
    func disconnect() { signedIn = false }
}

@Suite("Google Classroom") struct ClassroomTests {
    static let id = "12345-fictional.apps.googleusercontent.com"
    static let courses = #"{"courses":[{"id":"10","name":"Biology"}]}"#
    static let work = #"{"courseWork":[{"id":"77","title":"Lab write-up","dueDate":{"year":2026,"month":3,"day":5},"dueTime":{"hours":3},"creationTime":"2026-03-01T15:00:00Z"},{"id":"78","title":"Reading","dueDate":{"year":2026,"month":3,"day":9}},{"id":"79","title":"No deadline"}]}"#
    static let submissions = #"{"studentSubmissions":[{"courseWorkId":"77","userId":"501","state":"TURNED_IN","late":false,"submissionHistory":[{"stateHistory":{"state":"CREATED","stateTimestamp":"2026-03-01T15:00:00Z"}},{"stateHistory":{"state":"TURNED_IN","stateTimestamp":"2026-03-05T02:53:37.250Z"}},{"gradeHistory":{}}]},{"courseWorkId":"78","userId":"501","state":"TURNED_IN"},{"courseWorkId":"79","userId":"501","state":"NEW"}]}"#

    func client(_ server: FakeClassroom, _ tokens: MemoryTokens = MemoryTokens(SchoolTokens(access: "a", refresh: "r", expires: moment(23, 0, day: fixtureDay + 30)))) -> ClassroomClient {
        ClassroomClient(clientID: Self.id, store: tokens, http: server.http, clock: { moment(9, 0) }, wait: { _ in })
    }
    static func reply(_ request: URLRequest) -> String {
        let path = request.url?.path() ?? ""
        return path.hasSuffix("/courses") ? courses : path.hasSuffix("/courseWork") ? work : path.hasSuffix("studentSubmissions") ? submissions : "{}"
    }

    @Test("Deadlines in UTC land on the right local day; missing times stay missing") func reading() async throws {
        let result = try await client(FakeClassroom { request, _ in (Self.reply(request), 200) }).fetch(now: moment(9, 0), zone: newYork)
        let lab = try #require(result.tasks.first), reading = result.tasks[1], open = result.tasks[2]
        #expect(result.tasks.count == 3 && result.hasAllCourses && result.unfinished.isEmpty)
        #expect(lab.due == DueMoment(day: fixtureDay, minute: 22 * 60, timeZoneID: newYork.identifier) && lab.course == "Biology")
        #expect(lab.currentSubmission?.at == moment(21, 53, 37).addingTimeInterval(0.25) && lab.changes.map(\.kind) == [.created, .turnedIn])
        #expect(reading.due == DueMoment(day: LocalDay(year: 2026, month: 3, day: 9), minute: nil, timeZoneID: nil) && open.due == nil)
        // Turned in with no history: known, but with no time and nothing invented.
        #expect(!reading.hasFullHistory && reading.currentSubmission != nil && reading.currentSubmission?.at == nil && SlipEngine.margin(reading, reading.currentSubmission) == .unknown)
        #expect(open.changes.isEmpty)
    }

    @Test("It asks for only two things, reads only, and only this student's") func minimal() async throws {
        let server = FakeClassroom { request, _ in (Self.reply(request), 200) }
        _ = try await client(server).fetch(now: moment(9, 0), zone: newYork)
        #expect(server.requests.allSatisfy { $0.httpMethod == "GET" && $0.url?.host() == "classroom.googleapis.com" })
        let asked = server.requests.compactMap { $0.url?.absoluteString }.joined().lowercased()
        for word in ["grade", "attachment", "roster", "teacher", "drive", "email", "profile", "updatetime"] { #expect(!asked.contains(word)) }
        #expect(asked.contains("userid=me") && GoogleOAuth.scopes.count == 2 && GoogleOAuth.scopes.allSatisfy { $0.hasSuffix(".readonly") })
    }

    @Test("It follows every page and stops on a repeating one") func pages() async throws {
        let server = FakeClassroom { request, _ in
            let url = request.url?.absoluteString ?? ""
            if url.contains("/courseWork?") { return url.contains("pageToken=two") ? (#"{"courseWork":[{"id":"2","title":"Second"}]}"#, 200) : (#"{"courseWork":[{"id":"1","title":"First"}],"nextPageToken":"two"}"#, 200) }
            if url.contains("studentSubmissions") { return (#"{"studentSubmissions":[],"nextPageToken":"same"}"#, 200) }
            return (Self.courses, 200)
        }
        let result = try await client(server).fetch(now: moment(9, 0), zone: newYork)
        #expect(result.tasks.map(\.title) == ["First", "Second"] && result.unfinished == ["Biology"])
    }

    @Test("An old sign-in is renewed once, then reported") func renewal() async throws {
        let tokens = MemoryTokens(SchoolTokens(access: "old", refresh: "r", expires: moment(23, 0)))
        let server = FakeClassroom { request, _ in
            if request.url?.host() == "oauth2.googleapis.com" { return (#"{"access_token":"new","expires_in":3600}"#, 200) }
            return request.value(forHTTPHeaderField: "Authorization") == "Bearer new" ? (Self.reply(request), 200) : ("{}", 401)
        }
        #expect(try await client(server, tokens).fetch(now: moment(9, 0), zone: newYork).tasks.count == 3)
        #expect(tokens.load()?.access == "new" && tokens.load()?.refresh == "r")
        let refused = FakeClassroom { request, _ in request.url?.host() == "oauth2.googleapis.com" ? (#"{"error":"invalid_grant"}"#, 400) : ("{}", 401) }
        await #expect(throws: SchoolError.expired) { try await client(refused).fetch(now: moment(9, 0), zone: newYork) }
    }

    @Test("Refusals, outages and one bad class") func failures() async throws {
        await #expect(throws: SchoolError.blocked) { try await client(FakeClassroom { _, _ in ("{}", 403) }).fetch(now: moment(9, 0), zone: newYork) }
        await #expect(throws: SchoolError.offline) { try await client(FakeClassroom { _, _ in throw URLError(.notConnectedToInternet) }).fetch(now: moment(9, 0), zone: newYork) }
        await #expect(throws: SchoolError.server(503)) { try await client(FakeClassroom { _, _ in ("", 503) }).fetch(now: moment(9, 0), zone: newYork) }
        let partial = FakeClassroom { request, _ in
            let url = request.url?.absoluteString ?? ""
            if url.contains("/courses?") { return (#"{"courses":[{"id":"10","name":"Biology"},{"id":"11","name":"History"}]}"#, 200) }
            return url.contains("/11/") ? ("{}", 403) : (Self.reply(request), 200)
        }
        let result = try await client(partial).fetch(now: moment(9, 0), zone: newYork)
        #expect(result.tasks.count == 3 && result.unfinished == ["History"])
        // A short outage is retried.
        let flaky = FakeClassroom { request, count in count == 1 ? ("", 503) : (Self.reply(request), 200) }
        #expect(try await client(flaky).fetch(now: moment(9, 0), zone: newYork).tasks.count == 3)
    }

    @Test("Sign-in uses PKCE and checks the answer came from its own request") func signIn() async throws {
        let oauth = try #require(GoogleOAuth(clientID: Self.id)), request = try #require(oauth.request())
        let items = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func item(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(item("code_challenge_method") == "S256" && item("code_challenge") != request.verifier && request.verifier.count >= 43)
        #expect(oauth.callbackScheme == "com.googleusercontent.apps.12345-fictional" && !request.url.absoluteString.contains("secret"))
        let good = try #require(URL(string: "\(oauth.redirect)?code=c0de&state=\(request.state)")), forged = try #require(URL(string: "\(oauth.redirect)?code=c0de&state=other"))
        #expect(try oauth.code(from: good, for: request) == "c0de")
        #expect(throws: SchoolError.unreadable) { try oauth.code(from: forged, for: request) }
        #expect(throws: SchoolError.canceled) { try oauth.code(from: URL(string: "\(oauth.redirect)?error=access_denied&state=\(request.state)")!, for: request) }
        #expect(GoogleOAuth(clientID: "") == nil && GoogleOAuth(clientID: "$(AFTERLIFE_GOOGLE_CLIENT_ID)") == nil)

        let tokens = MemoryTokens()
        let half = FakeClassroom { _, _ in (#"{"access_token":"a","expires_in":3600,"scope":"https://www.googleapis.com/auth/classroom.courses.readonly"}"#, 200) }
        await #expect(throws: SchoolError.wrongScopes) {
            try await client(half, tokens).connect { url, scheme in
                let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value ?? ""
                return URL(string: "\(scheme):/oauth?code=x&state=\(state)")!
            }
        }
        #expect(tokens.load() == nil)
    }

    @Test("The sign-in is kept in the Keychain and removed on disconnect") func keychain() async {
        let store = KeychainTokens(), saved = SchoolTokens(access: "fictional", refresh: "fictional", expires: moment(9, 0))
        store.save(saved)
        #expect(store.load() == saved)
        let server = FakeClassroom { _, _ in ("{}", 200) }
        await ClassroomClient(clientID: Self.id, store: store, http: server.http).disconnect()
        #expect(store.load() == nil && server.requests.first?.url?.path() == "/revoke")
    }
}

@Suite("Assignments in the app") @MainActor struct SchoolAppTests {
    func open(_ school: FakeSchool, _ time: TestClock, folder: URL = scratchFolder()) async -> AppModel {
        var services = Services(clock: time.clock, directory: folder, openStore: { try RecordStore.open(at: $0) }, notifications: FakeNotifications(.notAsked), widget: NoWidget(), seed: { 42 })
        services.school = school
        let model = AppModel(services: services, screenTime: NoScreenTime())
        await model.start()
        return model
    }
    func snapshot(_ mark: String = "one", due day: LocalDay = fixtureDay, courses: Set<String> = ["10"]) -> SchoolSnapshot {
        var task = SchoolTask(title: "Lab write-up", course: "Biology", due: DueMoment(day: day, minute: 1_320, timeZoneID: newYork.identifier), now: moment(9, 0))
        task.source = .classroom; task.external = ExternalWork(courseID: "10", workID: "77")
        task.changes = [SubmissionChange(kind: .turnedIn, at: moment(8, 0), source: .classroom)]
        return SchoolSnapshot(tasks: [task], courseIDs: courses, hasAllCourses: true, unfinished: [], accountMark: mark)
    }

    @Test("Updating twice makes no copies; moved deadlines are kept") func idempotent() async throws {
        let school = FakeSchool(.success(snapshot())), model = await open(school, TestClock())
        model.changeAttention { $0.schoolOn = true }
        await model.syncSchool(); await model.syncSchool()
        #expect(model.workspace.tasks.count == 1 && model.workspace.events.filter { $0.kind == .turnedIn }.count == 1)
        await school.set(.success(snapshot(due: fixtureDay + 1)))
        await model.syncSchool()
        #expect(model.workspace.tasks[0].dueHistory.count == 2 && model.workspace.tasks[0].dueMoved)
        // The class ended.
        await school.set(.success(SchoolSnapshot(tasks: [], courseIDs: [], hasAllCourses: true, unfinished: [], accountMark: nil)))
        await model.syncSchool()
        #expect(model.workspace.tasks.count == 1 && model.workspace.tasks[0].archivedAt != nil)
    }

    @Test("A problem keeps what was there and says when it was last right") func stale() async {
        let school = FakeSchool(.success(snapshot())), time = TestClock(), model = await open(school, time)
        model.changeAttention { $0.schoolOn = true }
        await model.syncSchool()
        let last = model.attention.school.lastSuccess
        time.advance(3_600)
        for (error, status) in [(SchoolError.offline, SchoolConnection.Status.offline), (.blocked, .blocked), (.expired, .expired)] {
            await school.set(.failure(error)); await model.syncSchool()
            #expect(model.attention.school.status == status && model.attention.school.lastSuccess == last && model.workspace.tasks.count == 1)
        }
    }

    @Test("Another student's work is refused") func oneStudent() async {
        let school = FakeSchool(.success(snapshot())), model = await open(school, TestClock())
        model.changeAttention { $0.schoolOn = true }
        await model.syncSchool()
        await school.set(.success(snapshot("two", due: fixtureDay + 5)))
        await model.syncSchool()
        #expect(model.workspace.tasks.count == 1 && model.workspace.tasks[0].due?.day == fixtureDay && model.attention.school.status == .failed)
        #expect(await school.signedIn == false)
        await model.deleteSchool()
        #expect(model.workspace.tasks.isEmpty && !model.workspace.events.contains { $0.scope == .school } && model.attention.school == SchoolConnection())
    }

    @Test("Start, pause, turn in and undo") func working() async throws {
        let time = TestClock(minute: 17 * 60), model = await open(FakeSchool(.failure(.offline)), time)
        var task = SchoolTask(title: "Problem set", course: "Math", due: DueMoment(day: fixtureDay, minute: 1_320, timeZoneID: newYork.identifier), now: time.now.wall)
        task.plannedStart = moment(17, 0)
        model.saveTask(task)
        time.advance(1_122); model.startWork(task.id); model.startWork(task.id)
        time.advance(600); model.pauseWork(task.id)
        time.advance(600); model.startWork(task.id)
        time.advance(300); model.markSubmitted(task.id)
        let saved = try #require(model.workspace.tasks.first), blocks = model.workspace.work(for: task.id)
        #expect(blocks.count == 1 && blocks[0].segments.count == 2 && !blocks[0].isOpen && SchoolEngine.worked(blocks, now: time.now) == 900)
        #expect(SchoolEngine.startSlip(saved, blocks: blocks) == 1_122 && SchoolEngine.state(saved, now: time.now.wall, today: fixtureDay) == .submitted)
        #expect(model.workspace.events.filter { $0.kind.family == .work }.map(\.kind) == [.workStarted, .workPaused, .workResumed])
        model.undo()
        #expect(model.workspace.tasks[0].currentSubmission == nil && !model.workspace.events.contains { $0.kind == .turnedIn })
        // An earlier time typed by hand is only good to the minute.
        model.markSubmitted(task.id, at: moment(17, 30))
        #expect(model.workspace.tasks[0].currentSubmission?.precision == .minute)
        #expect(model.workspace.sessions.isEmpty)
    }

    @Test("A homework experiment fills itself in from recorded work") func homeworkTrial() async throws {
        let time = TestClock(minute: 16 * 60), model = await open(FakeSchool(.failure(.offline)), time)
        var draft = model.draft(from: ExperimentTemplate.all.first { $0.id == ExperimentTemplate.replyFirst })
        draft.weekdays = Weekday.everyDay
        model.startExperiment(draft)
        let slot = try #require(model.workspace.currentExperiment.flatMap(model.todaysSlot))
        if slot.condition == .b { await model.startIntent(.init(purposeID: PurposeOption.reply, minutes: 5, entry: .app)); time.advance(300); await model.finishIntent(as: .done) }
        var task = SchoolTask(title: "Problem set", now: time.now.wall); task.plannedStart = moment(17, 0)
        model.saveTask(task)
        time.move(to: fixtureDay, minute: 17 * 60 + 9)
        model.startWork(task.id)
        let answer = try #require(model.observation(for: slot))
        #expect(answer.value == 1 && answer.adherence == .followed)
    }

    @Test("Calendar events become deadlines, never completed work") func calendar() async {
        let model = await open(FakeSchool(.failure(.offline)), TestClock())
        let entry = CalendarEntry(id: "1", title: "History essay", calendar: "School", due: DueMoment(day: fixtureDay - 1, minute: 600, timeZoneID: newYork.identifier))
        model.importCalendar([entry]); model.importCalendar([entry])
        #expect(model.workspace.tasks.count == 1 && model.workspace.tasks[0].currentSubmission == nil)
        #expect(SchoolEngine.state(model.workspace.tasks[0], now: moment(15, 0), today: fixtureDay) == .pastDue)
    }
}
