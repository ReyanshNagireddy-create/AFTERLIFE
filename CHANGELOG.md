# Changelog

Material requests and how each was resolved. The newest explicit request wins.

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
