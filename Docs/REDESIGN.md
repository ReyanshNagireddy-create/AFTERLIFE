# Redesign ground rules

The app before the redesign is tagged `v1.0-baseline`. The redesign happens on `redesign/v2`. This page lists what may change and what must keep working. It makes no design decisions; those are in [DESIGN.md](../DESIGN.md).

**Where it stands:** the redesign is built, along with the plans, replay and school features. The rules below still hold for later changes.

## Keep

| What | Where | Why |
| --- | --- | --- |
| Records and rules | `Afterlife/Domain` | Every other part depends on them |
| Suggestions, insights, experiments, projections, recap facts | `Afterlife/Intelligence` | Tested against known answers |
| Database, migrations, backups, photos | `Afterlife/Data` | People's history has to open after an update |
| Actions, undo, sessions | `Afterlife/App/AppModel*.swift` | Screens call these; they don't hold rules themselves |
| Reminders, Screen Time, links | `Afterlife/Integrations`, `Targets`, `Extensions/ActivityReport/ActivityReport.swift` | Permission and privacy behavior |
| Widget file format | `Shared/WidgetSnapshot.swift` | App and widget must agree |

If a new screen needs different stored data, add a new schema version and a migration. Never edit `AfterlifeSchemaV1`, `V2` or `V3`, and keep version 1 backups readable.

## Open to change

| What | Where |
| --- | --- |
| Colors, spacing, type, motion, haptics | `Afterlife/Design/Palette.swift` |
| Buttons, chips, forms, rows | `Afterlife/Design/Controls.swift` |
| Landscape | `Afterlife/Environment` |
| Stars | `Afterlife/Features/Constellation`, `Afterlife/Intelligence/Constellation.swift` |
| Every screen | `Afterlife/Features`, `Afterlife/App/RootView.swift` |
| Recap images and video | `Afterlife/Features/Recap/RecapRenderer.swift` |
| Widget and Screen Time report layouts | `Extensions/TodayWidget/TodayWidget.swift`, `Extensions/ActivityReport/UsageView.swift` |
| App icon and launch picture | `Afterlife/Resources/Assets.xcassets` |

## Watch for

- **A star's place comes from its record's identifier.** Changing that formula moves everyone's stars.
- **The landscape's shader is text inside a Swift file,** because Xcode's Metal toolchain isn't installed here. A mistake in it shows up when the app runs, not when it builds. `SkyTests` compiles it.
- **UI tests find controls by identifier.** Move an identifier to the new control instead of deleting it. When a flow itself changes, update its test in the same commit and keep checking the same outcome.
- **iOS may animate on a background thread.** An animated view needs `struct X: View, Animatable` with a `nonisolated var animatableData`. The `@preconcurrency Animatable` spelling compiles, then crashes on a busy phone, so `tools/build.sh` refuses it.
- **Reply to a notification on the main thread,** with the completion-handler form of `didReceive`. The `async` form finishes on another thread and iOS then stops the app.
- **A passing test doesn't mean the app didn't crash.** The test scripts check iOS's own crash reports at the end.
- **In a UI test, tell pages apart by their title.** Today's gear behind the Settings sheet is called "Settings" too, so looking for a button with that name always succeeds. `reach` in `Tests/UI/Support.swift` scrolls to a row from either side; tapping one under the title bar does nothing.
- **Watch transitions, not only screenshots.** `tools/tour.sh` records two scripted walks. Several flaws showed up only there.
- **The session cover fades, it doesn't slide.** `SessionCover` in `RootView.swift` keeps the last page on screen until the fade ends. Clear `arrivingStar` there, not earlier.
- **Glass picks its own light or dark look** from what's behind it. `BarShade` keeps the tab bar dark and its labels readable on Today and Memories.
- **Contrast is tested.** `Tests/Unit/ContrastTests.swift` checks the text color pairings in light, dark and high contrast. Add new pairings there.
- **The countdown redraws once a second on purpose.** In version 1, gliding between steps raised processor use from under 1% to about 16% of one core. Now the live sky draws behind it too, at about 10% in the simulator.
- **Accessibility was checked in the simulator:** the largest text size on the smallest iPhone, Reduce Motion, high contrast, and VoiceOver labels through Apple's audit. New screens need the same checks. Nobody has listened to VoiceOver yet.

## Check a change

```
export SIMULATOR_UDID=<simulator id>
tools/build.sh AfterlifeLocal test
tools/build.sh AfterlifeConnected test
```

The baseline was 120 passing tests for AfterlifeLocal and 117 for AfterlifeConnected. Current counts are in [QA.md](../QA.md).

## Go back

`git switch main` returns to the baseline. `git diff v1.0-baseline -- Afterlife/Domain Afterlife/Intelligence Afterlife/Data` shows whether the redesign has touched the parts to keep.
