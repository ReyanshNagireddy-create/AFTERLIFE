# Afterlife

An iPhone app about where your time goes, and what you'd rather do with it.

- **Before you open an app:** say why and for how long. A bell rings when the time is up. Most days that's the whole app: three taps and a bell.
- **At the end of the week:** replay it, second by second where the app really knows, and as an estimate where it doesn't.
- **When you have 15 minutes:** it suggests one thing to do, times it, and adds a star to your sky when you finish.

It learns from your answers on the phone. No account, no Afterlife server, no third-party packages, no analytics. The only thing that ever uses the network is Google Classroom, and only if you connect it yourself.

![Today, a running session, Weekly Replay, the star map and Future, all with fictional data](Docs/images/screens.jpg)

Shown with fictional data.

## Built with

Afterlife isn't written in just one language:

| Language | What it does here |
| --- | --- |
| **Swift** | The app, its widget, the Screen Time report and the tests, with SwiftUI, SwiftData, Swift Charts and App Intents |
| **Metal** | The moving landscape: mountains, sky, clouds and water, drawn live on the graphics chip. It's in [SkyShader.swift](Afterlife/Environment/SkyShader.swift). |
| **Python** | Makes the bell sound, fills in plural wording and sorts test screenshots |
| **Shell (zsh)** | Builds, tests, records and inspects the app |

Settings and text live in XML property lists, JSON and Xcode configuration files.

**Where it stands:** version 2 is built and tested in the simulator. It's installed on one iPhone but hasn't been confirmed running there yet. Details are in [BUILD_STATUS.md](BUILD_STATUS.md).

## Open it

Open `Afterlife.xcodeproj`, at the top of this folder, in Xcode.

| Scheme | What it is | Who can run it |
| --- | --- | --- |
| **AfterlifeLocal** (start here) | The whole app: plans, reminders, Weekly Replay, schoolwork, suggestions, memories. No special permissions. | Any simulator. Any iPhone with a free or paid Apple account. |
| **AfterlifeConnected** | The same app plus Apple's Screen Time report and a Today widget. | Any simulator. On an iPhone it needs the paid Apple Developer Program. |

The two install side by side and keep separate data. To move from one to the other: **Settings → Your data → Export a backup** in the first, then **Restore from a backup** in the second. Restoring replaces what's there and shows you the contents first.

## What you need

- A Mac with Xcode 26.2 (what this was built and tested with)
- iOS 17 or later on the phone. Only iOS 26.2 has been tested; see [QA.md](QA.md).

## Run it in the simulator

1. Open the project and pick the **AfterlifeLocal** scheme.
2. Choose any iPhone simulator and press Run.
3. On the first screen, tap **Explore a sample week** to see it full of fictional data, or **Get started** for a clean start.

## Run it on your iPhone

See [Docs/SETUP.md](Docs/SETUP.md) for signing, the free-account limits and the extra Screen Time steps.

## Set up the parts that live outside the app

| Part | What it adds | Needed? |
| --- | --- | --- |
| Home Screen shortcut | Asks why and how long, then opens the app you wanted | No. Plans also start from Today |
| Open and close automations | Rough times for the apps you choose | No |
| Calendar | Deadlines from calendars you pick | No |
| Google Classroom | Your own assignments and when you turned them in | No, and it needs a Google client ID |

The app has a guide for the first two under **Settings → Plans and reminders → Start from the Home Screen**. All four are in [Docs/SETUP.md](Docs/SETUP.md).

## Tests

Pick a simulator (`xcrun simctl list devices`) and set its identifier once:

```bash
export SIMULATOR_UDID=<identifier>
```

Everything for one scheme:

```bash
tools/build.sh AfterlifeLocal test
```

```bash
tools/build.sh AfterlifeConnected test
```

The unit tests against the optimized app, before putting it on a phone:

```bash
tools/test_release.sh AfterlifeLocal
```

Logs and result bundles go in `.build/verification`, which git ignores. `tools/test_split.sh` runs already-built tests on several simulators at once.

## Limits worth knowing

- **It can't see inside other apps.** It knows what you tell it, plus "opened" and "closed" signals if you set up the automations. Those are close, not exact, and always marked ≈.
- **It doesn't block or close anything.** When time is up, you decide.
- **Silent mode and Focus win.** If your phone is silenced, the bell is too.
- **No plan is ever filled in for you.** If a plan ends and you don't answer, it's recorded as "Outcome unknown".
- **Similar days aren't proof.** The Butterfly Effect compares days that look alike. It never says one thing caused another.
- **The Screen Time panel is drawn by iOS** (Connected only). Afterlife can't read, save, export or learn from those numbers.
- English only. Text is in a string catalog and ready to translate.

## If something goes wrong

| What you see | What to do |
| --- | --- |
| "Signing requires a development team" | Create `Config/Signing.local.xcconfig` as described in [Docs/SETUP.md](Docs/SETUP.md). |
| "Personal development teams do not support the Family Controls capability" | You're on AfterlifeConnected with a free account. Use AfterlifeLocal. |
| The app stops opening after about a week | Free-account installs expire. Run it from Xcode again; your data stays. |
| "Untrusted Developer" on the phone | Settings → General → VPN & Device Management → trust your account. |
| The bell didn't ring | Check Silent mode and Focus, then **Settings → Plans and reminders → Send a test in 5 seconds**. |
| "Start Intent" isn't in Shortcuts | Open Afterlife once after installing it, then look again. |
| Google Classroom isn't offered | This build has no Google client ID. See [Docs/SETUP.md](Docs/SETUP.md). |
| The widget looks out of date | iOS decides when to redraw it. Opening the app asks for a refresh. |
| "Afterlife can't open your records" | Unlock the phone, free up some space and tap **Try again**. The app never deletes data to get past this. |

## More

[DESIGN.md](DESIGN.md) · [PRIVACY.md](PRIVACY.md) · [QA.md](QA.md) · [BUILD_STATUS.md](BUILD_STATUS.md) · [CHANGELOG.md](CHANGELOG.md) · [Docs/DATA_MAP.md](Docs/DATA_MAP.md) · [Docs/RELEASE_EVIDENCE.md](Docs/RELEASE_EVIDENCE.md) · [Docs/REDESIGN.md](Docs/REDESIGN.md)
