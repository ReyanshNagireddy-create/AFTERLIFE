import Foundation

extension CueKind {
    var title: String {
        switch self {
        case .bell: String(localized: "Short bell")
        case .systemSound: String(localized: "Phone’s own sound")
        case .silentBanner: String(localized: "Silent banner")
        case .purposeReminder: String(localized: "What you came for")
        case .briefReflection: String(localized: "A short question")
        case .nextActivity: String(localized: "Your next activity")
        case .off: String(localized: "No reminder")
        }
    }
    var detail: String {
        switch self {
        case .bell: String(localized: "One soft bell with a banner")
        case .systemSound: String(localized: "The sound your phone uses for notifications")
        case .silentBanner: String(localized: "A banner with no sound")
        case .purposeReminder: String(localized: "A silent banner that names your reason")
        case .briefReflection: String(localized: "A silent banner that asks one question")
        case .nextActivity: String(localized: "A silent banner with something you chose to do next")
        case .off: String(localized: "The time shows in Afterlife only")
        }
    }
    var symbol: String {
        switch self {
        case .bell: "bell"
        case .systemSound: "speaker.wave.2"
        case .silentBanner: "bell.slash"
        case .purposeReminder: "text.bubble"
        case .briefReflection: "questionmark.bubble"
        case .nextActivity: "arrow.forward.circle"
        case .off: "circle.slash"
        }
    }
}

extension CueReason {
    var title: String {
        switch self {
        case .yourChoice: String(localized: "This is the reminder you chose.")
        case .learned: String(localized: "Your ratings put this one ahead.")
        case .trying: String(localized: "Trying one you approved, to compare.")
        case .experiment: String(localized: "Your experiment picked this one for today.")
        case .silencedForQuietHours: String(localized: "It’s quiet hours, so there’s no sound.")
        case .dailyLimit: String(localized: "You’ve reached the daily limit you set, so it shows in Afterlife only.")
        }
    }
}

extension IntentEnding {
    var title: String {
        switch self {
        case .done: String(localized: "Done")
        case .ended: String(localized: "Ended")
        case .replaced: String(localized: "Replaced by a new plan")
        case .unknown: String(localized: "Outcome unknown")
        }
    }
}

extension DelayReason {
    var title: String {
        switch self {
        case .practiceRanLate: String(localized: "Practice ran late")
        case .anotherDeadline: String(localized: "Another deadline came first")
        case .assignmentChanged: String(localized: "The assignment changed")
        case .family: String(localized: "Family came first")
        case .tookABreak: String(localized: "I took a break")
        case .choseToWait: String(localized: "I put it off")
        case .startedElsewhere: String(localized: "I started somewhere else")
        case .unclear: String(localized: "I’m not sure")
        }
    }
}

extension RoutineKind {
    var title: String {
        switch self {
        case .school: String(localized: "School")
        case .practice: String(localized: "Practice")
        case .shift: String(localized: "Shift")
        case .other: String(localized: "Something else")
        }
    }
    var symbol: String {
        switch self {
        case .school: "building.columns"
        case .practice: "figure.run"
        case .shift: "briefcase"
        case .other: "calendar"
        }
    }
}

extension TaskState {
    var title: String {
        switch self {
        case .planned: String(localized: "Not due yet")
        case .dueSoon: String(localized: "Due soon")
        case .submitted: String(localized: "Turned in")
        case .submittedLate: String(localized: "Turned in late")
        case .takenBack: String(localized: "Taken back")
        case .pastDue: String(localized: "Past the deadline")
        case .unclear: String(localized: "Unknown")
        }
    }
    var symbol: String {
        switch self {
        case .planned: "circle"
        case .dueSoon: "clock"
        case .submitted: "diamond.fill"
        case .submittedLate: "diamond.lefthalf.filled"
        case .takenBack: "arrow.uturn.backward"
        case .pastDue: "exclamationmark.circle"
        case .unclear: "questionmark.circle"
        }
    }
}

extension EventKind {
    var title: String {
        switch self {
        case .planStarted: String(localized: "Plan started")
        case .planExtended: String(localized: "Added 5 minutes")
        case .planReplaced: String(localized: "Plan replaced")
        case .planDone: String(localized: "Answered Done")
        case .planEnded: String(localized: "Ended the plan")
        case .planUnknown: String(localized: "Deadline passed, no answer")
        case .appOpened: String(localized: "App opened signal")
        case .appClosed: String(localized: "App closed signal")
        case .cueRequested: String(localized: "Reminder requested")
        case .cueDelivered: String(localized: "Reminder seen in Notification Center")
        case .cueAnswered: String(localized: "Reminder answered")
        case .cueRated: String(localized: "Reminder rated")
        case .cueTooOften: String(localized: "Marked too often")
        case .workPlanned: String(localized: "Start time planned")
        case .workStarted: String(localized: "Work started")
        case .workPaused: String(localized: "Work paused")
        case .workResumed: String(localized: "Work resumed")
        case .workFinished: String(localized: "Work finished")
        case .workElsewhere: String(localized: "Said work began elsewhere")
        case .dueObserved: String(localized: "Deadline seen")
        case .submissionCreated: String(localized: "Submission created")
        case .turnedIn: String(localized: "Turned in")
        case .reclaimed: String(localized: "Taken back")
        case .returned: String(localized: "Returned by teacher")
        case .editedAfterTurnIn: String(localized: "Edited after turning in")
        case .experimentAssigned: String(localized: "Experiment chose the reminder")
        case .learningReset: String(localized: "Learning reset")
        case .learningForgot: String(localized: "Pattern forgotten")
        case .learningSwitched: String(localized: "Learning setting changed")
        case .coverageConfirmed: String(localized: "Day confirmed as complete")
        }
    }
}

extension EventSource {
    var title: String {
        switch self {
        case .app: String(localized: "Afterlife")
        case .reminder: String(localized: "Reminder")
        case .shortcut: String(localized: "Shortcut")
        case .automation: String(localized: "Automation")
        case .person: String(localized: "You")
        case .classroom: String(localized: "Classroom")
        case .file: String(localized: "Imported file")
        case .calendar: String(localized: "Calendar")
        case .system: String(localized: "Worked out")
        }
    }
}

extension ReportSection {
    var title: String {
        switch self {
        case .coverage: String(localized: "What’s covered")
        case .intent: String(localized: "Plans")
        case .timing: String(localized: "Timing")
        case .drift: String(localized: "Plan and reality")
        case .school: String(localized: "School")
        case .routine: String(localized: "Your routine")
        case .mirror: String(localized: "Reminders")
        }
    }
    var symbol: String {
        switch self {
        case .coverage: "checklist"
        case .intent: "scope"
        case .timing: "clock"
        case .drift: "arrow.left.and.right"
        case .school: "graduationcap"
        case .routine: "calendar"
        case .mirror: "bell"
        }
    }
}

extension Evidence {
    var title: String {
        switch self {
        case .recorded: String(localized: "Recorded")
        case .estimated: String(localized: "Estimated")
        case .planned: String(localized: "Planned")
        case .openEnded: String(localized: "Unknown end")
        }
    }
}
