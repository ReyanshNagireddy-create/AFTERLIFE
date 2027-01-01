import Foundation

/// How a screen-use plan tells someone their time is up.
enum CueKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case bell, systemSound, silentBanner
    /// Offered only to the learning model, and only once approved.
    case purposeReminder, briefReflection, nextActivity
    case off
    var id: String { rawValue }

    /// The four choices in the everyday picker.
    static let explicit: [CueKind] = [.bell, .systemSound, .silentBanner, .off]
    /// What rotation may choose from, if approved. "No reminder" has its own switch.
    static let rotating: [CueKind] = [.bell, .silentBanner, .purposeReminder, .briefReflection, .nextActivity]
    var makesSound: Bool { self == .bell || self == .systemSound }
}

/// One answer to "What are you here for?". Built-in ones keep a fixed identifier, so a renamed or
/// moved choice still matches old records and existing shortcuts.
struct PurposeOption: Codable, Equatable, Hashable, Sendable, Identifiable {
    var id: String
    /// Empty uses the built-in name in the phone's language.
    var customTitle = ""
    var isHidden = false
    var isFavorite = false

    static let reply = "reply", find = "find", post = "post", school = "school", watch = "watch", rest = "break", other = "other"
    static let builtIn = [reply, find, post, school, watch, rest, other]
    static var standard: [PurposeOption] { builtIn.map { PurposeOption(id: $0) } }

    var isBuiltIn: Bool { Self.builtIn.contains(id) }
    var title: String { customTitle.isEmpty ? Self.name(id) : customTitle }

    static func name(_ id: String) -> String {
        switch id {
        case reply: String(localized: "Reply to someone")
        case find: String(localized: "Find something")
        case post: String(localized: "Post or create")
        case school: String(localized: "School or work")
        case watch: String(localized: "Watch for fun")
        case rest: String(localized: "Take a break")
        default: String(localized: "Something else")
        }
    }

    static func symbol(_ id: String) -> String {
        switch id {
        case reply: "bubble.left"
        case find: "magnifyingglass"
        case post: "square.and.pencil"
        case school: "graduationcap"
        case watch: "play.rectangle"
        case rest: "leaf"
        default: "ellipsis.circle"
        }
    }
}

/// A pairing the person starred so it can start with no questions.
struct FavoritePairing: Codable, Equatable, Hashable, Sendable {
    var purposeID: String
    var minutes: Int
    var aliasID: UUID?
}

/// Everything optional about attention features. Each switch can be turned off by itself.
struct AttentionSettings: Codable, Equatable, Sendable {
    var purposes = PurposeOption.standard
    var durations = [2, 5, 10, 15, 20, 30]
    var favorite: FavoritePairing?
    /// The last pairing chosen by hand. Shown as the starting point, never started by itself.
    var lastPurposeID: String?
    var lastMinutes: Int?

    var cue = CueKind.bell
    var silentInQuietHours = true
    var dailyCueLimit: Int?
    var showsPurposeOnLockScreen = false

    // Learning
    var learns = false
    var explores = false
    /// Set by "Too often". Only the person clears it.
    var explorationPaused = false
    var approvedCues: Set<CueKind> = [.bell, .silentBanner]
    var includesNoReminder = false
    var nextActivity = ""
    var usesSchoolContext = false
    /// Raised by "Reset learning". Ratings from an earlier generation never count again.
    var learningGeneration = 0

    // Sources
    var automationOn = false
    var schoolOn = false
    var calendarOn = false
    var school = SchoolConnection()

    // Report
    var retentionDays = 90
    var afterSchoolStart = 15 * 60
    var afterSchoolEnd = 18 * 60
    /// Entered by hand. Sleep is never guessed from silence.
    var bedtimeStart: Int?
    var bedtimeEnd: Int?

    static let retentionChoices = [30, 90, 365]
    static let durationRange = 1...180

    var visiblePurposes: [PurposeOption] {
        let shown = purposes.filter { !$0.isHidden }
        return shown.filter(\.isFavorite) + shown.filter { !$0.isFavorite }
    }

    func purposeTitle(_ id: String) -> String { purposes.first { $0.id == id }?.title ?? PurposeOption.name(id) }
}

/// What is known about the optional school connection. Tokens live in the Keychain, never here.
struct SchoolConnection: Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable { case off, connected, expired, blocked, offline, failed }
    var status = Status.off
    var lastSuccess: Date?
    var lastAttempt: Date?
    var lastProblem: String?
    /// Courses the last sync could not finish. Their work is shown as possibly out of date.
    var unfinishedCourses: [String] = []
    /// A one-way fingerprint of the signed-in student, so a second person's work never mixes in.
    var accountMark: String?
}

extension Profile {
    var attention: AttentionSettings {
        get { attentionSettings ?? AttentionSettings() }
        set { attentionSettings = newValue }
    }
}
