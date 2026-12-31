# Data map

How records are stored, moved and removed. For the plain-language version, see [PRIVACY.md](../PRIVACY.md).

## Files

| What | Where, inside the app's private container | Protection | In phone backups |
| --- | --- | --- | --- |
| Database | `Library/Application Support/Afterlife/Afterlife.store` | After first unlock | Yes |
| Photos | `Library/Application Support/Afterlife/Media/` | Complete | Yes |
| Screen Time choices (Connected) | `Library/Application Support/ScreenTimeScope.json` | Complete | No |
| Widget snapshot (Connected) | App Group folder, `today-widget.json` | After first unlock | Not excluded |
| Sharing files | Temporary folder, `AfterlifeExports/` | Complete | No |
| Sample photos | Temporary folder, `AfterlifeSample-…/` | iOS default | No |

Sample records live in memory only.

## Records

Every record has a permanent identifier and created and modified dates. Days are stored as calendar days, so travel and clock changes don't move them. Durations are whole seconds.

| Record | Points to |
| --- | --- |
| Profile | One per install |
| Goal | – |
| Activity | Goals |
| Plan item, repeating plan | Goal, series |
| Session | Goal, plan item, experiment day. Keeps its own copy of the title, minutes and area |
| Phone time note | A session, only if you link one |
| Suggestion event | The activity shown |
| Experiment | Activity, earlier version |
| Experiment day, answer | Experiment, session |
| Memory | Goal, session, photo |
| Capsule | Photo |
| Week note | A memory chosen as the highlight |
| Milestone, saved plan | Goal |
| Challenge | – |

## Deleting

| You delete | What goes with it | What stays |
| --- | --- | --- |
| Goal | Its unfinished plans, repeating plans, skill path and saved plans. The app counts them for you first. | Its history, unless you choose to delete that too. Archiving keeps everything. |
| Session | – | Memories and phone time notes lose only the link. An experiment answer that came from it becomes missing, with the reason. |
| Experiment | Its schedule and answers | Sessions done during it |
| Memory or capsule | Its photo files | Anything else that mentioned it, without the link |
| Repeating plan | Future unfinished copies | Past ones |

Most deletions can be undone from the message that appears. Memories, capsules and goals ask first, because they can't.

## Writing

1. A change is made in memory and compared with what was there before.
2. The difference is written in one transaction, in order.
3. If that fails, the app reloads what's really saved and says the change wasn't kept.

Timers are worked out from timestamps. Nothing is written every second.

## Versions

| Version | Change |
| --- | --- |
| 1 | First schema |
| 2 | Added week notes and challenges. Existing records aren't rewritten. |

A failed migration stops with a message. It never deletes the old file.

## Backup file (`.afterlifebackup`)

JSON: format name, version, date, every record, and optional photos with a checksum each.

- Refused if it's over 400 MB, has a photo over 12 MB, more than 100,000 records of one kind, repeated identifiers, impossible values, unsafe file names, a wrong checksum, or a newer version.
- You see what's inside before anything changes.
- Restoring replaces everything in one transaction. If any part fails, records and photos go back to how they were.
- Left out: Screen Time choices, permissions, the widget setting. A running timer is saved as paused.

## Invitation file (`.afterlifechallenge`)

Small JSON with a title, an activity, dates and a version. Text length and dates are checked, hidden characters are refused, and links are never followed. Nothing is added until you accept.
