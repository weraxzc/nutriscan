# NutriScan for iPhone

The native version of NutriScan, in SwiftUI. Requires Xcode 16 or newer and iOS 17 or newer.

What it does: the same log as the web app (calorie ring, macro bars, goals with history,
goal calculator, Drink category), plus:

- **Paste** button on the Log screen: iOS's built-in paste button, so there's no "Allow Paste" prompt.
- **Live QR scanning** with Apple's scanner, and reading QR codes from screenshots.
- **`nutriscan://add?...` links**: tapping one opens the app with the meal ready to save.
- **Import a backup from the web app** (Settings → Import backup) to move your log over.

## Run it on your iPhone from Xcode

1. Open `ios/NutriScan.xcodeproj` in Xcode.
2. Click the **NutriScan** project → **NutriScan** target → **Signing & Capabilities**.
   Set **Team** to your Apple ID (a free "Personal Team" works). If Xcode says the bundle
   identifier is taken, change `io.github.weraxzc.nutriscan` to something unique.
3. Plug in your iPhone, pick it as the run destination, and press **Run** (⌘R).
   The first time, the iPhone asks you to turn on **Developer Mode** (Settings → Privacy & Security)
   and to trust your developer certificate (Settings → General → VPN & Device Management).

With a free Apple ID, apps installed this way stop opening after 7 days. Run from Xcode again,
or use AltStore (below) to renew automatically.

## Install with AltStore (auto-renews every 7 days)

1. Set up AltServer on your Mac and AltStore on your iPhone: https://altstore.io
2. Build an `.ipa` in Xcode:
   - Choose **Any iOS Device (arm64)** as the destination and **Product → Build** (⌘B).
   - **Product → Show Build Folder in Finder**, then open `Products/Debug-iphoneos`.
   - Make a folder named `Payload`, copy `NutriScan.app` into it, compress `Payload`,
     and rename `Payload.zip` to `NutriScan.ipa`.
3. Send `NutriScan.ipa` to your iPhone (AirDrop or Files), open AltStore → **My Apps** → **+**, and pick it.

AltStore renews the app in the background while AltServer is running on your Mac and both are on the
same Wi-Fi. A free Apple ID allows 3 sideloaded apps at once, including AltStore itself.

## Move your log from the web app

1. In the web app: **Settings → Export backup (JSON)**.
2. In the iPhone app: **Settings → Import backup** and pick that file.

Meals, goal history and calculator settings come across. Importing twice doesn't duplicate meals.

## Using it with Claude

Copy the prompt from **Settings → Prompt for Claude** into a Claude chat, then describe what you ate.
Claude replies with the meal data in a code block, a `nutriscan://` link and a QR code:

- Same phone: tap **copy** on the code block, then **Paste** in the app. Or tap the link, if your chat app makes it tappable.
- Another screen: **Scan → Scan with camera**.

## Code layout

- `NutriScan/Model/`: data, parsing of meal data and links, goal calculator, app state and saving
  (a JSON file in the app's Documents folder, same format as the web app's backup).
- `NutriScan/Views/`: Log, calorie ring, confirm/edit screen, Scan, Settings, goal calculator.
- `Info.plist`: registers the `nutriscan://` link scheme. Other settings are in the project's build settings.
