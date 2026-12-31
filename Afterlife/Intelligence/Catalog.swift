import Foundation

/// Built-in activities. Identifiers are permanent: they appear in saved history and backups.
enum Catalog {
    static let version = 1

    static let all: [ActivityItem] = study + create + move + build + friends + rest

    /// Used to tell the app's own wording from the person's.
    static let titles = Set(all.map(\.title))

    static let byID: [String: ActivityItem] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    /// Activities that only suit some goals in their area. A match needs one of these word stems in
    /// the goal's own words, so a writing idea is never credited to a goal about photos.
    static let topics: [String: [String]] = {
        let photo = words("photo picture camera image")
        let writing = words("writ story journal poem blog novel")
        let drawing = words("draw sketch paint art illustrat")
        let software = words("app code coding program software website game script")
        return ["create.reflection": photo, "create.photowalk": photo, "create.choose": photo, "create.sketch": drawing,
                "create.paragraph": writing, "create.clips": words("clip video film music practice"), "build.test": software]
            .reduce(into: [:]) { $0[ActivityItem.catalogPrefix + $1.key] = $1.value }
    }()

    private static func words(_ key: String.LocalizationValue) -> [String] {
        String(localized: key, comment: "Word stems, separated by spaces, used to match goals. Translate as stems.").split(separator: " ").map(String.init)
    }

    private static func item(_ id: String, _ area: Area, _ title: String.LocalizationValue,
                             _ minimum: Int, _ suggested: Int, _ energy: EnergyLevel,
                             _ places: Set<PlaceContext> = [], done: String.LocalizationValue,
                             steps: [String.LocalizationValue] = []) -> ActivityItem {
        ActivityItem(id: ActivityItem.catalogPrefix + id, title: String(localized: title),
                     steps: steps.map { String(localized: $0) }, minMinutes: minimum,
                     suggestedMinutes: suggested, area: area, places: places, energy: energy,
                     doneWhen: String(localized: done), version: version)
    }

    private static let study: [ActivityItem] = [
        item("study.vocab", .study, "Review five vocabulary words", 3, 5, .low, done: "You said each one from memory once."),
        item("study.summary", .study, "Explain one idea in three sentences", 5, 10, .medium, done: "Someone new to it could follow your three sentences.",
             steps: ["Pick one idea from this week", "Write three plain sentences", "Mark the part you were unsure about"]),
        item("study.problem", .study, "Work through one problem slowly", 10, 15, .medium, [.home, .quiet], done: "You reached an answer or found the step you’re stuck on."),
        item("study.recall", .study, "Write down everything you remember", 5, 10, .medium, done: "You filled the page, then checked it against your notes."),
        item("study.read", .study, "Read four pages without stopping", 8, 15, .medium, [.home, .quiet], done: "You reached the end of page four."),
        item("study.deep", .study, "Finish one full practice set", 30, 45, .high, [.home, .quiet], done: "Every question has an attempt."),
        item("study.setup", .study, "Set out tomorrow’s study materials", 2, 5, .low, [.home], done: "You could start tomorrow without looking for anything.")
    ]

    private static let create: [ActivityItem] = [
        item("create.reflection", .create, "Photograph a reflection", 5, 10, .low, done: "You kept one photo you like.",
             steps: ["Look for glass, water or metal", "Move closer than feels natural", "Keep one"]),
        item("create.photowalk", .create, "Take a short photo walk", 10, 15, .medium, [.away], done: "You came back with at least three frames."),
        item("create.choose", .create, "Pick three photos for your collection", 5, 10, .low, done: "Three photos are set aside together."),
        item("create.sketch", .create, "Sketch the object nearest to you", 5, 10, .low, done: "The page has one finished outline."),
        item("create.paragraph", .create, "Write one honest paragraph", 5, 15, .medium, [.quiet, .home], done: "The paragraph has an ending."),
        item("create.clips", .create, "Organize your practice clips", 10, 20, .low, [.home], done: "Your clips are named or deleted."),
        item("create.piece", .create, "Take one piece from start to rough finish", 30, 45, .high, [.home, .quiet], done: "It exists from beginning to end, however rough.")
    ]

    private static let move: [ActivityItem] = [
        item("move.stretch", .move, "Stretch your neck and shoulders", 3, 5, .low, done: "Both sides feel looser."),
        item("move.block", .move, "Walk around the block", 8, 12, .low, [.away], done: "You’re back where you started."),
        item("move.song", .move, "Dance to three songs", 8, 12, .medium, [.home], done: "The third song ended."),
        item("move.strength", .move, "Do an easy strength circuit", 10, 15, .medium, [.home], done: "You finished two comfortable rounds.",
             steps: ["Choose three movements you know", "Do a comfortable number of each", "Rest, then repeat once"]),
        item("move.skill", .move, "Practice one movement skill", 10, 20, .high, done: "You repeated it until one attempt felt smooth."),
        item("move.longwalk", .move, "Take a long walk somewhere green", 30, 45, .medium, [.away], done: "You spent most of it outdoors."),
        item("move.stairs", .move, "Take the stairs up and down once", 2, 5, .medium, done: "You’re back at the start.")
    ]

    private static let build: [ActivityItem] = [
        item("build.test", .build, "Write one small test", 10, 15, .medium, [.home, .quiet], done: "The test runs, passing or failing."),
        item("build.next", .build, "Write the next step for your project", 3, 5, .low, done: "The step is small enough to start right away."),
        item("build.fix", .build, "Fix one annoying little thing", 10, 20, .medium, [.home], done: "It no longer annoys you."),
        item("build.tidy", .build, "Clear your workspace", 5, 10, .low, [.home], done: "Only what you need is in reach."),
        item("build.prototype", .build, "Build the ugliest version that works", 30, 45, .high, [.home, .quiet], done: "It does one thing, once."),
        item("build.learn", .build, "Read how someone else solved it", 8, 15, .medium, done: "You wrote down one thing to try."),
        item("build.show", .build, "Show your work to one person", 5, 10, .medium, done: "They’ve seen it.")
    ]

    private static let friends: [ActivityItem] = [
        item("friends.message", .friends, "Send someone a specific thank-you", 2, 5, .low, done: "You sent it."),
        item("friends.call", .friends, "Call a friend you miss", 10, 20, .medium, [.quiet, .home, .away], done: "You talked, or left a voice message."),
        item("friends.plan", .friends, "Suggest a plan with a day and time", 3, 5, .low, done: "The invitation has a real day in it."),
        item("friends.walk", .friends, "Walk and talk with someone", 15, 30, .low, [.away], done: "You walked back together."),
        item("friends.cook", .friends, "Make a snack to share", 10, 20, .medium, [.home], done: "Someone else had some."),
        item("friends.game", .friends, "Play one round of something together", 15, 30, .low, done: "The round finished."),
        item("friends.photo", .friends, "Send a photo that made you think of them", 2, 5, .low, done: "You sent it, with one line about why.")
    ]

    private static let rest: [ActivityItem] = [
        item("rest.outside", .rest, "Sit outside for a few minutes", 3, 10, .low, [.away, .home], done: "You were outside for as long as felt good."),
        item("rest.nothing", .rest, "Do nothing on purpose", 2, 5, .low, done: "You stopped when you wanted to."),
        item("rest.tea", .rest, "Make a warm drink and finish it", 8, 10, .low, [.home], done: "The cup is empty."),
        item("rest.album", .rest, "Listen to one side of an album", 15, 20, .low, [.home, .quiet], done: "The last song faded out."),
        item("rest.lie", .rest, "Lie down with your eyes closed", 5, 15, .low, [.home, .quiet], done: "You got up when you felt ready."),
        item("rest.bath", .rest, "Take a slow shower or bath", 15, 25, .low, [.home], done: "You didn’t rush."),
        item("rest.novel", .rest, "Read something just for fun", 10, 30, .low, done: "You stopped at a good place.")
    ]

    /// Catalog entries with the person's edits applied, followed by their own activities.
    static func resolved(with saved: [ActivityItem]) -> [ActivityItem] {
        let overrides = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        return all.map { overrides[$0.id] ?? $0 } + saved.filter { byID[$0.id] == nil }
    }
}
