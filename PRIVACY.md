# Privacy

Afterlife has no server, no account, no ads and no analytics. Everything below stays on the phone unless you export or share it yourself.

It uses the network for one thing: Google Classroom, and only after you connect it. Then it talks to Google and nobody else.

## What's kept, feature by feature

| Feature | What's stored | Where | How it goes away |
| --- | --- | --- | --- |
| Profile and goals | Optional first name, goals, time windows, settings | App database | Edit or delete each one, or Erase everything |
| Plans and sessions | What you planned, start and end times, minutes, your answers, optional notes | App database | Delete the entry; charts and learning update at once |
| Suggestions | Which ideas were shown and what you chose | App database | *Forget learned preferences*, or Erase everything |
| Plans before opening an app | Reason, app name if you typed one, minutes, extra time, when you answered, whether the reminder helped | App database | *Delete plans and their history*, or after the time you chose to keep things |
| App signals | "Opened" or "closed", the name you typed, the time | App database | *Turn off*, *Delete signals* |
| Schoolwork | Titles, classes, deadlines, when you worked and turned things in | App database | *Delete schoolwork* |
| Google Classroom sign-in | A sign-in token | iPhone Keychain, on this phone only | *Disconnect*, which also asks Google to cancel it |
| Phone time notes | Your own estimates, marked Self-reported | App database | Delete the entry |
| Experiments | Question, schedule, daily answers | App database | Delete the experiment |
| Memories, capsules | Text and optional photos | App database, plus a private photo folder | Delete the memory; its photo files go too |
| Challenges | Details from an invitation you accepted, your own progress | App database | Delete the challenge |
| Screen Time choices (Connected) | Opaque tokens for the apps you picked. Afterlife can't tell which apps they are. | One separate file, left out of backups | *Disconnect Screen Time*, or removing access in iOS Settings |
| Widget (Connected) | Usual minutes and today's date. Your next plan's title only if you turn that on. | Shared App Group folder, one small file | Turn the setting off, or Erase everything |

## How long things are kept

Plans, signals and schoolwork are deleted after 90 days. You can choose 30 days or a year under **Settings → What my phone knows**. Every number is then worked out again without them. That page also lists each source, how exact it is, when it last recorded something, and how to stop it. Each can be stopped or deleted without touching the others.

## What Afterlife can't see

- Which app you're using, or anything inside it. An app's name is only a label you type.
- Whether you're scrolling, reading or studying.
- Screen Time numbers. iOS draws them in a separate window and doesn't hand them over.

## Permissions

| Permission | When it's asked | If you say no |
| --- | --- | --- |
| Notifications | When you turn on a reminder, or start your first plan with one | The plan still runs and shows its time. It isn't asked again. |
| Calendar | Only when you tap *Choose calendars* under Schoolwork | Add work by hand, from a spreadsheet, or from Classroom |
| Screen Time (Connected) | Only when you tap *Connect Screen Time* | You keep adding estimates by hand |

Photos come through Apple's picker, so the app sees only the ones you choose and needs no photo permission. It never asks for microphone, camera, contacts, location, health data or browsing history.

## Reminders on the lock screen

A reminder says only that your minutes are up. The reason is shown only if you turn that on. The bell never overrides Silent mode or Focus.

## Google Classroom

- **What it can read:** your own classes, and your own assignments and turn-ins. Read only. It never asks for grades, classmates, attachments, Drive or teacher access, and it can't turn anything in.
- **What it keeps:** titles, classes, deadlines and turn-in times.
- **One student at a time.** Signing in as someone else doesn't mix the two.
- Your school may not allow it. The app says so and everything else keeps working.

## Calendar

Afterlife reads only the calendars you pick, and saves only the entries you choose. iOS has no smaller permission for reading events, so the system question says "full access". Afterlife never changes your calendar.

## Photos

Each chosen photo is copied, shrunk to at most 2,048 pixels, and saved as a new file. Location, camera details and other tags aren't copied. The original in your library isn't touched.

## Protection on the phone

- Photos and files being shared use iOS *complete* protection: unreadable while the phone is locked.
- The database is unreadable from restart until you first unlock. That's needed so a session can finish correctly while the phone is locked.

## Backups

- **Your phone's own backups** (iCloud or computer) include Afterlife's database and photos, as with most apps. Whether those are encrypted depends on your settings. Erasing inside the app doesn't change an older phone backup.
- **Afterlife's export** is a plain, unencrypted file. The app says so before you save it. It leaves out Screen Time choices, permissions and the widget setting.

- **The weekly export** (spreadsheet or PDF) leaves out app names and assignment titles unless you switch them on. You can leave out your reasons too, or any single record, and you see what's left before sharing. If you remove records, the PDF says so, because its totals still count them. It never has Screen Time numbers.

## Sharing

Nothing is shared until you tap Share and choose where. Recap images and videos leave out photos and private notes unless you add photos yourself, and the preview is exactly what's shared. Temporary files are removed when you finish or cancel. Invitation files hold only the challenge itself, never your name or history.

## Extensions (Connected only)

- **Activity report.** iOS runs it separately and shows its picture inside the app. It has no shared folder with the app, so its numbers can't reach the app, the widget or an export.
- **Widget.** Reads one small file. Never notes, photos, experiments or Screen Time.

## Time capsules

A capsule is hidden by the app until its date. It isn't encrypted with a time lock, and the app says so.

## Erase everything

Deletes every record, photo, reminder, widget file, Screen Time choice, Classroom sign-in and temporary export, then empties the database file itself so deleted text doesn't linger in it. An automated test checks that marker text can't be found afterwards.

## Apple's privacy manifest

Each target has one. No tracking and no collected data types. Reasons declared by the app: free disk space (checked before saving a photo), time since startup (keeps timers right when the clock changes), and the app's own preferences.
