# Afterlife

An iPhone app that helps you make more of your life outside your phone. You say "I have 15 minutes". It suggests one concrete thing to do, starts a timer, asks two short questions afterwards, and learns from your answers on the phone.

No account, no server, no API keys, no third-party packages, no network requests.

## Open it

Open `Afterlife.xcodeproj`, at the top of this folder, in Xcode.

| Scheme | What it is | Who can run it |
| --- | --- | --- |
| **AfterlifeLocal** (start here) | The whole app with self-reported phone time. No special permissions. | Any simulator. Any iPhone with a free or paid Apple account. |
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

Logs and result bundles go in `.build/verification`, which git ignores. `tools/test_split.sh` runs already-built tests on several simulators at once.

## Limits worth knowing

- The app suggests and records. It doesn't block apps or read what's on your screen.
- Learning needs answers. Until you've rated a few activities, suggestions follow your goals, time and energy only.
- Reminders are delivered by iOS and can arrive a little late.
- The Screen Time panel is drawn by iOS. Afterlife can't read, save or learn from those numbers.
- English only. Text is in a string catalog and ready to translate.

## If something goes wrong

| What you see | What to do |
| --- | --- |
| "Signing requires a development team" | Create `Config/Signing.local.xcconfig` as described in [Docs/SETUP.md](Docs/SETUP.md). |
| "Personal development teams do not support the Family Controls capability" | You're on AfterlifeConnected with a free account. Use AfterlifeLocal. |
| The app stops opening after about a week | Free-account installs expire. Run it from Xcode again; your data stays. |
| "Untrusted Developer" on the phone | Settings → General → VPN & Device Management → trust your account. |
| The widget looks out of date | iOS decides when to redraw it. Opening the app asks for a refresh. |
| "Afterlife can't open your records" | Unlock the phone, free up some space and tap **Try again**. The app never deletes data to get past this. |

## More

[DESIGN.md](DESIGN.md) · [PRIVACY.md](PRIVACY.md) · [QA.md](QA.md) · [BUILD_STATUS.md](BUILD_STATUS.md) · [CHANGELOG.md](CHANGELOG.md) · [Docs/DATA_MAP.md](Docs/DATA_MAP.md) · [Docs/RELEASE_EVIDENCE.md](Docs/RELEASE_EVIDENCE.md) · [Docs/REDESIGN.md](Docs/REDESIGN.md)
