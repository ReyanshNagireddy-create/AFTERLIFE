# Release evidence

What was checked on the finished Release apps, 30 December 2026. Both were built from an empty build folder for a generic iPhone, without signing, so this shows they compile and what's inside them. It isn't a signed build.

| Check | AfterlifeLocal | AfterlifeConnected |
| --- | --- | --- |
| Release build | Succeeded, 0 warnings | Succeeded, 0 warnings |
| Size, unsigned | 12 MB | 13 MB |
| Test hooks | 0 (a Debug build has 9, so the check works) | 0 in the app, widget and report |
| Web addresses | 0 | 0 |
| Networking classes | 0 | 0 |
| Third-party libraries | 0 | 0 |
| Privacy manifest | Present | Present in all three |
| Permission prompts declared | None | None |
| Restricted entitlements | None | Family Controls (app and report), App Group (app and widget) |

Repeat it with `tools/check_release.sh <path to .app>`.

Before a TestFlight or App Store build, you'd still need:

1. A paid Apple Developer Program membership.
2. For Connected, Apple's approval to distribute with Family Controls.
3. The device checks in [QA.md](../QA.md).
4. App Store details: screenshots, description, a privacy policy address and age rating.
