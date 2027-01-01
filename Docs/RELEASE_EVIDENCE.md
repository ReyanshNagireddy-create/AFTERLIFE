# Release evidence

What was checked on the finished Release apps, 31 December 2026, source fingerprint `9fd969960e44`. Both were built from an empty build folder for a generic iPhone, without signing. This shows that they compile and what's inside them. It isn't a signed build, and it didn't show that they run: this AfterlifeLocal crashed at launch on a real iPhone. See `CHANGELOG.md`. Use `tools/test_release.sh` for that.

| Check | AfterlifeLocal | AfterlifeConnected |
| --- | --- | --- |
| Release build | Succeeded, no warnings | Succeeded, no warnings |
| Size, unsigned | 23 MB | 24 MB |
| Test hooks | 0 (a Debug build has 10, so the check works) | 0 in the app, widget and report |
| Web addresses | Only Google sign-in and Google Classroom | The same in the app. None in the widget or report. |
| Networking | Only for Google Classroom, in the app | The same. None in the widget or report. |
| Third-party libraries | 0 | 0 |
| Google client ID | Empty, so Classroom stays off | Empty |
| Privacy manifest | Present | Present in all three |
| Permission prompts declared | Calendar | Calendar |
| Restricted entitlements | None | Family Controls (app and report), App Group (app and widget) |

About 9 MB of the app's 23 MB is code. The rest is symbol names, which an archive normally leaves out.

Repeat it with `tools/check_release.sh <path to .app>`. It fails on any other web address and on networking anywhere but the main app.

Before a TestFlight or App Store build, you'd still need:

1. A paid Apple Developer Program membership.
2. For Connected, Apple's approval to distribute with Family Controls.
3. The device checks in [QA.md](../QA.md).
4. App Store details: screenshots, description, a privacy policy address and age rating. The privacy answers have to mention Google Classroom if you turn it on.
