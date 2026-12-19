# Parola for iOS

Native proof of concept of the Parola keyboard: type English, watch Italian appear in the bar above the keys, tap the Italian to put it in the field.

The GitHub Pages web prototype at the repo root is unchanged.

## Open and run

```bash
open ios/Parola.xcodeproj
```

Or from this folder:

```bash
xcodebuild -project Parola.xcodeproj -scheme Parola \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -derivedDataPath build build
```

The project was generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). Edit the Swift sources directly; regenerate only if you change targets or bundle IDs:

```bash
cd ios && xcodegen generate
```

Deployment target is iOS 18. The keyboard uses `TranslationSession(installedSource:target:)`, which this SDK exposes from iOS 26.

## Enable the keyboard

1. Run the Parola app on a Simulator or device.
2. Settings → General → Keyboard → Keyboards → Add New Keyboard → Parola.
3. Open Parola again in that list and turn on **Allow Full Access**.
4. In the app, tap the test field, then the globe key until Parola appears.

On a Face ID iPhone the system also draws a globe and dictation key under the keyboard. Parola still includes its own globe key.

## How translation works

The bar waits for a pause, matching the web prototype: about 520 ms mid-word, 160 ms after a space, 100 ms after `.` `!` `?`.

The keyboard tries translators in this order:

1. **Apple Translation** (`TranslationSession(installedSource:target:)`, low latency on iOS 26.4+). Words stay on the phone. The host app can download English and Italian with `translationTask`. This path does **not** run in the iOS Simulator, and a keyboard extension cannot present the language-download sheet.
2. **Exact local phrases** such as “Good morning” → “Buongiorno”, so the bar still moves with no network.
3. **Network translation**, only when Full Access is on. Used so this proof of concept can translate arbitrary English in the Simulator. The keyboard tries a no-key Google endpoint, then MyMemory. Those services can rate-limit or disappear.
4. **Greedy local dictionary** if the network is unavailable.

Keyboard extensions cannot use the network unless the person grants Full Access. That is a real privacy trade: Full Access lets the keyboard see what you type. On a physical iPhone the intended daily path is Apple’s on-device model, which does not need Full Access.

## Limits of this proof of concept

- No autocorrect, swipe typing, or multilingual layouts.
- Sentence splitting is the same naive splitter as the web prototype.
- Simulator testing needs Full Access for sentences that are not in the local dictionary.
- Memory: keep the extension lean. Do not ship a large on-device model inside the keyboard process.

## TestFlight on a physical iPhone

This environment can build for the Simulator. Installing on AJ’s iPhone needs:

1. An Apple Developer Program team, with the Parola App ID and the keyboard extension App ID (`app.parola.ios` and `app.parola.ios.keyboard`, or replacements you choose).
2. Signing in Xcode: set the team on both targets, enable Automatic signing.
3. Archive a Release build (`Product → Archive`) and upload to App Store Connect.
4. Add AJ as a TestFlight tester, then install from the TestFlight app.
5. On the phone: enable the Parola keyboard, download English and Italian in the Parola app (or Settings → Apps → Translate), and prefer leaving Full Access off once on-device translation is working.

A free Apple ID can install a development build from Xcode onto a cable-connected iPhone for a few days; TestFlight needs the paid developer program.
