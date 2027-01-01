import CryptoKit
import Foundation
import Security

/// Where assignments can come from. The rest of the app only sees tasks, so everything works the
/// same with no provider at all.
protocol SchoolProvider: Sendable {
    /// False until the person who built the app has added their own Google client ID.
    var isConfigured: Bool { get }
    /// True while there is something to sign in with. Doesn't prove it still works.
    func hasAccess() async -> Bool
    /// Signs in on the provider's own page. The app never sees a password.
    func connect(using authenticate: @MainActor @Sendable (URL, String) async throws -> URL) async throws
    func fetch(now: Date, zone: TimeZone) async throws -> SchoolSnapshot
    /// Forgets the sign-in here, and asks the provider to cancel it too.
    func disconnect() async
}

struct SchoolSnapshot: Equatable, Sendable {
    var tasks: [SchoolTask] = []
    /// Courses the student is still in. Empty if the list itself was cut short.
    var courseIDs: Set<String> = []
    var hasAllCourses = false
    /// Names of courses that couldn't be read this time.
    var unfinished: [String] = []
    /// A one-way fingerprint of the student, so two people's work never mixes.
    var accountMark: String?
}

enum SchoolError: Error, Equatable {
    case notConfigured, canceled, expired, offline
    /// The school or Google refused. Often an administrator has to allow the app first.
    case blocked
    case wrongScopes
    case unreadable
    case server(Int)
}

struct NoSchool: SchoolProvider {
    var isConfigured: Bool { false }
    func hasAccess() async -> Bool { false }
    func connect(using authenticate: @MainActor @Sendable (URL, String) async throws -> URL) async throws { throw SchoolError.notConfigured }
    func fetch(now: Date, zone: TimeZone) async throws -> SchoolSnapshot { throw SchoolError.notConfigured }
    func disconnect() async {}
}

// MARK: - Sign-in details

struct SchoolTokens: Codable, Equatable, Sendable {
    var access: String
    var refresh: String?
    var expires: Date
}

protocol TokenStoring: Sendable {
    func load() -> SchoolTokens?
    func save(_ tokens: SchoolTokens?)
}

/// Keeps the sign-in in the Keychain, on this phone only. Never in the records, a backup or a log.
struct KeychainTokens: TokenStoring {
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "afterlife") + ".school", kSecAttrAccount as String: "classroom"]
    }

    func load() -> SchoolTokens? {
        var request = query, found: CFTypeRef?
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        guard SecItemCopyMatching(request as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(SchoolTokens.self, from: data)
    }

    func save(_ tokens: SchoolTokens?) {
        SecItemDelete(query as CFDictionary)
        guard let tokens, let data = try? JSONEncoder().encode(tokens) else { return }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}

/// OAuth for an installed app: a one-time code protected by PKCE, and no client secret.
struct GoogleOAuth: Sendable {
    static let scopes = ["https://www.googleapis.com/auth/classroom.courses.readonly", "https://www.googleapis.com/auth/classroom.coursework.me.readonly"]
    static let suffix = ".apps.googleusercontent.com"
    var clientID: String

    init?(clientID: String?) {
        guard let id = clientID?.trimmingCharacters(in: .whitespaces), id.hasSuffix(Self.suffix), id.count > Self.suffix.count else { return nil }
        self.clientID = id
    }

    /// Google's iOS clients come back to the client ID written backwards.
    var callbackScheme: String { "com.googleusercontent.apps." + clientID.dropLast(Self.suffix.count) }
    var redirect: String { callbackScheme + ":/oauth" }

    struct Request: Sendable { var url: URL; var verifier: String; var state: String }

    func request() -> Request? {
        let verifier = Self.random(48), state = Self.random(24)
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        var parts = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")
        parts?.queryItems = [
            .init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect), .init(name: "response_type", value: "code"),
            .init(name: "scope", value: Self.scopes.joined(separator: " ")), .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"), .init(name: "state", value: state), .init(name: "prompt", value: "consent")]
        return parts?.url.map { Request(url: $0, verifier: verifier, state: state) }
    }

    /// The one-time code, but only from the page this request opened.
    func code(from callback: URL, for request: Request) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard callback.scheme?.lowercased() == callbackScheme.lowercased(), value("state") == request.state else { throw SchoolError.unreadable }
        if let problem = value("error") { throw problem == "access_denied" ? SchoolError.canceled : SchoolError.blocked }
        guard let code = value("code"), !code.isEmpty else { throw SchoolError.unreadable }
        return code
    }

    func exchange(code: String, verifier: String) -> URLRequest { token(["grant_type": "authorization_code", "code": code, "code_verifier": verifier, "redirect_uri": redirect]) }
    func refresh(_ token: String) -> URLRequest { self.token(["grant_type": "refresh_token", "refresh_token": token]) }

    private func token(_ fields: [String: String]) -> URLRequest { Self.form("https://oauth2.googleapis.com/token", fields.merging(["client_id": clientID]) { a, _ in a }) }
    static func revoke(_ token: String) -> URLRequest { form("https://oauth2.googleapis.com/revoke", ["token": token]) }

    private static func form(_ address: String, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: URL(string: address) ?? URL(filePath: "/"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = Data(fields.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&").utf8)
        return request
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    private static func random(_ count: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        return base64URL(Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }
}
