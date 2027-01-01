# Build status

Updated 1 January 2027. Branch `redesign/v2`, from `v1.0-baseline`. On GitHub since 1 January 2027, in a private repository.

**Milestone:** version 2 is built. Both apps build and pass their tests in the simulator. AfterlifeLocal is installed on the iPhone 12 Pro Max. The first build crashed there at launch. That's fixed and the new build is installed, but it hasn't been seen running on the phone yet.

## Test results

| App | Version 1 baseline | Now |
| --- | --- | --- |
| AfterlifeLocal | 120 passed | 235 passed (216 unit, 19 UI), on a large and a small iPhone simulator |
| AfterlifeConnected | 117 passed | 225 passed (223 unit, 2 UI) |

No version 1 test was removed to make a build pass. Tests of screens that changed were rewritten to check the same outcome. Commands and gaps are in [QA.md](QA.md).

## Screen time, school and attention

| Part | State |
| --- | --- |
| Plans, the bell, Done / +5 min / End | Done. Run for real in the simulator, from Apple's Shortcuts app and a locked screen. |
| Home Screen shortcut and open/close signals | Actions done. Automations need a phone. |
| Weekly Replay and its report | Done |
| Private PDF and spreadsheet export | Done |
| Schoolwork by hand, spreadsheet or calendar | Done. The iOS calendar permission needs a phone. |
| Google Classroom | Code done and tested with made-up replies. Never connected to Google: it needs a client ID. |
| Butterfly Effect | Done |
| Algorithm Mirror and reminder learning | Done |
| Screen Time report | Builds. Needs a paid membership and a phone. |

## Redesign

| Part | State |
| --- | --- |
| Colors, type, spacing, motion, haptics | Done. Haptics need a phone. |
| Living landscape in six lights | Done. Frame rate not measured on a phone. |
| Today, constellation, session, reflection | Done |
| Insights, Future, Experiments, Memories, recap | Done |
| Reduce Motion, Reduce Transparency, large text, contrast, VoiceOver labels | Done in the simulator |

## Decisions

- **Local first.** AfterlifeLocal has every feature that doesn't need Apple's special permission.
- **One in-memory workspace, saved as differences.** Every change is one transaction. A failed save puts the screen back to what's stored.
- **All learning is arithmetic you can read,** done on the phone. No outside AI.
- **Screen Time numbers never reach the app.** iOS draws them in a separate process with no shared folder, so they're never in the learning, the replay or an export.
- **No combined "real" screen time.** Plans, signals and Screen Time measure different things, so they're never added up.

## Needs you

| What | Needs |
| --- | --- |
| Device checks in [QA.md](QA.md) | Your iPhone 12 Pro Max |
| Google Classroom | An iOS client ID in `Config/School.local.xcconfig`, and maybe your school's approval. Steps in [Docs/SETUP.md](Docs/SETUP.md). |
| Connected on a phone | Paid Apple Developer Program membership |
| Connected on TestFlight or the App Store | That, plus Apple's approval for Family Controls distribution |

## Next action

Trust the developer on the iPhone again, confirm that the fixed build stays open, then work through the device checklist, starting with the shortcut and the bell on a locked phone.
