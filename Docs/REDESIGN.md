# Redesign ground rules

The app before the redesign is tagged `v1.0-baseline`. The redesign happens on `redesign/v2`. This page lists what may change and what must keep working. It makes no design decisions.

## Keep

| What | Where | Why |
| --- | --- | --- |
| Records and rules | `Afterlife/Domain` | Every other part depends on them |
| Suggestions, insights, experiments, projections, recap facts | `Afterlife/Intelligence` | Tested against known answers |
| Database, migrations, backups, photos | `Afterlife/Data` | People's history has to open after an update |
| Actions, undo, sessions | `Afterlife/App/AppModel*.swift` | Screens call these; they don't hold rules themselves |
| Reminders, Screen Time, links | `Afterlife/Integrations`, `Targets`, `Extensions/ActivityReport/ActivityReport.swift` | Permission and privacy behavior |
| Widget file format | `Shared/WidgetSnapshot.swift` | App and widget must agree |

If a new screen needs different stored data, add a new schema version and a migration. Never edit `AfterlifeSchemaV1` or `AfterlifeSchemaV2`, and keep version 1 backups readable.

## Open to change

| What | Where |
| --- | --- |
| Colors, spacing, type, motion | `Afterlife/Design/Palette.swift` |
| Buttons, chips, forms, rows | `Afterlife/Design/Controls.swift` |
| Horizon artwork | `Afterlife/Design/Horizon.swift` |
| Every screen | `Afterlife/Features`, `Afterlife/App/RootView.swift` |
| Recap images and video | `Afterlife/Features/Recap/RecapRenderer.swift` |
| Widget and Screen Time report layouts | `Extensions/TodayWidget/TodayWidget.swift`, `Extensions/ActivityReport/UsageView.swift` |
| App icon and launch picture | `Afterlife/Resources/Assets.xcassets` |

## Watch for

- **Sample photos use the horizon artwork.** `Data/SampleData.swift` draws them with `HorizonPainter`, so replacing the artwork touches that file too.
- **UI tests find controls by identifier.** They use 67 of the app's 135. Move an identifier to the new control instead of deleting it. When a flow itself changes, update its test in the same commit and keep checking the same outcome.
- **Contrast is tested.** `Tests/Unit/ContrastTests.swift` checks the text color pairings in light, dark and high contrast. Add new pairings there.
- **The session screen redraws once a second on purpose.** Gliding between steps raised processor use from under 1% to about 16% of one core.
- **Accessibility was checked in the simulator:** the largest text size on the smallest iPhone, Reduce Motion, high contrast, and VoiceOver labels through Apple's audit. New screens need the same checks. Nobody has listened to VoiceOver yet.

## Check a change

```
export SIMULATOR_UDID=<simulator id>
tools/build.sh AfterlifeLocal test
tools/build.sh AfterlifeConnected test
```

The baseline is 120 passing tests for AfterlifeLocal and 117 for AfterlifeConnected.

## Go back

`git switch main` returns to the baseline. `git diff v1.0-baseline -- Afterlife/Domain Afterlife/Intelligence Afterlife/Data` shows whether the redesign has touched the parts to keep.
