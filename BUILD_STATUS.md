# Build status

Updated 30 December 2026.

**Milestone:** all 18 sections built. Both apps build and pass their tests in the simulator. Nothing has been checked on a physical iPhone.

| Section | State |
| --- | --- |
| Shell, storage, sessions | Done |
| Today, catalog, suggestions, reflections | Done |
| Insights, Experiments, Future, skill path | Done |
| Memories, recaps, video, notes to yourself, challenges | Done |
| Reminders, backup, restore, sample, erase | Done; real notification delivery not yet checked on a phone |
| Connected: widget | Done in the simulator |
| Connected: Screen Time report | Built and compiles. Its connect, denied and disconnected states are handled; real data needs a phone and a paid membership |
| Accessibility and design pass | Done in the simulator |
| Documents | Done |

## Test results

120 of 120 pass for AfterlifeLocal and 117 of 117 for AfterlifeConnected, on iOS 26.2 simulators. See [QA.md](QA.md) for commands and what isn't covered.

## Decisions

- **Local first.** AfterlifeLocal has every feature that doesn't need Apple's special permission.
- **One in-memory workspace, saved as differences.** Every change is one transaction. A failed save puts the screen back to what's stored.
- **Suggestions are plain arithmetic** that you can read in "Why this?". No model file and no Apple Intelligence, so it works on the 12 Pro Max.
- **Screen Time numbers never reach the app.** iOS draws them in a separate process with no shared folder.

## Blocked on something outside the code

| What | Needs |
| --- | --- |
| Connected on an iPhone | Paid Apple Developer Program membership |
| Connected on TestFlight or the App Store | That, plus Apple's approval for Family Controls distribution |
| Checking iOS 17 and 18 | Those simulators, or a phone running them |

## Next action

Run AfterlifeLocal on the iPhone 12 Pro Max and work through the device checklist in QA.md.
