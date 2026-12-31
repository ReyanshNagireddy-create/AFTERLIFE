# QA

Last full run: 30 December 2026. Xcode 26.2 (17C52), iOS 26.2 simulators, source fingerprint `40c7fb781e4a` (`tools/fingerprint.sh`).

## Results

| App | Tests | Passed | Failed | Skipped | Result bundles in `.build/verification` |
| --- | --- | --- | --- | --- | --- |
| AfterlifeLocal | 108 unit, 12 UI | 120 | 0 | 0 | `AfterlifeLocal-split1-1798666167`, `AfterlifeLocal-split2-1798666167` |
| AfterlifeConnected | 115 unit, 2 UI | 117 | 0 | 0 | `AfterlifeConnected-split1-1798666645`, `AfterlifeConnected-split2-1798666645` |

The Connected unit tests are the same 108 plus 7 of its own. Debug and Release builds of both apps succeed with no warnings.

Nothing here ran on a physical iPhone.

## Commands

Set a simulator first: `export SIMULATOR_UDID=<identifier>`

| What | Command |
| --- | --- |
| Build for testing | `tools/build.sh AfterlifeLocal build-for-testing` |
| Build and run every test | `tools/build.sh AfterlifeLocal test` |
| The same for Connected | `tools/build.sh AfterlifeConnected test` |
| Run built tests on two simulators at once | `tools/test_split.sh AfterlifeLocal "<udid>=AfterlifeTests" "<udid>=AfterlifeUITests"` |
| Release build without signing | See [Docs/SETUP.md](Docs/SETUP.md) |
| Inspect a Release app | `tools/check_release.sh <path to .app>` |

Two things can fail a test without the app being at fault:

- **The first tap after starting a simulator can be lost.** Run one short test first and ignore its result.
- **Too many open simulators.** On a 16 GB Mac with five open, touches timed out ("Timed out while synthesizing event"). Close the others or test one simulator at a time.

The test scripts fail if the app or test host restarts, because Xcode can otherwise report a crashed run as passed. That's how the Screen Time disconnect crash was found.

## What the tests cover

| Area | Covered by |
| --- | --- |
| First launch | Clean start, skip, half-finished setup restored, sample leaves real records alone |
| Sessions | Pause, relaunch mid-session, force quit, cancel, finishing twice, changed clock, corrections, no negative time, one record only |
| Learning | Neutral start, 28-day half weight, missing and unsure answers ignored, order changes, hidden and too-long ideas left out, stable order, forgetting survives a relaunch |
| History | No double counting, week starts, midnight, travel, daylight saving both ways, partial weeks, unknown versus zero |
| Experiments | Balanced stable schedules, weekdays, pausing, not following, too little data, the 13-of-14 case (50%, 71.4%, +21.4 points), sign flips when routines swap, medians, archived results, a length for each routine |
| Future | 720 minutes, 540 minutes, zero follow-through, history unchanged, undo, milestones |
| Memories | No photo, missing file, bad photo, empty week, repeatable recap, stopped video, private by default, temporary files removed, notes to yourself, challenges |
| Storage | Relaunch, migration, backup and restore, duplicates, impossible values, oversized and unsafe files, failed restore rolled back, erase leaves no text behind |
| Capabilities | Denied, revoked, no duplicate reminders, stale widget, disconnecting, nothing private in the shared folder |
| Contrast | Every text and background pairing in four appearances |

UI journeys: a full 15-minute flow from a clean install on a fast clock; force quit during a session; sample data explored and exited; a memory created, edited, exported and deleted; a recap to its last page; scrolling a full journal; notes to yourself and challenges; the widget before and after opting in; Connected with no approval.

## Looked at by eye

Screenshots are in `.build/shots` (ignored by git, fictional data only).

| Set | Screens |
| --- | --- |
| Light, 12 Pro Max | Onboarding, all tabs, session, pause, reflection, recap, sharing, sheets, settings, notes, challenges |
| Dark, 12 Pro Max | All tabs and sheets |
| Dark with increased contrast, Reduce Motion on | All tabs, experiment, memory and sharing screens |
| Largest accessibility text, iPhone SE | All tabs, sheets and settings |
| Home screen, iPhone SE | Icon, small and medium widgets. The Lock Screen widget hasn't been seen. |

Apple's automated accessibility audit passes on all five tabs, with two documented exceptions in `ScreenTests.testAudit`: text faintly visible through the floating tab bar, and "10 min" being read aloud as "10 minutes".

## Measured

On this Mac's simulator, so a phone will differ. The history is a made-up year with 2,838 sessions.

| What | Time |
| --- | --- |
| Work out Insights | 18 ms |
| Rank suggestions | 3 ms |
| Look for patterns | 2 ms |
| Build a year recap | 10 ms |
| Save the whole history | 1.0 s |
| Load the whole history | 138 ms |
| Export it (2.9 MB) | 71 ms |
| Render a 5.6-second recap video | 2.6 s |
| Processor use while a session runs | 0.8% of one core |
| Memory while a session runs | 59 MB |

## Still to check on a real iPhone

None of these are done.

- [ ] Install AfterlifeLocal on the iPhone 12 Pro Max and complete a 15-minute session
- [ ] Lock the phone during a session, and force quit during one
- [ ] Turn on a reminder, receive it, and open the app from it
- [ ] Restart the phone and open the app before unlocking
- [ ] VoiceOver from start to finish: Today, a session, a chart, an experiment
- [ ] Add photos taken on the phone, including one still in iCloud
- [ ] Make and share a recap video
- [ ] Export a backup to Files and restore it
- [ ] Battery and warmth over a normal day
- [ ] Connected: approve Screen Time, choose apps, see today and the past week, then remove access in Settings
- [ ] Connected: small, medium and Lock Screen widgets, including after midnight

## Not covered

- **iOS 17 and 18.** The app is built for iOS 17 and newer features are guarded, but only an iOS 26.2 simulator is installed here.
- **Screen Time reports with real data.** iOS doesn't provide them in the simulator.
- **VoiceOver by ear.** Labels are checked by Apple's audit, not by listening.
- **A signed archive, TestFlight or App Store review.** None attempted.
