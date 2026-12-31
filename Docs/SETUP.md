# Setup

## Signing

Signing values live in one file that git ignores, so they never reach version control.

1. In Xcode, open **Settings → Accounts** and add your Apple account.
2. Copy `Config/Signing.example.xcconfig` to `Config/Signing.local.xcconfig`.
3. Fill in your ten-character Team ID and a prefix that's unique to you, such as `com.yourname`.

This Mac already has that file. The app then becomes `<prefix>.afterlife` (Local) or `<prefix>.afterlife.connected` (Connected).

## AfterlifeLocal on your iPhone

1. Plug in the iPhone and turn on **Settings → Privacy & Security → Developer Mode**.
2. Pick the **AfterlifeLocal** scheme, choose your phone, press Run.
3. If iOS says the developer isn't trusted, allow it in **Settings → General → VPN & Device Management**.

With a free Apple account, an install lasts seven days and only three such apps fit on a phone at once.

## AfterlifeConnected on your iPhone

This one reads nothing extra by itself. It lets iOS draw your Screen Time inside the app.

1. **Paid membership.** Apple's capability table lists *Family Controls (development)* for Apple Developer Program members only. App Groups work on any account. Source: [Supported capabilities (iOS)](https://developer.apple.com/help/account/reference/supported-capabilities-ios/), read 30 December 2026.
2. In **Signing & Capabilities**, let Xcode create profiles for three targets: AfterlifeConnected, AfterlifeActivityReport and AfterlifeTodayWidget. The app and widget share one App Group. The report extension has none, on purpose.
3. Run it, open **Insights**, scroll to **Screen Time** and tap **Connect Screen Time**. iOS asks you directly.
4. **TestFlight or App Store** also need Apple's approval for distribution. The account holder asks through Apple's [Family Controls distribution form](https://developer.apple.com/contact/request/family-controls-distribution). Approval isn't automatic, and this project hasn't requested it.

If a phone's own restrictions or family settings refuse access, that decision stands. The app says so and keeps working without it.

## Release build

Release leaves out every test hook. Build it without signing to check that it compiles:

```bash
xcodebuild -project Afterlife.xcodeproj -scheme AfterlifeLocal -configuration Release -destination 'generic/platform=iOS' -derivedDataPath .build/verification/ReleaseData CODE_SIGNING_ALLOWED=NO build
```

That proves the code compiles for a real iPhone. It isn't a signed archive and can't be installed or submitted.
