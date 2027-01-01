# QA

Last full run: 31 December 2026. Xcode 26.2 (17C52), iOS 26.2 simulators, source fingerprint `9fd969960e44` (`tools/fingerprint.sh`).

**That run came before the launch crash was fixed.** The fix changed how `RecordStore` sorts what it reads. Since then the 216 Local unit tests have passed against the optimized app on both simulators. The full run hasn't been repeated yet.

Everything below was done in the simulator with fictional data, except where the device checklist says otherwise.

## Results

| App | Simulator | Unit | UI | Failed |
| --- | --- | --- | --- | --- |
| AfterlifeLocal | 12 Pro Max | 216 | 19 | 0 |
| AfterlifeLocal | SE | 216 | 19 | 0 |
| AfterlifeConnected | 12 Pro Max | 223 | 2 | 0 |

The Connected unit tests are the Local ones plus 7 of its own. The two recording tours are skipped in ordinary runs. They ran separately and passed.

The run before this one wasn't clean. One iPhone SE test, `testTodayAndSettingsSheets`, failed: its own scrolling put a Settings row under the title and tapped it there, so the page never opened. The app was fine. The test now scrolls back to the row and checks each page's title, and then passed five times in a row on the SE. The same run also ran out of disk space on the 12 Pro Max.

## Commands

Set a simulator first: `export SIMULATOR_UDID=<identifier>`

| What | Command |
| --- | --- |
| Build for testing | `tools/build.sh AfterlifeLocal build-for-testing` |
| Build and run every test | `tools/build.sh AfterlifeLocal test` |
| The same for Connected | `tools/build.sh AfterlifeConnected test` |
| Run built tests on two simulators at once | `tools/test_split.sh AfterlifeLocal "<udid>=AfterlifeTests" "<udid>=AfterlifeUITests"` |
| Release build without signing | See [Docs/SETUP.md](Docs/SETUP.md) |
| Run the unit tests against the optimized app | `tools/test_release.sh AfterlifeLocal` |
| Record the scripted tour | `tools/tour.sh testActivities <file.mp4>` or `testAttention` |
| Inspect a Release app | `tools/check_release.sh <path to .app>` |

Two things can fail a test without the app being at fault:

- **The first tap after starting a simulator can be lost.** Run one short test first and ignore its result.
- **Too many open simulators.** On this 16 GB Mac with five open, touches timed out and swap filled the disk until a run was cut off. Close the others and test one at a time, or run one test class at a time when the disk is low.

**Run `tools/test_release.sh` before putting a build on a phone.** On 1 January 2027 the first build opened on the iPhone crashed at launch, three times out of three, although every Debug test had passed. Inspecting a Release app isn't the same as running it.

The test scripts fail if the app or test host restarts, because Xcode can otherwise report a crashed run as passed. That's how the Screen Time disconnect crash was found. They also fail if iOS wrote a crash report for the app during the run (`tools/crash_reports.sh`). Two crashes had been missed without that check: one while animating on a busy processor, one after answering a reminder with the app closed. Both are described in `CHANGELOG.md`.

## What the tests cover

| Area | Covered by |
| --- | --- |
| Plans and the bell | One running at a time, one fixed deadline, early "+5 min" adds exactly 300 seconds, late "+5 min" counts from the tap, quiet hours, denied notifications, no reminder, canceled shortcut, repeated taps, changed clock and time zone, "Outcome unknown" |
| Timeline | Second-exact, minute, date-only and estimated times shown differently; opened and closed signals paired, missing, doubled and out of order; overlaps counted once; planned time never counted as spent |
| Weekly numbers | Known answers for each number, unfinished weeks cut at the same moment, small samples, the numbers agreeing with the records and the export |
| Schoolwork | Date-only deadlines, changed deadlines, returned and turned in again, late work, spreadsheet errors, a second account kept out |
| Classroom | Sign-in request and reply, missing permission, expiry, paging, partial failure, limits, a school that refuses. All with made-up replies. |
| Butterfly Effect | Six pairs over three weeks, one observation a day, matching, unknown versus none, opposites, no headline too early |
| Reminder learning | Even start, 28-day half weight, 1 in 10 tries, "Too often", five answers before any claim, forgetting, pausing, resetting, only answers count |
| Export | Formulas made harmless, names left out, single records left out, the PDF as well as the spreadsheet |
| Constellation | Same record, same place; edits and deletions; travel; filters; pinch, drag and tap math; where it opens after time away |
| Landscape | The shader compiles and draws, six skies at their own hours, no jumps, less work when hot, in Low Power Mode or with Reduce Motion |
| Activities | First launch, sessions, force quit, learning, history, experiments, projections, memories, backups, migration from versions 1 and 2, erase |
| Contrast | Every pair of colors in four appearances. On the landscape, real pixels at all six lights, at least 4.5 to 1: Today, the welcome, a session and its questions |

UI journeys on both sizes: a plan from start to finish; an unanswered plan; replaying a week and leaving a record out of an export; Butterfly Effect, Mirror and schoolwork; the constellation; a clean install to the first star; force quit during a session; a memory from start to finish; a recap to its last page; the sample explored and left; every tab, sheet and settings page; the largest text size. Connected adds the widget before and after opting in, and Screen Time with no approval.

**Apple's accessibility audit** passes on all five tabs, with three documented exceptions in `ScreenTests.testAudit`. The third is contrast over the landscape and glass, which the audit can't sample; the test measures those words from pixels instead.

## Pictures and recordings

All in `.build/v2` (ignored by git, fictional data only).

| File | Shows |
| --- | --- |
| `before-after.png` | The five tabs in version 1 and now, with the same made-up data |
| `max-activities.mp4`, `se-activities.mp4` | Launch, choosing a time, a session, the new star, moving through the constellation, a weekly recap |
| `max-attention.mp4`, `se-attention.mp4` | A plan with +5 min, scrubbing the replay, Butterfly Effect, Algorithm Mirror |
| `screens/` | Every screen the tests opened, on both sizes |

## Measured

On this Mac, so a phone will differ.

| What | Result |
| --- | --- |
| Today with its live sky, not touched | Under 3% of one core, 45 MB |
| A running session with its live sky | About 8 to 12% of one core, 71 MB |
| Drawing one picture of the sky, full size | 1.5 to 3.7 ms |
| Shaping the mountains, once per size | 33 to 41 ms |

The last two come from a small test program that runs the same shader on this Mac's graphics chip.

**No frame rate has been measured on an iPhone or claimed.** The design targets are in [DESIGN.md](DESIGN.md).

## Device checklist

| Check | State |
| --- | --- |
| Install AfterlifeLocal on the iPhone 12 Pro Max | Tested: installed on iOS 26.7.3 |
| Open it and keep it open | Failed on 1 January 2027: crashed at launch. Fixed, and the fixed build is installed. iOS hasn't allowed it to open yet, because it wants the developer trusted again. |
| Home Screen shortcut: Start Intent, then the app opens | Awaiting device. Works in the simulator, from Apple's Shortcuts app: purpose, minutes, then News opened. |
| Canceling the shortcut leaves no plan and no reminder | Awaiting device. In the simulator, canceling a two-step shortcut saved nothing and the second app stayed closed. |
| "Is Opened" and "Is Closed" automations, including opening Control Center | Awaiting device |
| Bell on a locked phone | Awaiting device. In the simulator the reminder arrived on the locked screen with its three buttons. Its sound wasn't checked. |
| Bell with Silent mode, with Focus, with headphones | Awaiting device |
| Done and +5 min from the lock screen | Awaiting device. In the simulator, both worked with the app closed and the phone locked. +5 min moved the deadline exactly 300 seconds. End without feedback was answered from a banner with the app closed. |
| Session over 30 minutes with the phone locked, and after a force quit | Awaiting device. Tested with a simulated clock. |
| Restart the phone and open the app before unlocking | Awaiting device |
| Calendar permission and import | Awaiting device |
| Google Classroom sign-in | Blocked: needs a Google client ID, and maybe the school's approval |
| Screen Time approval and report | Blocked: needs a paid Apple Developer membership |
| Widgets on a phone, including after midnight | Blocked: same membership |
| VoiceOver by ear: Today, a plan, the replay, the constellation as a list | Awaiting device |
| Frame rate, battery and warmth of the landscape | Awaiting device |
| Tilting the phone moves the landscape slightly | Awaiting device. A simulator has no motion sensor. |
| Haptics | Awaiting device |
| Photos from the phone, including one still in iCloud | Awaiting device |
| Export a backup to Files and restore it | Awaiting device |

## Known flaws

- **The tab bar turns light for up to a second** the first time Memories opens, and when a white page gives way to the night sky. iOS 26 picks its own look for glass and takes a moment to change it.

## Not covered

- **iOS 17 and 18.** The app is built for iOS 17 and newer features are guarded, but only iOS 26.2 is installed here.
- **Screen Time reports with real data.** iOS doesn't provide them in the simulator.
- **A real school account.**
- **A signed archive, TestFlight or App Store review.** None attempted.
