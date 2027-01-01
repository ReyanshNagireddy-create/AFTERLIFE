# Changelog

Material requests and how each was resolved. The newest explicit request wins.

## 2.0 (in progress on `redesign/v2`, 31 December 2026)

**Requests:** replace the whole look and feel, then make screen time, school and attention the main direction, with Intent, Weekly Replay, Butterfly Effect and Algorithm Mirror first.

### New

- **Plans before opening an app.** Reason, length, one bell. Done, +5 min, or end without feedback. Works from Today, a Home Screen shortcut or a notification.
- **Weekly Replay.** Seven lines on a night sky, down to the second. Scrub, pinch from a week to a second, line up two days, play it back, and read every number's definition, source and gaps.
- **Butterfly Effect and schoolwork.** By hand, from a spreadsheet, from a calendar, or from Google Classroom.
- **Algorithm Mirror.** What the app learned about your reminders, the answers behind it, and buttons to correct, forget, pause or reset it.
- **What my phone knows.** Every source, how exact it is, and how to stop it.
- **Export with a preview.** PDF or spreadsheet. School names stay out unless you add them, and you can leave out single records.
- **A living landscape** in six lights, replacing the sun and contour lines.
- **The constellation.** One star for each finished activity, in the same place for good.
- New versions of Today, sessions, reflection, Insights, Future, Experiments, Memories, recaps, welcome, widget, icon and launch screen.

### Kept

The suggestion ranking, experiment rules, projection math, database, backups and Screen Time code. Version 1 backups still open. The database gained a third version that adds tables and rewrites nothing.

### Found by testing, and fixed

- **The app crashed at launch on a real iPhone, every time.** Only the optimized Release build did, and the tests had only ever run the Debug build. The database was asked to sort by a key path made through a protocol, which SwiftData can't match to a column once the compiler optimizes it. The app now sorts the rows itself. Version 1.0 sorts the same way. `tools/test_release.sh` now runs the unit tests against the optimized app, and it fails on the old code.
- **The app could crash while something was animating** on a busy phone, for example when opening a day in the replay. iOS sometimes animates on a background thread, and 13 of the drawings weren't built for that. Reproduced on the old code with the processor busy, then run three times on the new code under the same load without a crash. Version 1.0 has the same weakness.
- **Answering a reminder with the app closed crashed the app in the background,** just after the answer was saved. Version 1.0 has this weakness too.
- **Both crashes had hidden behind passing tests.** The test scripts now also look for iOS crash reports, and the build stops if the unsafe kind of drawing comes back.
- **The shortcut stopped on a message** and only opened your app after another tap. Two answers now go straight to the app. Found by running it in Apple's Shortcuts app.
- **A plan started only from a shortcut could never ring,** because a shortcut can't ask for permission. The "How long?" question now says so, and the running plan and the setup page offer "Allow reminders".
- **It asked whether to keep a plan whose time was already up.** That plan now closes as "Outcome unknown".
- **A session ended by sliding a plain black page away.** It now fades into the same sky on Today. Only the recording showed this.
- **Memories opened with its sky squeezed into a strip** for half a second after a new star.
- **The tab bar could stay white over the night sky,** on Today a bright button behind it blurred its labels, and closing the star list made it blink.
- **In a recap, the moon sat on the progress bar** and looked like a slider's handle. It now hangs lower.
- **The recap's last question was hard to read while typing,** over a bright cloud. The sky now darkens behind it.
- **The session clock was weak by day,** as low as 2.1 to 1, and "Paused" almost vanished. The sky inside the ring is now deeper. A new test measures these pages too, and found the welcome headline a little faint at dawn on a small phone. That's fixed as well.
- **A milestone's star moved if you traveled.** It now keeps the day it was reached.
- **After weeks away, the constellation opened on an empty sky.** It now opens on your newest stars.
- **A chart read raw day numbers aloud.** VoiceOver now steps through it a day at a time, with dates.
- **Words on a bright sky were too faint** by day. The picture now darkens behind them.
- **The question about the last reminder blocked the next plan,** and was asked even when notifications were off.
- **"Outcome unknown" was recorded but never shown.** It now has its own row in the numbers.
- **Small targets.** Several crosses and arrows could only be tapped on the symbol itself.
- **At the largest text size,** the constellation's buttons slid off the edge and a plan's name was cut short.
- **On a small phone, a new plan's clock started behind the tab bar.** The page now moves to it.
- **On Insights, a long goal name touched its time,** and at the largest text size a week's name slid under the "Stars" menu.
- **Save looked ready** on forms that weren't. It now dims.
- **The app flashed white** between the launch screen and the first page.

### Decisions made where the briefs left room

- **Where they disagreed on timing,** the second brief won: 120 ms for a press and 220 ms for a selection.
- **Light mode stays.** Only the sky, sessions, replay and constellation are always dark.
- **The bell respects Silent mode and Focus.** Ringing through them needs a special permission from Apple, and the brief ruled it out.
- **A late "+5 min" counts from when you tap it.** An early one adds exactly 300 seconds to the deadline.

## 1.0 (30 December 2026)

**Request:** build the complete native iPhone app from the 18-section brief, starting with AfterlifeLocal.

Built:

- Onboarding, Today, sessions, reflections, plan, Insights, Future, Experiments, Memories, recaps, capsules, challenges, reminders, backup and restore, sample week, erase.
- AfterlifeConnected with Apple's Screen Time report and a Today widget.

Problems found by testing, and fixed:

- **Freeze in Memories.** Scrolling after finishing a recap could hang the app. The journal now uses a standard list.
- **Crash when disconnecting Screen Time** (Connected). iOS replied on a background queue that the code didn't allow for.
- **Erased text could linger** in the database file. Erase now empties the file itself.
- **The sample could reach the real widget** if it was opened within a fraction of a second of a change. Updates are now decided before the sample can open.
- **Recap pages turned by themselves** after you'd moved by hand. Turning a page now stops playback.
- **Experiment times.** The "shorter blocks" test offered one length for both routines. Each routine now has its own.
- **A running timer used too much power.** The session picture redrew 60 times a second. It now changes once a second, which cut processor use from about 16% of one core to under 1% in the simulator.
- **Widget lines ran through the words.** The art now stays in the top third.
- Text was cut off, overlapped or broken mid-word at the largest text sizes on several screens and sheets.
- Form rows used the system's grey in dark mode instead of the app's own color, and erasing didn't look different from other buttons.

Decisions made where the brief left room:

- A planned time you set yourself, and a timer you started, can notify you inside quiet hours. Quiet hours and the daily limit apply to reminders the app offers.
- "Too hard" rests an idea for 14 days. "Wrong time" rests it for that part of the day.
- Connected and Local use different app identifiers and link addresses, so both can be installed.
