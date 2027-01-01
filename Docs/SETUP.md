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

## Home Screen shortcut

This is the quickest way to use plans, and takes about two minutes. Afterlife can't add it for you. The same steps are in the app under **Settings → Plans and reminders → Start from the Home Screen**.

1. Open Afterlife, go to that page and tap **Allow reminders**. A shortcut can't ask for permission, so without this nothing rings.
2. In Shortcuts, tap **+** for a new shortcut.
3. Add **Start Intent** from Afterlife. Leave both questions empty, so it asks each time.
4. Under it, add **Open App** and choose the app.
5. Name it, then **Share → Add to Home Screen**.

Tap the new icon, pick a reason and a length, and the app opens with your plan running. This recipe was built and run in the simulator's Shortcuts app; adding the icon to a real Home Screen wasn't. Canceling a question stops everything: no plan, no reminder.

## Rough open and close times (optional)

1. Add the app's name under **Settings → Plans and reminders → App names**.
2. In Shortcuts, open **Automation** and make one with the **App** trigger. Choose the app and **Is Opened**, and let it run without asking.
3. Add the action **Note App Opened** with the same name.
4. Make a second one for **Is Closed** with **Note App Closed**.
5. Back in Afterlife's guide, turn on **I've set this up**. Until then, signals aren't saved.

These times are close, not exact. iOS can miss one, send it twice, or count opening Control Center as leaving. Source for the trigger: [Apple's Shortcuts guide](https://support.apple.com/guide/shortcuts/apde31e9638b/ios).

## Google Classroom (optional)

Needs a free Google Cloud project. There's no client secret, and the client ID stays out of version control.

1. In [Google Cloud](https://console.cloud.google.com), make a project and turn on the **Google Classroom API**.
2. Set up the consent screen. While the project is in testing, add your school account as a test user.
3. Create an **OAuth client ID** of type **iOS**. Its bundle ID must match the app: `<prefix>.afterlife` for Local, `<prefix>.afterlife.connected` for Connected. They need separate client IDs, so use the one for the scheme you're building.
4. Copy `Config/School.example.xcconfig` to `Config/School.local.xcconfig` and paste the client ID in.
5. Build again, then go to **Insights → Schoolwork → Google Classroom → Connect**.

Many schools only allow apps an administrator has approved. If yours refuses, that decision stands, and you can add work by hand, from a spreadsheet or from a calendar.

This hasn't been tried with a real Google account. The sign-in, paging and error handling are tested against made-up replies.

## Release build

Release leaves out every test hook. Build it without signing to check that it compiles:

```bash
xcodebuild -project Afterlife.xcodeproj -scheme AfterlifeLocal -configuration Release -destination 'generic/platform=iOS' -derivedDataPath .build/verification/ReleaseData CODE_SIGNING_ALLOWED=NO build
```

That proves the code compiles for a real iPhone. It isn't a signed archive and can't be installed or submitted.
